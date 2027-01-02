@file:Suppress("DEPRECATION")
package org.dx340.remote.ble

import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import org.dx340.remote.protocol.Reassembler
import org.dx340.remote.protocol.ArtworkTransfer
import org.dx340.remote.protocol.AcknowledgedWriteQueue
import org.dx340.remote.protocol.LinkRetirement
import org.dx340.remote.protocol.LinkRetirement.Pause
import org.dx340.remote.protocol.PlayerLinkRecovery
import org.dx340.remote.protocol.PlayerLinkRecovery.Step
import org.dx340.remote.protocol.GattProcedureGate
import org.dx340.remote.protocol.GattServiceReturn
import org.dx340.remote.protocol.GattProcedureGate.Operation
import org.dx340.remote.protocol.GattProcedureGate.Completion
import org.dx340.remote.protocol.Wire
import java.util.UUID

enum class CentralPhase { SEARCHING, CONNECTING, CHECKING, RETRYING, WAITING, SERVICE_UNAVAILABLE, FAILED, IDLE }

@SuppressLint("MissingPermission")
class BleCentral(private val context: Context, private val status: (String) -> Unit, private val discovered: (BluetoothDevice) -> Unit,
                 private val ready: () -> Unit, private val message: (ByteArray, Long) -> Unit,
                 private val phase: (CentralPhase) -> Unit = {},
                 private val interruptedSetup: () -> String? = { null },
                 private val serviceOwnsPlayer: (BluetoothDevice) -> Boolean = { false },
                 private val lost: () -> Unit) {
    private val main = Handler(Looper.getMainLooper())
    private val retirement = LinkRetirement<BluetoothGatt> { delay, action ->
        val task = Runnable { action() }; main.postDelayed(task, delay)
        val cancel: () -> Unit = { main.removeCallbacks(task) }; cancel
    }
    private val adapter get() = context.getSystemService(BluetoothManager::class.java).adapter
    private var gatt: BluetoothGatt? = null
    private var rx: BluetoothGattCharacteristic? = null
    private var tx: BluetoothGattCharacteristic? = null
    private var capacity = 20
    private var serial = 0
    private val writes = AcknowledgedWriteQueue<() -> Unit>()
    private var established = false
    private var linkConnected = false
    private var remoteVisible = false
    private var pendingWait: Step? = null
    private var mtuKnown = false
    private var setupGeneration = 0L
    private val procedures = GattProcedureGate()
    private var approvedLink = false
    private val serviceReturn = GattServiceReturn(android.os.SystemClock::elapsedRealtime) { delay, task ->
        main.postDelayed(task, delay)
    }
    private var desired: BluetoothDevice? = null
    private val recovery = PlayerLinkRecovery()
    private var reconnect: Runnable? = null
    private var writeGeneration = 0L
    private val assembler = Reassembler(android.os.SystemClock::elapsedRealtime)
    fun musicFileWaitMs(id: String, host: String, key: String, elapsedMs: Long): Long =
        if (established) assembler.musicFileWaitMs(id, host, key, elapsedMs) else 0L

    // A transient GATT request only. Never change adapter settings or
    // depend on the central or peripheral granting a faster connection.
    private val artwork = ArtworkTransfer { high ->
        gatt?.requestConnectionPriority(if (high) BluetoothGatt.CONNECTION_PRIORITY_HIGH
            else BluetoothGatt.CONNECTION_PRIORITY_BALANCED) == true
    }
    fun artworkScreen(active: Boolean) {
        artwork.visible(active && remoteVisible && established && approvedLink)
    }
    fun artworkPage() { artwork.beginPage() }
    fun artworkPageWaitMs(id: String, host: String, elapsedMs: Long): Long =
        if (artwork.active && established && approvedLink && remoteVisible)
            assembler.artworkPageWaitMs(id, host, elapsedMs) else 0L

    private var activeScan: ScanCallback? = null
    private var scanExpiry: Runnable? = null
    val connectedDevice get() = gatt?.device
    // An opaque local handle, never a Bluetooth address or an authorization.
    // It exists only while the OS is waiting for an absent, saved device.
    var waitTicket: String? = null; private set
    private val cb = object : BluetoothGattCallback() {
        override fun onServiceChanged(g: BluetoothGatt) { main.post {
            if (g != gatt) return@post
            // A busy/approval link has deliberately paused reconnection. Do not
            // rediscover and issue a fresh AUTHORIZE after losing its proposal.
            if (established && desired == null) {
                fail("Player service changed. Connect again to refresh.")
                return@post
            }
            serviceReturn.changed(approvedLink && desired == g.device && stillBonded(g.device))
            artwork.visible(false)
            approvedLink = false
            val wasEstablished = established
            established = false; rx = null; tx = null; writeGeneration++
            writes.clear(); assembler.clear()
            if (wasEstablished) { lost(); armSetupDeadline(g) }
            phase(CentralPhase.CHECKING); status("Player service changed. Refreshing services without replay.")
            android.util.Log.i("DX340RemoteClient", "GATT_SERVICE_CHANGED: pending commands cleared; rediscovery serialized")
            // Drain the old native operation before rediscovery. Closing here
            // can abandon the very discovery callback that refreshes the cache.
            if (procedures.changed() && linkConnected) discover(g)
        } }
        override fun onConnectionStateChange(g: BluetoothGatt, code: Int, newState: Int) { main.post {
            if (retirement.contains(g)) {
                if (newState == BluetoothProfile.STATE_DISCONNECTED) retirement.disconnected(g)
                return@post
            }
            if (g != gatt) { runCatching { g.close() }; return@post }
            if (code == 0 && newState == BluetoothProfile.STATE_CONNECTED) {
                if (!linkConnected) {
                    // Never turn a saved wait into a first-time pairing if the
                    // bond was removed just before the connection callback.
                    if (waitTicket != null && (!stillBonded(g.device) || !waitOwned(g.device))) {
                        fail("Check Bluetooth and pairing on both devices.")
                        return@post
                    }
                    waitTicket = null
                    pendingWait = null
                    linkConnected = true
                    // Give a returning player its own setup budget, even if the
                    // controller found it at the end of the passive wait.
                    armSetupDeadline(g)
                    if (recovery.probingReplacement) serviceReturn.watchReplacement {
                        if (g === gatt && !established && desired == g.device) {
                            android.util.Log.i("DX340RemoteClient", "GATT_REPLACEMENT_TIMEOUT: no discovery callback")
                            fail("Player service is restarting.", pause = Pause.DISCOVERY)
                        }
                    }
                    discover(g)
                }
            } else {
                fail("Disconnected ($code). Commands cleared; reconnect to refresh.",
                    alreadyDisconnected = newState == BluetoothProfile.STATE_DISCONNECTED,
                    unavailable = !linkConnected && newState == BluetoothProfile.STATE_DISCONNECTED)
            }
        } }
        override fun onServicesDiscovered(g: BluetoothGatt, code: Int) { main.post {
            if (g != gatt) return@post
            when (procedures.complete(Operation.DISCOVER)) {
                Completion.IGNORED -> return@post
                Completion.REDISCOVER -> { discover(g); return@post }
                Completion.CONTINUE -> Unit
            }
            val s = g.getService(UUID.fromString(Wire.SERVICE))
            rx = s?.getCharacteristic(UUID.fromString(Wire.RX)); tx = s?.getCharacteristic(UUID.fromString(Wire.TX))
            if (code == BluetoothGatt.GATT_SUCCESS && s == null) {
                // On DX340 the first successful rediscovery can see the gap
                // between unregistering and adding the replacement service.
                // Preserve the serialized link for a new Service Changed or a
                // short probe. Neither path renews the connection deadline.
                val waiting = serviceReturn.missing(
                    { gatt === g && desired == g.device && linkConnected && !procedures.busy && stillBonded(g.device) },
                    { discover(g) },
                    { if (gatt === g) serviceUnavailable() }
                )
                if (waiting) {
                    android.util.Log.i("DX340RemoteClient", "GATT_SERVICE_PENDING: waiting for Companion")
                    return@post
                }
            }
            if (code != BluetoothGatt.GATT_SUCCESS || rx == null || tx == null) {
                android.util.Log.i("DX340RemoteClient", "GATT_DISCOVERY_INCOMPLETE: code=$code service=${s != null}")
                serviceUnavailable()
                return@post
            }
            serviceReturn.clear()
            // Serialize MTU negotiation before the CCC write; never assume 512 bytes.
            if (mtuKnown) subscribe(g)
            else {
                check(procedures.begin(Operation.MTU))
                if (!runCatching { g.requestMtu(247) }.getOrDefault(false)) {
                    procedures.complete(Operation.MTU); subscribe(g)
                }
            }
        } }
        override fun onMtuChanged(g: BluetoothGatt, mtu: Int, code: Int) { main.post {
            if (g != gatt) return@post
            capacity = if (code == 0) (mtu - 3).coerceIn(20, 512) else 20
            mtuKnown = code == 0
            when (procedures.complete(Operation.MTU)) {
                Completion.IGNORED -> Unit
                Completion.REDISCOVER -> discover(g)
                Completion.CONTINUE -> subscribe(g)
            }
        } }
        override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, code: Int) { main.post {
            if (g != gatt) return@post
            if (d.uuid.toString() != Wire.CCC) return@post
            when (procedures.complete(Operation.SUBSCRIBE)) {
                Completion.IGNORED -> return@post
                Completion.REDISCOVER -> { discover(g); return@post }
                Completion.CONTINUE -> Unit
            }
            if (code != 0) {
                if (code == BluetoothGatt.GATT_INSUFFICIENT_AUTHENTICATION || code == BluetoothGatt.GATT_INSUFFICIENT_ENCRYPTION) desired = null
                fail("Secure connection failed ($code). Check Bluetooth pairing on the player and try again."); return@post
            }
            established = true; setupGeneration++; phase(CentralPhase.CHECKING); status("Checking phone approval…"); ready()
        } }
        override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, code: Int) { main.post {
            if (g != gatt || c.uuid.toString() != Wire.RX) return@post
            val completion = procedures.complete(Operation.WRITE)
            if (completion == Completion.IGNORED) return@post
            if (code != 0) fail("Bluetooth write failed ($code); outcome unknown")
            else if (completion == Completion.REDISCOVER) discover(g)
            else if (writes.busy) {
                writes.acknowledge()?.invoke(); pump()
            }
        } }
        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) { receive(g, value) }
        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) { if (android.os.Build.VERSION.SDK_INT < 33) receive(g, c.value.copyOf()) }
    }
    private fun receive(g: BluetoothGatt, value: ByteArray) {
        // Charge both fragment transfer and time waiting on the main thread to the observation.
        val receivedAt = android.os.SystemClock.elapsedRealtime()
        main.post {
            if (g != gatt || !established) return@post
            try {
                assembler.acceptTimed(value, receivedAt)?.let { message(it.bytes, it.firstFrameAt) }
            } catch (_: IllegalArgumentException) { fail("Malformed Bluetooth reply; reconnect") }
        }
    }
    private fun subscribe(g: BluetoothGatt) {
        val characteristic = tx ?: return
        val d = characteristic.getDescriptor(UUID.fromString(Wire.CCC)) ?: return fail("Missing indications descriptor")
        check(procedures.begin(Operation.SUBSCRIBE))
        val result = runCatching {
            if (!g.setCharacteristicNotification(characteristic, true)) return fail("Cannot subscribe")
            if (android.os.Build.VERSION.SDK_INT >= 33) g.writeDescriptor(d, BluetoothGattDescriptor.ENABLE_INDICATION_VALUE)
            else { d.value = BluetoothGattDescriptor.ENABLE_INDICATION_VALUE; if (g.writeDescriptor(d)) 0 else -1 }
        }.getOrDefault(-1)
        if (result != 0) fail("Cannot start secure subscription ($result)")
    }
    // A picker can run beside a link or a passive OS wait. Never steal
    // the exact-address recovery scan or reset the connection deadline.
    fun scan(target: BluetoothDevice? = null, nearby: ((BluetoothDevice) -> Unit)? = null,
             completed: ((Boolean) -> Unit)? = null) {
        if (nearby != null) check(target == null && activeScan == null &&
            ((approvedLink && established) ||
                (waitTicket != null && recovery.saved && !linkConnected && gatt?.device == desired)))
        stopScan(); check(adapter?.isEnabled == true) { "Enable Bluetooth first" }
        val callback = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) { main.post {
                if (activeScan !== this) return@post
                if (nearby != null) nearby(result.device)
                else if (target == null) discovered(result.device)
                else if (target == result.device && desired == target) {
                    stopScan()
                    connectAttempt(target)
                }
            } }
            override fun onScanFailed(errorCode: Int) { main.post {
                if (activeScan !== this) return@post
                stopScan()
                if (target == null && nearby == null) {
                    phase(CentralPhase.FAILED); status("Search failed ($errorCode). Try connecting again.")
                }
                completed?.invoke(false)
            } }
        }
        activeScan = callback
        try {
            val filter = ScanFilter.Builder().setServiceUuid(ParcelUuid(UUID.fromString(Wire.SERVICE)))
            if (target != null) filter.setDeviceAddress(target.address)
            val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
            adapter.bluetoothLeScanner.startScan(listOf(filter.build()), settings, callback)
        } catch (error: Exception) { stopScan(); throw error }
        if (nearby == null) {
            if (target == null) { phase(CentralPhase.SEARCHING); status("Searching for compatible players…") }
            else status("Looking for your saved player nearby…")
        }
        scanExpiry = Runnable {
            if (activeScan === callback) { stopScan(); completed?.invoke(true) }
        }.also { main.postDelayed(it, 10_000L) }
    }
    fun stopScan() {
        scanExpiry?.let(main::removeCallbacks); scanExpiry = null
        val callback = activeScan; activeScan = null
        if (callback != null) runCatching { adapter?.bluetoothLeScanner?.stopScan(callback) }
    }
    fun connect(device: BluetoothDevice, approvedBond: Boolean, resume: Boolean = false) {
        stopScan(); pauseReconnection(); clearLink()
        desired = device
        recovery.begin(approvedBond, resume)
        connectAttempt(device)
    }
    private fun stillBonded(device: BluetoothDevice) = runCatching {
        adapter?.isEnabled == true && device.bondState == BluetoothDevice.BOND_BONDED
    }.getOrDefault(false)
    private fun waitOwned(device: BluetoothDevice): Boolean {
        val step = pendingWait ?: return true
        return desired == device && step.hasOwner(remoteVisible, step == Step.SERVICE_WAIT && serviceOwnsPlayer(device))
    }
    fun recheckWaitingBond() {
        val player = desired ?: return
        if (pendingWait != null && !linkConnected && (!stillBonded(player) || !waitOwned(player))) {
            fail("Check Bluetooth and pairing on both devices.")
        }
    }
    /** Home ends screen work. The running connection service can keep the
     * same passive request for its approved player without starting a scan. */
    fun remoteVisibilityChanged(visible: Boolean) {
        remoteVisible = visible
        if (!visible) artwork.visible(false)
        if (!visible && pendingWait != null) recheckWaitingBond()
    }

    private fun connectAttempt(device: BluetoothDevice, step: Step = Step.DIRECT) {
        if (desired != device || gatt != null) return
        pendingWait = step.takeIf { it.passive }
        if (!waitOwned(device)) return fail("Open Remote to reconnect.")
        if (retirement.awaitingRelease) {
            showRetry()
        } else if (!step.passive) { phase(CentralPhase.CONNECTING); status("Connecting…") }
        retirement.whenIdle {
            if (desired == device && gatt == null) {
                if (recovery.saved && !stillBonded(device)) {
                    desired = null
                    fail("Check Bluetooth and pairing on both devices, then tap Connect.")
                } else if (!waitOwned(device)) fail("Open Remote to reconnect.")
                else openLink(device, step)
            }
        }
    }
    private fun openLink(device: BluetoothDevice, step: Step) {
        // Only a known, bonded player gets an OS-managed availability wait.
        // One Android autoConnect client. No polling or repeated scans.
        gatt = runCatching { device.connectGatt(context, step.passive, cb, BluetoothDevice.TRANSPORT_LE) }.getOrNull()
        val current = gatt ?: return fail("Bluetooth connection could not start")
        recovery.timeoutMs(step, connected = false)?.let { armSetupDeadline(current, it) }
        if (step.passive) {
            waitTicket = UUID.randomUUID().toString()
            phase(CentralPhase.WAITING)
            status(when (step) {
                Step.SERVICE_WAIT -> "Remote will reconnect in the background when your player is nearby. Keep Bluetooth and phone control on."
                Step.VISIBLE_WAIT -> "Keep Remote open. It will reconnect when your player is nearby with Bluetooth and phone control on."
                else -> "If Companion stopped, reopen it once. Remote will try to reconnect automatically."
            })
        }
    }
    private fun armSetupDeadline(current: BluetoothGatt, timeoutMs: Long = recovery.setupTimeoutMs) {
        val ticket = ++setupGeneration
        main.postDelayed({
            if (gatt == current && ticket == setupGeneration && !established) {
                // A manual Connect after Cancel can still obtain the old ATT
                // channel. Only a missing discovery callback on the saved
                // link needs a release wait before using the next attempt.
                val stalledDiscovery = recovery.saved && linkConnected && procedures.discovering &&
                    desired == current.device
                fail(if (!recovery.saved && linkConnected && !stillBonded(current.device))
                    "Setup timed out. Reopen phone setup in Companion, tap Connect, then check both devices for pairing notifications."
                    else "Connection timed out. Check phone control is enabled in Companion on your player, then tap Connect again.",
                    unavailable = !linkConnected,
                    pause = if (stalledDiscovery) Pause.DISCOVERY else Pause.NONE)
            }
        }, timeoutMs)
    }
    private fun discover(g: BluetoothGatt) {
        if (g != gatt) return
        check(procedures.begin(Operation.DISCOVER))
        phase(CentralPhase.CHECKING); status("Discovering service…")
        if (!runCatching { g.discoverServices() }.getOrDefault(false)) serviceUnavailable()
    }
    fun send(bytes: ByteArray, submitted: (() -> Unit)? = null, acknowledged: (() -> Unit)? = null) {
        check(established) { "Not connected" }
        val frames = Wire.frames(bytes, capacity, serial++ and 65535)
        writes.enqueue(frames, acknowledged, submitted); pump()
    }
    /** Called on submission of the first frame of an otherwise idle GET_STATE.
     * Moving to any subsequent frame cancels this shorter deadline. */
    fun watchRefreshWrite(stillWaiting: () -> Boolean) {
        val g = gatt ?: return
        val generation = writeGeneration
        if (!approvedLink || !writes.busy) return
        main.postDelayed({
            if (g === gatt && generation == writeGeneration && writes.busy && approvedLink &&
                writes.pendingCount == 0 && stillWaiting()) {
                android.util.Log.i("DX340RemoteClient", "STATE_WRITE_TIMEOUT: no write callback")
                writeFailed()
            }
        }, 6_000L)
    }

    fun leLinkReleased(device: BluetoothDevice) {
        val pause = retirement.pause
        if (retirement.linkReleased { it.device == device }) {
            android.util.Log.i("DX340RemoteClient", "${pause.name}_TIMEOUT_LINK_RELEASED: matching LE disconnect")
        }
    }

    private fun writeFailed() {
        fail("Bluetooth write timed out; outcome unknown. Reconnecting without replay.", pause = Pause.WRITE)
    }

    private fun pump() {
        val g = gatt ?: return; val c = rx ?: return
        if (procedures.busy || !established) return
        val frame = writes.next() ?: return
        check(procedures.begin(Operation.WRITE))
        val generation = ++writeGeneration
        main.postDelayed({
            if (writes.busy && g === gatt && generation == writeGeneration) writeFailed()
        }, 10_000L)
        val result = runCatching {
            if (android.os.Build.VERSION.SDK_INT >= 33) g.writeCharacteristic(c, frame, BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT)
            else { c.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT; c.value = frame; if (g.writeCharacteristic(c)) 0 else -1 }
        }.getOrDefault(-1)
        if (result != 0) fail("Could not queue command; reconnect") else writes.submitted()?.invoke()
    }
    private fun showRetry() {
        phase(CentralPhase.RETRYING)
        status(if (retirement.awaitingRelease)
            "The player stopped responding. Remote will try again automatically. Music commands won’t repeat."
        else "Keep Bluetooth on. Music commands won’t repeat.")
    }

    private fun serviceUnavailable() =
        fail("Player service unavailable. Open DAP Companion on the player.", missingService = true)

    private fun fail(reason: String, alreadyDisconnected: Boolean = false, pause: Pause = Pause.NONE,
                     unavailable: Boolean = false, missingService: Boolean = false) {
        val interrupted = interruptedSetup()
        val serviceRemoved = alreadyDisconnected && serviceReturn.awaitingReplacement
        clearLink(alreadyDisconnected, pause)
        val device = desired
        val step = recovery.afterLoss(device != null && stillBonded(device), remoteVisible, unavailable, serviceRemoved,
            serviceActive = unavailable && device != null && serviceOwnsPlayer(device))
        if (device == null || step == Step.STOP) {
            desired = null
            // Keep the saved retry budget and any actual approval error intact.
            phase(if (missingService && interrupted == null) CentralPhase.SERVICE_UNAVAILABLE else CentralPhase.FAILED)
            status(if (device != null && recovery.saved) "Couldn’t reach the saved player. Check Bluetooth and phone control in Companion, then tap Connect." else interrupted ?: reason)
            return
        }
        showRetry()
        android.util.Log.i("DX340RemoteClient", "LINK_RECOVERY:$step")
        reconnect?.let(main::removeCallbacks)
        reconnect = Runnable {
            reconnect = null
            if (desired != device || gatt != null) return@Runnable
            if (step == Step.FIND_SAVED && stillBonded(device)) {
                // No advertisement (or a scan throttle) still permits one final exact-ID attempt.
                try { scan(device) { if (desired == device) fail("Saved player not found") } }
                catch (_: RuntimeException) { fail("Search unavailable") }
            } else connectAttempt(device, step)
        }.also { main.postDelayed(it, if (step == Step.FINAL || step == Step.LAST_DIRECT) 1_000L else 300L) }
    }
    /** A queued action whose last frame might otherwise be sent after its deadline. */
    fun unfinishedAction() {
        if (established && approvedLink) writeFailed()
    }
    /** A completed request write with no subsequent player response.
     * Invalidate this link, then use the normal bounded saved-player flow. */
    fun stateReadFailed() {
        if (!established || !approvedLink) return
        android.util.Log.i("DX340RemoteClient", "STATE_READ_TIMEOUT: refreshing silent link")
        fail("The player stopped responding. Connect again to refresh.")
    }
    fun handshakeFailed() { if (established) fail("Approval check interrupted. Tap Connect to try again.") }
    fun pauseReconnection() {
        waitTicket = null
        pendingWait = null
        artwork.visible(false)
        approvedLink = false; serviceReturn.clear()
        desired = null; recovery.begin(false); stopScan()
        reconnect?.let(main::removeCallbacks); reconnect = null; retirement.cancelWaiting()
    }
    fun resumeReconnection() { if (established) { desired = gatt?.device; approvedLink = true; recovery.authorized() } }
    fun disconnect() {
        pauseReconnection(); clearLink(); phase(CentralPhase.IDLE)
    }
    private fun clearLink(alreadyDisconnected: Boolean = false, pause: Pause = Pause.NONE) {
        waitTicket = null
        pendingWait = null
        artwork.visible(false)
        approvedLink = false; serviceReturn.clear()
        val old = gatt; gatt = null; rx = null; tx = null; established = false; linkConnected = false
        capacity = 20; mtuKnown = false; setupGeneration++; writeGeneration++
        writes.clear(); assembler.clear(); procedures.clear()
        if (old != null) {
            if (alreadyDisconnected) runCatching { old.close() }
            else retirement.retire(old, { old.disconnect() }, { reason ->
                runCatching { old.close() }
                android.util.Log.i("DX340RemoteClient", "GATT_RETIRED:$reason")
                if (pause != Pause.NONE) android.util.Log.i("DX340RemoteClient", "${pause.name}_TIMEOUT_PAUSE_MS:${pause.maxMs}")
            }, pause)
        }
        lost()
    }
}
