package org.dx340.remote.host

import android.Manifest
import android.annotation.SuppressLint
import android.app.*
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothAdapter
import android.content.ComponentName
import android.content.Intent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.IntentFilter
import android.bluetooth.BluetoothManager
import android.content.pm.PackageManager
import android.os.*
import org.dx340.remote.ble.BlePeripheral
import org.dx340.remote.protocol.CommandLedger
import org.dx340.remote.protocol.InstallationRequest
import org.dx340.remote.protocol.PeerAdmission
import org.dx340.remote.protocol.RequestSequence
import org.dx340.remote.protocol.RoutingPolicy
import org.dx340.remote.protocol.MutationGate
import org.dx340.remote.protocol.MusicLyricCompression
import org.dx340.remote.protocol.ReplyAccess
import org.dx340.remote.protocol.ReplyBudget
import org.dx340.remote.protocol.ReplyPriority
import org.dx340.remote.protocol.AuthorizationSession
import org.dx340.remote.protocol.ApprovalTestProtocol
import org.dx340.remote.protocol.Wire
import org.dx340.remote.sources.SourceRegistry
import org.dx340.remote.sources.StateChanges
import org.json.JSONObject

@SuppressLint("MissingPermission")
class HostService : Service() {
    companion object {
        var instance: HostService? = null; private set

        // Local management is available even when the BLE service is stopped.
        internal fun removalSaved(context: Context, result: ControllerApprovalStore.Removal): Boolean {
            if (result != ControllerApprovalStore.Removal.FAILED) return true
            instance?.apply {
                started = false
                clearTransportAuthorization()
                ble.stop()
                stopSelf()
            }
            HostControlStore(context).setEnabled(false)
            android.widget.Toast.makeText(context,
                "Couldn’t save removal. Phone control stopped. Unpair the device before restarting.",
                android.widget.Toast.LENGTH_LONG).show()
            return false
        }
    }
    private val main = Handler(Looper.getMainLooper())
    val epoch = Wire.hostEpoch()
    lateinit var sources: SourceRegistry; private set
    private lateinit var ble: BlePeripheral
    private val report = CompanionReport()
    private val approved by lazy { ControllerApprovalStore(this) }
    private val phoneMusic by lazy {
        val preferences = getSharedPreferences("library-options", Context.MODE_PRIVATE)
        PhoneMusicSource(SourceRegistry.PACKAGES,
            installed = { packageManager.getApplicationInfo(it, 0).enabled },
            read = { preferences.getString("phoneSource", null) },
            write = { preferences.edit().putString("phoneSource", it).apply() })
    }
    private val authorization = AuthorizationSession()
    private val appLinks = mutableMapOf<String, AuthenticatedLink>()
    private val ledgers = mutableMapOf<String, CommandLedger>()
    private val controlGrants = mutableMapOf<String, MutableMap<String, AuthorizationSession.Lease>>()
    private val mutationGate = MutationGate()
    val activeControllers get() = authorization.snapshot()
    private val updates = mutableMapOf<AuthorizationSession.Lease, StateChanges>()
    private val clocks = mutableMapOf<AuthorizationSession.Lease, LyricClock>()
    private val pairing = PairingWindow<BluetoothDevice>(SystemClock::elapsedRealtime)
    private val ownerConsent = OwnerSetupConsent<AuthorizationSession.Lease>(SystemClock::elapsedRealtime)
    private var testPeer: AuthorizationSession.Lease? = null
    internal val approvalTests = ApprovalTestManager(main, ::testController, { approved.trust(it) },
        { args, binding, done -> verifyPhone(args, binding, testOnly = true, done = done) }) {
        observer?.invoke()
    }
    internal fun testController(): AuthorizationSession.Lease? {
        val lease = activeControllers.singleOrNull() ?: return null
        if (lease !== testPeer || !started || instance !== this || pairing.remainingMs > 0L ||
            approved.hasRequest || !radioOn()) return null
        val peer = ble.controller(lease.controller) ?: return null
        return lease.takeIf { authorized(peer, lease) }
    }
    private val attestations by lazy { AndroidAppAttestation.forPlayer(applicationContext) }
    private val proofWorker = java.util.concurrent.Executors.newSingleThreadExecutor()
    private var checkingPhone: Any? = null
    internal val accountSetup get() = directSetup && pairing.directTicket is AccountWindow
    internal val playerSetup get() = directSetup && (pairing.directTicket is PlayerWindow || pairing.directTicket is AccountWindow)
    internal val directSetup get() = pairing.directTicket != null && pairing.remainingMs > 0L
    internal fun ownerWitness(): AuthorizationSession.Lease? {
        val lease = activeControllers.singleOrNull() ?: return null
        val device = ble.controller(lease.controller) ?: return null
        if (!started || instance !== this || !authorized(device, lease) || !approved.trust(lease.controller).computerApproved)
            return null
        return lease
    }
    internal fun beginOwnerSetup() = ownerWitness()?.let(ownerConsent::begin)
    internal fun cancelOwnerSetup(ticket: OwnerSetupConsent.Ticket<AuthorizationSession.Lease>) = ownerConsent.cancel(ticket)
    internal fun ownerSetupCurrent(ticket: OwnerSetupConsent.Ticket<AuthorizationSession.Lease>) =
        ownerConsent.current(ticket, ownerWitness())
    internal fun consumeOwnerSetup(ticket: OwnerSetupConsent.Ticket<AuthorizationSession.Lease>) =
        ownerConsent.consume(ticket, ownerWitness())
    internal val pending get() = pairing.pending
    private val pairingExpiry = Runnable {
        closePairing()
        record("PAIRING_EXPIRED: start phone setup again to approve a new controller")
    }
    var status = "Starting"; private set
    var observer: (() -> Unit)? = null
    private var started = false
    private var foregroundMessage: String? = null
    private val radio = HostRadioRecovery()
    private val transportRecovery = HostTransportBackoff()
    private var retryOnOpen = false
    private val transportFaults = HostTransportFaults(SystemClock::elapsedRealtime, schedule = { delay, action ->
        val task = Runnable { action() }; main.postDelayed(task, delay)
        val cancel: () -> Unit = { main.removeCallbacks(task) }; cancel
    })
    private var peripheralGeneration = 0L
    private fun newLyricClock() = LyricClock(SystemClock::elapsedRealtime, { sources.lyricClock() }) { delay, tick ->
        val task = Runnable { tick() }
        main.postDelayed(task, delay)
        val cancel: () -> Unit = { main.removeCallbacks(task) }
        cancel
    }
    private var lastTimerMs: Long? = null
    private var lastTimerAt = 0L
    private val mangoTimer = MangoTimeFeed<AuthorizationSession.Lease>(
        target = { sources.mangoTimeTarget() },
        read = { track -> MangoAccessibilityService.instance?.visibleTime(track) },
        ready = { lease -> ble.controller(lease.controller)?.let {
            authorized(it, lease) && ble.canUpdateClock(it, mangoTime = true)
        } == true },
        matches = { lease, key -> updates[lease]?.canDeliverMangoTime(key) == true },
        now = SystemClock::elapsedRealtime,
        send = { lease, key, time, observedAt ->
            ble.controller(lease.controller)?.let { device ->
                sources.observeMangoTime(key, time, observedAt)
                reply(device, JSONObject(), "MANGO_TIME", JSONObject().put("key", key).put("position", time),
                    lease, clockAt = observedAt)
                lastTimerMs = time
                lastTimerAt = observedAt
            }
        }
    ) { delay, tick ->
        val task = Runnable { tick() }
        main.postDelayed(task, delay)
        val cancel: () -> Unit = { main.removeCallbacks(task) }
        cancel
    }

    // For the existing DUMP-protected debug receiver only. No file, track
    // name, key, controller identity, extra UI read or source selection.
    internal fun mangoTimerDiagnostic(): String {
        val age = if (lastTimerMs == null) -1L else SystemClock.elapsedRealtime() - lastTimerAt
        val status = MangoAccessibilityService.instance?.timerStatus ?: "inactive"
        return "readers=${mangoTimer.size} lastMs=${lastTimerMs ?: -1L} ageMs=$age status=$status"
    }
    private var transportRecoveryTask: Runnable? = null
    val recovering get() = transportRecoveryTask != null
    val transportNeedsRestart get() = started && !ble.isRunning && !recovering
    val advertising get() = ble.isAdvertising
    val advertisingUnsupported get() = ble.advertisingUnsupported
    val joining get() = ble.hasPeers && activeControllers.isEmpty()
    internal val canInvite get() = ble.isRunning && ble.isAdvertising && ble.canInvite &&
        approvalTests.active == null && !approved.hasRequest && pending == null && pairingRemainingMs == 0L
    private val bonds = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == BluetoothAdapter.ACTION_STATE_CHANGED) {
                updateRadio(intent.getIntExtra(BluetoothAdapter.EXTRA_STATE, BluetoothAdapter.ERROR))
                return
            }
            if (intent.action == Intent.ACTION_SCREEN_ON || intent.action == Intent.ACTION_SCREEN_OFF ||
                intent.action == Intent.ACTION_USER_PRESENT) {
                val visible = intent.action != Intent.ACTION_SCREEN_OFF
                if (!visible) {
                    ownerConsent.clear()
                    approvalTests.clear()
                    if (directSetup) closePairing()
                }
                // Handler deadlines pause during deep sleep. Check the elapsed
                // deadline before showing a request again after wake.
                if (visible && pairing.expired) pairingExpiry.run()
                if (!visible) authorization.forEachCurrent { lease ->
                    ble.controller(lease.controller)?.let(ble::discardWaitingClocks)
                }
                mangoTimer.displayChanged(visible)
                if (intent.action != Intent.ACTION_SCREEN_ON) sources.externalStateChanged()
                return
            }
            if (intent.action != BluetoothDevice.ACTION_BOND_STATE_CHANGED) return
            val state = intent.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, -1)
            val previous = intent.getIntExtra(BluetoothDevice.EXTRA_PREVIOUS_BOND_STATE, -1)
            val device = if (Build.VERSION.SDK_INT >= 33) intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java) else @Suppress("DEPRECATION") intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
            if (device != null && checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED) {
                val address = device.address
                val saved = address in approved.identities() || address == approved.pending()?.address
                val subscribed = address in appLinks || ble.setupLink(device) != null || ble.controller(address) != null
                when (ControllerBondChange.resolve(previous, state, saved, subscribed)) {
                    ControllerBondChange.REVOKE -> revokeController(address, if (state == BluetoothDevice.BOND_NONE)
                        "OS bond removed; associated approval revoked" else "New OS pairing requires fresh approval")
                    // The peripheral's disconnect callback discards the challenge,
                    // pending code, lease, queued replies and partial requests.
                    ControllerBondChange.DISCONNECT -> ble.disconnect(device)
                    ControllerBondChange.NONE -> Unit
                }
            }
        }
    }
    private data class RequestWindow(var start: Long, var count: Int = 0)
    private val requestWindows = mutableMapOf<String, RequestWindow>()
    override fun onBind(intent: Intent?) = null
    override fun onCreate() {
        super.onCreate(); instance = this
        if (!CompanionReport.removeLegacySnapshot(filesDir))
            android.util.Log.w("DX340Remote", "Old private diagnostic could not be removed")
        sources = SourceRegistry(this, ComponentName(this, SessionListener::class.java),
            AppleUiAdapterProvider(this), MangoUiAdapterProvider(this), initialSource = phoneMusic.initial()) {
            onSourceChanged()
        }
        ble = newPeripheral()
        val events = IntentFilter(BluetoothDevice.ACTION_BOND_STATE_CHANGED).apply {
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
            addAction(Intent.ACTION_SCREEN_OFF); addAction(Intent.ACTION_USER_PRESENT)
            addAction(Intent.ACTION_SCREEN_ON)
        }
        if (Build.VERSION.SDK_INT >= 33) registerReceiver(bonds, events, Context.RECEIVER_EXPORTED) else registerReceiver(bonds, events)
    }
    private fun newPeripheral(): BlePeripheral {
        val generation = ++peripheralGeneration
        return BlePeripheral(this, { text ->
            if (generation == peripheralGeneration && instance === this) {
                record(text)
            }
        }, { approved.pin(it.address) != null }, { pairing.allowsSetup(activeControllers.isNotEmpty()) }, { device ->
            if (generation == peripheralGeneration && instance === this) {
                transportFaults.clear()
                val known = authorization.current(device.address) != null || approved.pin(device.address) != null
                appLinks.remove(device.address)
                dropController(device.address)
                pairing.disconnected(device, approvedPeer = known)
                if (pairingRemainingMs == 0L && !pairing.expired) main.removeCallbacks(pairingExpiry)
                requestWindows.remove(device.address)
                refreshNotice()
                observer?.invoke()
            }
        }, { device, bytes ->
            if (generation == peripheralGeneration && instance === this && started) receive(device, bytes)
        }, transportFaults::ignoreCompletion, transportFaults::withholdWriteResponse,
            lyricProgress = { device ->
                if (generation == peripheralGeneration && instance === this) {
                    authorization.current(device.address)?.let { lease ->
                        mangoTimer.lyricProgress(lease) { authorized(device, it) }
                    }
                }
            }) { retryable ->
            if (generation == peripheralGeneration && instance === this) {
                clearTransportAuthorization()
                radio.startFailed()
                if (retryable) recoverClosedTransport(generation)
            }
        }
    }

    internal fun armMissedIndicationCallback(expectedEpoch: String) = armTransportDiagnostic(expectedEpoch,
        transportFaults::arm, "DIAGNOSTIC_CALLBACK_ARMED: one successful callback")
    internal fun armWithheldWriteResponse(expectedEpoch: String) = armTransportDiagnostic(expectedEpoch,
        transportFaults::armWrite, "DIAGNOSTIC_WRITE_RESPONSE_ARMED: one valid input frame")
    internal fun armMissedStateReply(expectedEpoch: String) = armTransportDiagnostic(expectedEpoch,
        transportFaults::armStateReply, "DIAGNOSTIC_STATE_ARMED: one successful GET_STATE reply")
    private fun armTransportDiagnostic(expectedEpoch: String, arm: (Any) -> Boolean, message: String): Boolean {
        require(expectedEpoch == epoch) { "STALE_HOST" }
        val lease = activeControllers.singleOrNull() ?: return false
        val device = ble.controller(lease.controller) ?: return false
        if (instance !== this || !started || !HostControlStore(this).enabled || !radioOn() ||
            authorization.current(device.address) == null || !verified(device)) return false
        val token = ble.idleControllerToken(device) ?: return false
        if (!arm(token)) return false
        record("$message on current idle controller; expires in 20 seconds")
        return true
    }

    private fun radioOn() = HostControlStore.permissionsGranted(this) && runCatching {
        getSystemService(BluetoothManager::class.java).adapter?.isEnabled == true
    }.getOrDefault(false)

    // A foreground return can try one more time after transient failures.
    // Reopening the activity never clears the rolling limit or enables pairing.
    fun retryIfDormant() {
        if (retryOnOpen && transportNeedsRestart && radioOn()) recoverClosedTransport(peripheralGeneration, reopened = true)
    }

    private fun recoverClosedTransport(generation: Long, reopened: Boolean = false) {
        if (!started || instance !== this || generation != peripheralGeneration || recovering || ble.isRunning) return
        val enabled = HostControlStore(this).enabled
        val permissions = HostControlStore.permissionsGranted(this)
        val radioReady = radioOn()
        if (!enabled || !permissions || !radioReady) return
        val delay = transportRecovery.delayMs(SystemClock.elapsedRealtime(), enabled, permissions, radioReady, reopened)
        if (delay == null) {
            if (!retryOnOpen) record("BLE_START_FAILED: automatic transport recovery unavailable; use Restart phone control")
            retryOnOpen = true
            return
        }
        retryOnOpen = false
        transportRecoveryTask = Runnable {
            transportRecoveryTask = null
            if (instance !== this || !started || generation != peripheralGeneration || ble.isRunning) return@Runnable
            val stillEnabled = HostControlStore(this).enabled
            if (!transportRecovery.request(SystemClock.elapsedRealtime(), stillEnabled, HostControlStore.permissionsGranted(this), radioOn())) {
                if (stillEnabled && radioOn()) {
                    retryOnOpen = true
                    record("BLE_START_FAILED: automatic transport recovery unavailable; use Restart phone control")
                }
                return@Runnable
            }
            updateRadio(BluetoothAdapter.STATE_ON)
        }.also { main.postDelayed(it, delay) }
        record("BLUETOOTH_RECOVERING: retry in ${delay}ms; pending commands are not replayed")
    }

    private fun dropController(address: String) {
        val lease = authorization.current(address) ?: return
        if (testPeer === lease) testPeer = null
        approvalTests.disconnected(lease)
        ownerConsent.disconnected(lease)
        authorization.revoke(address)
        clocks.remove(lease)?.clear()
        mangoTimer.set(lease, false)
        updates.remove(lease)
        val last = activeControllers.isEmpty()
        sources.controllerLeft(lease, last)
        if (last) main.removeCallbacks(pushState)
    }

    private fun clearTransportAuthorization() {
        approvalTests.clear()
        testPeer = null
        ownerConsent.clear()
        appLinks.clear()
        activeControllers.forEach { dropController(it.controller) }
        transportFaults.clear()
        authorization.clear()
        pairing.close()
        main.removeCallbacks(pairingExpiry)
        requestWindows.clear(); main.removeCallbacks(pushState)
        // Preserve command ledgers and old control grants: an old mutation ID
        // must remain rejected after fresh authorization in this same host epoch.
    }
    private fun updateRadio(adapterState: Int) {
        if (!HostControlStore.permissionsGranted(this)) {
            clearTransportAuthorization(); ble.stop(); stopSelf(); return
        }
        val state = when (adapterState) {
            BluetoothAdapter.STATE_OFF -> HostRadioRecovery.State.OFF
            BluetoothAdapter.STATE_TURNING_OFF -> HostRadioRecovery.State.TURNING_OFF
            BluetoothAdapter.STATE_TURNING_ON -> HostRadioRecovery.State.TURNING_ON
            BluetoothAdapter.STATE_ON -> if (getSystemService(BluetoothManager::class.java).adapter?.isEnabled == true)
                HostRadioRecovery.State.ON else HostRadioRecovery.State.UNKNOWN
            else -> HostRadioRecovery.State.UNKNOWN
        }
        if (state == HostRadioRecovery.State.OFF || state == HostRadioRecovery.State.TURNING_OFF) {
            transportRecoveryTask?.let(main::removeCallbacks); transportRecoveryTask = null
        }
        if (state == HostRadioRecovery.State.ON && recovering) return
        when (radio.update(state, started && HostControlStore(this).enabled)) {
            HostRadioRecovery.Action.STOP -> {
                clearTransportAuthorization(); ble.stop()
                record("BLUETOOTH_PAUSED: transport closed; turn Bluetooth on to restore saved phone control")
            }
            HostRadioRecovery.Action.START -> {
                retryOnOpen = false
                clearTransportAuthorization(); ble.stop()
                // A new callback/queue instance isolates late events from the closed server.
                ble = newPeripheral()
                ble.start()
            }
            HostRadioRecovery.Action.NONE -> Unit
        }
        refreshNotice()
    }

    private fun notification(message: String): Notification {
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 1, Intent(this, HostService::class.java).setAction("STOP"), PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, "ble").setSmallIcon(android.R.drawable.stat_sys_data_bluetooth)
            .setContentTitle("DAP Companion").setContentText(message).setContentIntent(open)
            .addAction(Notification.Action.Builder(null, "Stop phone control", stop).build())
            .setOnlyAlertOnce(true).setShowWhen(false).setOngoing(true).build()
    }
    private val updateNotice = Runnable {
        if (!started || instance !== this) return@Runnable
        val message = HostNotice.message(radioOn(), recovering, transportNeedsRestart,
            advertising, activeControllers.size, pending != null, advertisingUnsupported)
        if (message == foregroundMessage) return@Runnable
        val manager = getSystemService(NotificationManager::class.java)
        if (manager.areNotificationsEnabled()) manager.notify(340, notification(message))
        foregroundMessage = message
    }
    private fun refreshNotice() {
        // Coalesce transient GATT teardown and start callbacks. No timer or polling.
        if (started && !main.hasCallbacks(updateNotice)) main.post(updateNotice)
    }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val control = HostControlStore(this)
        val start = if (intent?.action == "BOOT" && !control.resumeAtBoot) HostControlChoice.Start.STOP
            else control.choice().resolve(intent?.action, HostControlStore.permissionsGranted(this))
        if (start == HostControlChoice.Start.STOP) { stopSelf(); return START_NOT_STICKY }
        if (intent?.action in listOf("START", "PAIR", "PROBE")) {
            transportRecoveryTask?.let(main::removeCallbacks); transportRecoveryTask = null
            transportRecovery.explicitRestart()
            if (transportNeedsRestart) { clearTransportAuthorization(); ble.stop(); radio.startFailed() }
        }
        if (!started) {
            val bonded = runCatching {
                getSystemService(BluetoothManager::class.java).adapter?.takeIf { it.isEnabled }?.bondedDevices?.map { it.address }?.toSet()
            }.getOrNull()
            if (!removalSaved(this, approved.retainBonded(bonded))) return START_NOT_STICKY
            val nm = getSystemService(NotificationManager::class.java)
            nm.createNotificationChannel(NotificationChannel("ble", "Bluetooth remote", NotificationManager.IMPORTANCE_LOW))
            val message = if (radioOn()) HostNotice.STARTING else HostNotice.OFF
            startForeground(340, notification(message), android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            foregroundMessage = message
            started = true
            sources.start()
        }
        updateRadio(getSystemService(BluetoothManager::class.java).adapter?.state ?: BluetoothAdapter.ERROR)
        when (start) {
            HostControlChoice.Start.PAIR -> openPairing()
            HostControlChoice.Start.PROBE -> { sources.refresh(); sources.probeBrowsers() }
            else -> Unit
        }
        if (intent?.action == "RESTORE") record("PACKAGE_UPDATE_RECOVERED: saved phone control enabled; fresh authorization required")
        if (intent?.action == "RESUME") record("VISIBLE_RECOVERY: restored saved phone control")
        if (intent?.action == "BOOT") record("BOOT_RECOVERY: restored saved phone control")
        if (intent == null) record("SERVICE_RECOVERED: saved phone control enabled; Bluetooth state rechecked; fresh authorization required")
        // Recover an enabled remote after process loss without redelivering PAIR,
        // PROBE or a playback action. Explicit Stop and permission loss exit above.
        return START_STICKY
    }
    fun openPairing() {
        if (directSetup || approvalTests.active != null) return
        if (!approved.ready()) {
            record("AUTHORITY_REQUIRED: choose the trusted computer in Companion first")
            return
        }
        if (!ble.isRunning || activeControllers.isNotEmpty() || ble.hasPeers) {
            record("PAIRING_UNAVAILABLE: wait for the current connection to finish"); return
        }
        if (!HostControlStore.permissionsGranted(this) || getSystemService(BluetoothManager::class.java).adapter?.isEnabled != true) {
            record("BLUETOOTH_OFF: turn Bluetooth on before setting up a new phone"); return
        }
        pairing.open()
        main.removeCallbacks(pairingExpiry)
        main.postDelayed(pairingExpiry, pairing.remainingMs)
        record("PAIRING_WINDOW:60 seconds; approve OS pairing and controller locally")
    }
    internal fun openDirect(permit: OwnerPin.Permit, account: Boolean = false, player: Boolean = false): Boolean {
        if (approvalTests.active != null || instance !== this || !started || !radioOn() || !ble.isRunning ||
            !HostControlStore(this).enabled || !canInvite ||
            (!player && (activeControllers.isNotEmpty() || ble.hasPeers))) return false
        check(!account || !player)
        if (player) pairing.openPlayer(permit)
        else if (account) pairing.openAccount(permit, AccountAuthority.configured ?: return false)
        else pairing.openDirect(permit)
        main.removeCallbacks(pairingExpiry)
        main.postDelayed(pairingExpiry, pairing.remainingMs)
        record(if (player) "PAIRING_WINDOW: verify on this player within one minute"
            else if (account) "PAIRING_WINDOW: account verification available for one minute"
            else "PAIRING_WINDOW: direct Android verification available for one minute")
        return true
    }
    val pairingRemainingMs get() = pairing.remainingMs
    private fun closePairing() {
        main.removeCallbacks(pairingExpiry)
        pairing.close()
        ble.disconnectUnapproved()
    }
    internal fun cancelPairing(expected: PairingWindow.Request<BluetoothDevice>?) {
        if (expected !== pending || pairingRemainingMs == 0L) return
        closePairing()
        record("PAIRING_CANCELLED: setup closed, existing approvals unchanged")
    }
    internal fun comparison(request: PairingWindow.Request<BluetoothDevice>): AuthenticatedLink.Comparison? {
        val device = request.device
        if (!playerSetup || pending !== request || ble.setupLink(device) !== request.link ||
            !radioOn() || !bonded(device) || !pairing.allowsSetup(activeControllers.isNotEmpty()) || approved.hasRequest) return null
        return appLinks[device.address]?.comparison(pairing.directTicket, approved.trust(device.address))
    }

    internal fun approve(request: PairingWindow.Request<BluetoothDevice>, code: String): PairingWindow.Result {
        if (playerSetup) return PairingWindow.Result.DENIED
        return completeApproval(request, code, null)
    }

    internal fun confirmMatching(request: PairingWindow.Request<BluetoothDevice>, displayed: AuthenticatedLink.Comparison): PairingWindow.Result {
        if (comparison(request) !== displayed) return PairingWindow.Result.DENIED
        return completeApproval(request, null, displayed)
    }

    private fun completeApproval(request: PairingWindow.Request<BluetoothDevice>, code: String?,
                                 displayed: AuthenticatedLink.Comparison?): PairingWindow.Result {
        val device = request.device
        val trust = approved.trust(device.address)
        val link = appLinks[device.address] ?: return PairingWindow.Result.DENIED
        val direct = pairing.directTicket
        if (direct == null && trust.certificate == null) return PairingWindow.Result.DENIED
        val pin = when {
            displayed != null -> link.confirmedKey(displayed, direct, trust) ?: return PairingWindow.Result.DENIED
            code == null -> return PairingWindow.Result.DENIED
            direct != null -> link.directPin(code, direct, trust)
            else -> link.approvalPin(code, trust)
        }
        val result = try {
            pairing.approve(request, ble.setupLink(device), radioOn() && bonded(device),
                started && instance === this && pairing.allowsSetup(activeControllers.isNotEmpty()) &&
                    HostControlStore(this).enabled,
                codeMatches = pin != null) {
                if (direct != null) {
                    check(direct === pairing.directTicket)
                    check((direct is AccountWindow) == (link.account != null))
                    link.bindDirect(approved.approveDirect(it.address, checkNotNull(pin), link.account, player = (direct as? PlayerWindow)?.takeUnless { it.hardware }))
                } else approved.approve(it.address, checkNotNull(pin))
            }
        } catch (_: Exception) {
            closePairing()
            record("APPROVAL_DENIED: could not save this app approval")
            return PairingWindow.Result.DENIED
        }
        when (result) {
            PairingWindow.Result.APPROVED -> {
                closePairing()
                record("CONTROLLER_APPROVED: reconnect or retry authorization")
            }
            PairingWindow.Result.CLOSED -> {
                closePairing()
                record("APPROVAL_DENIED: setup closed after three incorrect codes")
            }
            else -> Unit
        }
        return result
    }
    fun revokeController(address: String, reason: String = "Controller approval revoked; OS bond retained") {
        approvalTests.clear()
        appLinks.remove(address)
        dropController(address)
        if (pending?.device?.address == address) closePairing()
        if (!removalSaved(this, approved.revoke(address))) return
        // Keep the request ledger across reapproval so an old control ID cannot execute twice.
        ble.revoke(address, epoch)
        record("ACCESS_REVOKED: $reason")
    }
    fun revokeAll() {
        clearTransportAuthorization()
        if (!removalSaved(this, approved.revokeAll())) return
        ble.revoke(null, epoch)
        record("ACCESS_REVOKED: All controller approvals revoked; pairing closed; OS bonds retained")
    }
    private fun record(text: String) {
        status = text
        report.record(text)
        if (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0)
            android.util.Log.i("DX340Remote", text)
        refreshNotice()
        observer?.invoke()
    }
    fun diagnostic(): String = report.snapshot(Build.VERSION.SDK_INT, activeControllers.size,
        sources::available) { sources.capabilities(it) }.toString(2)
    private fun encodeReply(request: JSONObject, type: String, data: JSONObject): String {
        val result = JSONObject().put("v", 1).put("id", request.optString("id")).put("hostEpoch", epoch).put("type", type).put("data", data).toString()
        return if (result.toByteArray(Charsets.UTF_8).size <= 65536) result else JSONObject().put("v", 1).put("id", request.optString("id")).put("hostEpoch", epoch).put("type", "ERROR").put("data", JSONObject().put("code", "RESPONSE_TOO_LARGE")).toString()
    }
    private fun bonded(device: BluetoothDevice) =
        checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED &&
            runCatching { device.bondState == BluetoothDevice.BOND_BONDED }.getOrDefault(false)

    private fun verified(device: BluetoothDevice) = appLinks[device.address]?.trusted(approved.trust(device.address)) == true

    private fun authorized(device: BluetoothDevice, lease: AuthorizationSession.Lease?) =
        lease != null && lease.controller == device.address && authorization.isCurrent(lease) &&
            ble.controller(device.address) == device && bonded(device) && verified(device)

    private fun reply(device: BluetoothDevice, request: JSONObject, type: String, data: JSONObject = JSONObject(),
                      requiredLease: AuthorizationSession.Lease? = null, clockAt: Long? = null,
                      lyricRequestAt: Long? = null): String {
        val safeResult = encodeReply(request, type, data)
        val current = authorization.current(device.address)
        if ((requiredLease == null || requiredLease === current) && ReplyAccess.maySend(type, bonded(device),
                verified(device), current != null && ble.controller(device.address) == device)) {
            val operation = request.optString("type")
            val localLyrics = operation == "GET_LYRICS" && type == "RESULT" &&
                (data.opt("format") == "music-lrc" || data.opt("format") == MusicLyricCompression.FORMAT)
            ble.send(device, safeResult.toByteArray(Charsets.UTF_8), ReplyPriority.forOperation(operation),
                watchUpdate = (type == "STATE_CHANGED" || type == "MANGO_TIME") && current != null && updates[current]?.watchUpdates == true,
                localLyrics = localLyrics, clockAt = clockAt, lyricRequestAt = lyricRequestAt)
        }
        return safeResult
    }

    private fun onSourceChanged() {
        if (!::sources.isInitialized) return
        clocks.values.toList().forEach { it.changed() }
        mangoTimer.changed()
        observer?.invoke()
        if (activeControllers.isNotEmpty()) scheduleState()
    }

    // Bound the delay from the first event even while another remote is refreshing.
    private fun scheduleState() {
        if (!main.hasCallbacks(pushState)) main.postDelayed(pushState, 150)
    }

    private val pushState = Runnable {
        val sample = sources.observeState()
        authorization.forEachCurrent { lease ->
            val device = ble.controller(lease.controller)
            if (device == null || !authorized(device, lease)) {
                dropController(lease.controller)
                if (device != null) ble.disconnect(device)
            } else updates[lease]?.let { delivery ->
                delivery.push(sample)?.let { state ->
                    reply(device, JSONObject(), "STATE_CHANGED", state, lease)
                }
                requestPlaybackPicture(lease, delivery)
            }
        }
    }

    private fun requestPlaybackPicture(lease: AuthorizationSession.Lease, delivery: StateChanges) {
        if (delivery.acceptsArtwork) sources.requestPlaybackPicture {
            updates[lease] === delivery && delivery.acceptsArtwork &&
                ble.controller(lease.controller)?.let { authorized(it, lease) } == true
        }
    }

    private fun joined(device: BluetoothDevice) {
        ownerConsent.clear()
        if (activeControllers.size != 1) approvalTests.clear()
        if ((pairingRemainingMs > 0L || pending != null) && !pairing.keepOnJoin(device)) closePairing()
        ble.setControlling(device, true)
        sources.controllerJoined()
        record("CONTROLLER_CONNECTED: approved controllers=${activeControllers.size}, playback unchanged")
    }

    private fun grantState(lease: AuthorizationSession.Lease, request: JSONObject): JSONObject {
        val configured = runCatching { OwnerSecurity.pin(this).configured }.getOrNull()
        val firstPinAvailable = approved.trust(lease.controller).computerApproved && configured == false
        val supportsTest = request.optJSONObject("args")?.opt("approvalTest") == ApprovalTestProtocol.VERSION
        if (supportsTest && configured == true && testPeer !== lease) {
            testPeer = lease
            observer?.invoke()
        }
        val ordered = authorization.ordered(lease)
        val delivery = updates.getOrPut(lease) {
            val args = request.optJSONObject("args")
            StateChanges(watchUpdates = args?.opt("watchUpdates") == true,
                watchLyrics = args?.opt("watchLyrics") == true,
                watchArtwork = args?.opt("watchArtwork") == true,
                musicLyricsZlib = args?.opt(MusicLyricCompression.CAPABILITY) == true)
        }
        val timer = request.optJSONObject("args")?.opt("mangoTime") as? Boolean
        if (timer != null) mangoTimer.set(lease, timer)
        val state = delivery.full(sources.observeState())
        requestPlaybackPicture(lease, delivery)
        return JSONObject().put("authorized", true).put("state", state)
            .put("canConfirmOwner", firstPinAvailable)
            .put("approvalTest", ApprovalTestProtocol.VERSION.takeIf { supportsTest && testPeer === lease })
            .put("requestSeries", ordered.series).put("requestCursor", ordered.cursor.toString())
            .apply {
                if (timer != null) put("mangoTime", true)
                if (delivery.watchArtwork) put("watchArtwork", true)
                if (delivery.watchUpdates) put("watchUpdates", true)
                else put("sources", sources.sources(includeProbe = false))
            }
    }
    private fun legacyLedger(controller: String): CommandLedger =
        ledgers.getOrPut(controller) { require(ledgers.size < PeerAdmission.MAX_CONTROLLERS) { "SESSION_LIMIT" }; CommandLedger() }
    private fun receive(device: BluetoothDevice, bytes: ByteArray) {
        var request = JSONObject()
        var ledger: CommandLedger? = null
        var reserved = false
        var gateLease: MutationGate.Lease? = null
        fun releaseGate() {
            val previous = gateLease ?: return
            gateLease = null
            mutationGate.leave(previous)
            // A confirmed write can complete before Android sends the matching observer event.
            if (instance === this && activeControllers.isNotEmpty()) scheduleState()
        }
        var requestLease: AuthorizationSession.Lease? = null
        fun respond(type: String, data: JSONObject = JSONObject(), lyricRequestAt: Long? = null) =
            reply(device, request, type, data, requestLease, lyricRequestAt = lyricRequestAt)
        try {
            val now = SystemClock.elapsedRealtime()
            val window = requestWindows.getOrPut(device.address) { RequestWindow(now) }
            if (now - window.start > 1000) { window.count = 0; window.start = now }
            if (++window.count > 20 || !bonded(device)) { ble.disconnect(device); return }
            val link = appLinks.getOrPut(device.address) {
                if (ble.setupLink(device) == null) { ble.disconnect(device); return }
                AuthenticatedLink()
            }
            val input = try {
                link.read(bytes, epoch, approved.trust(device.address),
                    pairing.allowsSetup(activeControllers.isNotEmpty()) && (directSetup || approved.ready()),
                    pairing.directTicket)
            } catch (_: SecurityException) {
                ble.disconnect(device)
                record("APP_PROOF_INVALID: connection closed")
                return
            }
            request = input.request
            val text = when (input) {
                is AuthenticatedLink.Greeting -> { respond("HELLO", input.data); return }
                is AuthenticatedLink.Refused -> error(input.reason)
                is AuthenticatedLink.Attest -> {
                    val subscription = checkNotNull(ble.setupLink(device)) { "APP_SETUP_REQUIRED" }
                    check(directSetup && pairing.directTicket === input.ticket) { "APP_SETUP_REQUIRED" }
                    val proof = input.request.optJSONObject("args") ?: error("DIRECT_UNAVAILABLE")
                    verifyPhone(proof, input.binding) { valid ->
                        if (appLinks[device.address] !== link || ble.setupLink(device) !== subscription ||
                            pairing.directTicket !== input.ticket || !directSetup || !bonded(device) ||
                            !pairing.allowsSetup(activeControllers.isNotEmpty()) || !radioOn()) return@verifyPhone
                        if (!valid || approved.hasRequest || !pairing.request(device, subscription)) {
                            pairing.close()
                            main.removeCallbacks(pairingExpiry)
                            respond("ERROR", JSONObject().put("code", "DIRECT_UNAVAILABLE"))
                            record("APPROVAL_DENIED: use certificate setup to verify this phone")
                        } else {
                            link.acceptAttestation(input, pairing.directTicket)
                            record("NEW_CONTROLLER: Android app verified, check the eight digits")
                            respond("ERROR", JSONObject().put("code", "LOCAL_APPROVAL_REQUIRED"))
                        }
                    }
                    return
                }
                is AuthenticatedLink.Account -> {
                    val subscription = checkNotNull(ble.setupLink(device)) { "ACCOUNT_SETUP_REQUIRED" }
                    check(accountSetup && pairing.directTicket === input.ticket) { "ACCOUNT_SETUP_REQUIRED" }
                    val proof = input.request.getJSONObject("args").getString("accountProof")
                    checkProof({
                        input.ticket.authority.verifySession(proof, input.binding, System.currentTimeMillis())
                    }) { grant ->
                        if (appLinks[device.address] !== link || ble.setupLink(device) !== subscription ||
                            pairing.directTicket !== input.ticket || !accountSetup || !bonded(device) ||
                            activeControllers.isNotEmpty() || !radioOn()) return@checkProof
                        if (grant == null || approved.hasRequest || !approved.accountMatches(grant) ||
                            !pairing.request(device, subscription)) {
                            pairing.close()
                            main.removeCallbacks(pairingExpiry)
                            respond("ERROR", JSONObject().put("code", "ACCOUNT_SETUP_REQUIRED"))
                            record("APPROVAL_DENIED: verify the account and try setup again")
                        } else {
                            link.acceptAccount(input, pairing.directTicket, grant)
                            record("NEW_CONTROLLER: account verified, check the eight digits")
                            respond("ERROR", JSONObject().put("code", "LOCAL_APPROVAL_REQUIRED"))
                        }
                    }
                    return
                }
                is AuthenticatedLink.Certification -> {
                    check(ble.setupLink(device) != null && pairingRemainingMs > 0 && bonded(device)) { "APP_SETUP_REQUIRED" }
                    approved.request(device.address, input.proof)
                    // This transfer grants nothing. Leave the encrypted link alive
                    // just long enough to tell Remote to show its local public ID.
                    pairing.close()
                    main.removeCallbacks(pairingExpiry)
                    record("CERTIFICATE_REQUEST: waiting for trusted computer")
                    respond("ERROR", JSONObject().put("code", "CERTIFICATE_REQUIRED"))
                    return
                }
                is AuthenticatedLink.Enrollment -> {
                    if (pairing.request(device, ble.setupLink(device))) record("NEW_CONTROLLER: verify the code from Remote")
                    error("LOCAL_APPROVAL_REQUIRED")
                }
                is AuthenticatedLink.Verified -> input.text
            }
            val id = request.getString("id")
            val op = request.getString("type")
            if (op == "AUTHORIZE") {
                requestLease = authorization.authorize(device.address)
                joined(device)
                respond("RESULT", grantState(requestLease, request)); return
            }
            if (op == "REQUEST_CONTROL") {
                ledger = legacyLedger(device.address)
                ledger.begin(id, text)?.let { previous ->
                    val grant = controlGrants[device.address]?.get(id)
                    when {
                        previous == "PENDING" -> respond("ACCEPTED")
                        grant != null && !authorization.isCurrent(grant) -> respond("ERROR", JSONObject().put("code", "CONTROL_REQUEST_USED"))
                        else -> ble.send(device, previous.toByteArray(Charsets.UTF_8))
                    }
                    return
                }
                reserved = true
                val grant = authorization.takeControl(device.address, request.getJSONObject("args").getString("ownershipRevision"))
                requestLease = grant
                controlGrants.getOrPut(device.address) { mutableMapOf() }[id] = grant
                joined(device)
                ledger.finish(id, respond("RESULT", grantState(grant, request)))
                return
            }
            requestLease = authorization.current(device.address)
            require(requestLease != null && authorized(device, requestLease)) { "AUTHORIZATION_DENIED" }
            val delivery = updates[requestLease] ?: error("AUTHORIZATION_DENIED")
            if (op == "WATCH_IDLE") {
                // An ordered hint, not a command. The ATT write already has a
                // response. Never start an indication to a watch going to sleep.
                if (!delivery.watchUpdates) return
                val ordered = authorization.ordered(requestLease)
                if (ordered.begin(id, text) == null) {
                    delivery.dim()
                    mangoTimer.set(requestLease, false)
                    ble.discardWaitingWatchUpdates(device)
                    ordered.finish(id, "")
                    android.util.Log.d("DX340Remote", "WATCH_IDLE")
                }
                return
            }
            ledger = if (id.startsWith(RequestSequence.PREFIX)) authorization.ordered(requestLease)
                else legacyLedger(device.address)
            // Retain only a digest for duplicate checking of sensitive requests.
            val fingerprint = if (op in setOf("CHECK_DIRECT_APPROVAL", "OWNER_CONFIRM", ApprovalTestProtocol.OPERATION))
                InstallationRequest.fingerprint(text.toByteArray(Charsets.UTF_8)) else text
            ledger.begin(id, fingerprint)?.let { previous ->
                if (previous == "PENDING") respond("ACCEPTED", JSONObject().put("outcome", "pending")) else ble.send(device, previous.toByteArray(), ReplyPriority.forOperation(op))
                return
            }
            reserved = true
            if (op in setOf("SELECT_SOURCE", "SET_PLAYING", "NEXT", "PREVIOUS", "SEEK", "PLAY_ITEM", "PLAY_QUEUE_ITEM", "PLAY_ADJACENT", "ADJUST_VOLUME", "SET_SHUFFLE", "SET_REPEAT")) { gateLease = mutationGate.enter(id) }
            val args = request.optJSONObject("args") ?: JSONObject()
            fun result(data: JSONObject) { val value = respond("RESULT", data); ledger.finish(id, value); releaseGate() }
            fun currentState() = delivery.full(sources.observeState())
            fun appState(includeApps: Boolean) = JSONObject().put("state", currentState()).apply {
                if (includeApps && !delivery.watchUpdates) put("sources", sources.sources(includeProbe = false))
            }
            fun playbackError(code: String) = JSONObject().put("code", code).apply {
                if (code == "OUTPUT_CHANGED" || code == "MANGO_PLAYBACK_STOPPED" || code == "MANGO_PLAYBACK_UNCONFIRMED") {
                    // Refresh the approved controller without asking it to repeat the command.
                    runCatching { put("state", currentState()) }
                }
            }
            when (op) {
                ApprovalTestProtocol.OPERATION -> {
                    val current = requestLease
                    approvalTests.receive(current, args) { data ->
                        if (authorized(device, current) && appLinks[device.address] === link) result(data)
                    }
                }
                "OWNER_CHALLENGE", "OWNER_CONFIRM" -> {
                    val witness = ownerWitness()
                    check(witness != null && witness === requestLease) { "OPEN_OWNER_SETUP" }
                    if (op == "OWNER_CHALLENGE") {
                        check(args.length() == 0) { "MALFORMED_MESSAGE" }
                        result(JSONObject().put("ownerChallenge", ownerConsent.challenge(witness)))
                    } else {
                        check(args.length() == 1) { "MALFORMED_MESSAGE" }
                        ownerConsent.confirm(witness, args.getString("ownerChallenge"))
                        result(JSONObject().put("confirmed", true))
                        observer?.invoke()
                    }
                }
                "CHECK_DIRECT_APPROVAL" -> {
                    check(args.length() == 2 && args.has("directChain") && args.has("directProof")) { "MALFORMED_MESSAGE" }
                    val current = requestLease
                    verifyPhone(args, link.checkBinding()) { valid ->
                        if (authorized(device, current) && appLinks[device.address] === link)
                            result(JSONObject().put("compatible", valid))
                    }
                }
                "LIST_SOURCES", "GET_CAPABILITIES" -> {
                    val changed = sources.refreshApps()
                    result(JSONObject().put("sources", sources.sources()).apply {
                        if (changed) put("state", currentState())
                    })
                }
                "GET_STATE", "SUBSCRIBE_STATE" -> {
                    if (op == "SUBSCRIBE_STATE" && args.opt("mangoTime") == false && !args.has("lyricsClock")) {
                        mangoTimer.set(requestLease, false)
                        ble.discardWaitingClocks(device)
                        result(JSONObject().put("mangoTime", false))
                        return
                    }
                    if (op == "SUBSCRIBE_STATE" && args.has("lyricsClock")) {
                        val token = args.opt("lyricsClock") as? String ?: error("INVALID_ARGUMENT")
                        require(token.matches(Regex("[a-f0-9]{32}"))) { "INVALID_ARGUMENT" }
                        val answer = JSONObject().put("lyricsClock", token)
                        if (args.opt("enabled") == false) {
                            clocks[requestLease]?.stop(token)
                        } else {
                            require(args.opt("enabled") == true) { "INVALID_ARGUMENT" }
                            RoutingPolicy.validate(epoch, request.getString("hostEpoch"), sources.selected,
                                request.getString("source"), sources.epoch(sources.selected), request.getString("sourceEpoch"), true)
                            val lease = requestLease
                            val key = args.opt("key") as? String ?: error("INVALID_ARGUMENT")
                            val initial = clocks.getOrPut(lease, ::newLyricClock).start(token, key, {
                                authorized(device, lease)
                            }) { sample ->
                                if (ble.canUpdateClock(device)) {
                                    reply(device, JSONObject(), "LYRICS_CLOCK", JSONObject().put("token", token)
                                        .put("key", sample.key).put("position", sample.progress.position)
                                        .put("speed", sample.progress.speed), lease)
                                }
                            }
                            // The controller may have spent minutes finding lyrics since the
                            // last full state. Start from a fresh observation, even if paused.
                            answer.put("key", initial.key).put("position", initial.progress.position)
                                .put("speed", initial.progress.speed)
                        }
                        result(answer.put("enabled", args.getBoolean("enabled")))
                        return
                    }
                    // Debug-only silence following a genuine acknowledged write.
                    // Consume just this idle read, including its normal refresh
                    // push. A duplicate still finds its result in the ledger.
                    if (op == "GET_STATE" && transportFaults.ignoreStateReply(ble.idleControllerToken(device))) {
                        ledger.finish(id, encodeReply(request, "RESULT", JSONObject().put("state", sources.state())))
                        record("DIAGNOSTIC_STATE_IGNORED: one GET_STATE on the armed controller")
                        return
                    }
                    // Explicit refresh can recover permission/observer state without restarting
                    // the companion or replaying any playback operation.
                    val changed = sources.refreshApps()
                    if (!changed) sources.refresh()
                    val response = delivery.read(sources.observeState(), args.opt("watchRevision") as? String)
                    requestPlaybackPicture(requestLease, delivery)
                    if (op == "GET_STATE") {
                        val visible = args.opt("mangoTime") as? Boolean
                        if (visible != null) {
                            mangoTimer.set(requestLease, visible)
                            if (!visible) ble.discardWaitingClocks(device)
                        }
                    }
                    if (delivery.watchUpdates) {
                        android.util.Log.d("DX340Remote", if (response.has("state")) "WATCH_READ_FULL" else "WATCH_READ_CURRENT")
                    } else if (changed) response.put("sources", sources.sources(includeProbe = false))
                    result(response)
                }
                "SELECT_SOURCE" -> {
                    val changed = sources.refreshApps()
                    if (!sources.available(args.getString("source"))) {
                        ledger.finish(id, respond("ERROR", appState(true).put("code", "MISSING_SOURCE")))
                        releaseGate()
                        return
                    }
                    phoneMusic.choose(args.getString("source"), sources::select)
                    result(appState(changed))
                }
                else -> {
                    RoutingPolicy.validate(epoch, request.getString("hostEpoch"), sources.selected, request.getString("source"), sources.epoch(sources.selected), request.getString("sourceEpoch"), true)
                    val changed = sources.refreshApps(onlySelected = true)
                    val missing = !sources.available(sources.selected)
                    if (changed || missing) {
                        // Never dispatch with an ID from a replaced app or replay the action.
                        val code = if (missing) "MISSING_SOURCE" else "STALE_SOURCE"
                        ledger.finish(id, respond("ERROR", appState(true).put("code", code)))
                        releaseGate()
                        return
                    }
                    if (!sources.matchesOutput(op, args)) {
                        ledger.finish(id, respond("ERROR", playbackError("OUTPUT_CHANGED")))
                        releaseGate()
                        return
                    }
                    when (op) {
                        "BROWSE" -> {
                            respond("ACCEPTED")
                            val covers = args.optJSONArray("knownCovers")?.let { known ->
                                require(known.length() <= 96) { "INVALID_ARGUMENT" }
                                (0 until known.length()).map { known.getString(it).also { key ->
                                    require(key.matches(Regex("[a-f0-9]{16}"))) { "INVALID_ARGUMENT" }
                                } }.toSet()
                            }
                            val parent = when {
                                !args.isNull("section") -> {
                                    require(args.isNull("parent") && sources.selected == AppleMusicAccessibilityService.PACKAGE &&
                                        args.opt("section") in setOf("Playlists", "Artists", "Albums", "Songs")) { "INVALID_ARGUMENT" }
                                    "apple-downloads:" + args.getString("section")
                                }
                                args.isNull("parent") -> null
                                else -> args.optString("parent").takeIf { it.isNotEmpty() }
                            }
                            val page = args.optInt("page", 0)
                            val gridReturn = args.opt("appleGridReturn") == true
                            val songQuery = args.opt("songQuery") as? String
                            if (parent == AppleSongSearch.PARENT || args.has("songQuery")) {
                                require(AppleSongSearch.validRequest(parent, page, args.opt("revision") as? String,
                                    songQuery, sources.selected == AppleMusicAccessibilityService.PACKAGE) &&
                                    !gridReturn && args.isNull("section")) { "INVALID_ARGUMENT" }
                            }
                            if (gridReturn) require(ReplyBudget.supportsGridReturn(args.opt("section") as? String,
                                page, args.isNull("parent") && args.isNull("revision"))) { "INVALID_ARGUMENT" }
                            sources.browseAuthorized(parent, page, if (args.isNull("revision")) null else args.optString("revision"),
                                { authorized(device, requestLease) },
                                covers, gridReturn, songQuery, queueCovers = args.opt("queueCovers") == true) { data, error ->
                                val payload = data ?: JSONObject().put("code", error)
                                if (error == "APPLE_SESSION_STARTED") {
                                    // A one-reply hint for a new section request. Never put
                                    // the old page, item IDs or a play operation in it.
                                    payload.put("state", sources.state().put("appleSectionRestart", JSONObject()
                                        .put("from", request.getString("sourceEpoch"))
                                        .put("section", parent?.substringAfter(':'))))
                                }
                                val value = respond(if (error == null) "RESULT" else "ERROR", payload)
                                ledger.finish(id, value)
                            }
                        }
                        "GET_QUEUE" -> {
                            if (args.has("knownCovers")) respond("ACCEPTED")
                            sources.readQueue(args, { authorized(device, requestLease) }) { data, error ->
                                if (error == null && data != null) result(data)
                                else ledger.finish(id, respond("ERROR", JSONObject().put("code", error ?: "STALE_LIBRARY")))
                            }
                        }
                        "GET_LYRICS" -> {
                            val key = args.opt("key") as? String ?: error("INVALID_ARGUMENT")
                            val musicFile = args.opt("musicFile") == true
                            val version = if (args.has("version")) args.opt("version") as? String
                                ?: error("INVALID_ARGUMENT") else null
                            require(key.matches(Regex("[a-f0-9]{64}")) && (version == null || musicFile) &&
                                args.length() == (if (version != null) 3 else if (musicFile) 2 else 1)) { "INVALID_ARGUMENT" }
                            respond("ACCEPTED")
                            sources.lyrics(key, {
                                authorized(device, requestLease)
                            }, musicFile, version, requestLease) { data, error ->
                                if (error == null && data != null) {
                                    val local = musicFile && version != "list"
                                    if (local) respond("RESULT", delivery.lyricPayload(data), lyricRequestAt = now)
                                    else respond("RESULT", data)
                                } else respond("ERROR", JSONObject().put("code", error ?: "LYRICS_UNAVAILABLE"))
                                // Both kinds of lyric reads are single-use. Duplicate IDs cannot reopen
                                // the player, retain lyric text or display the old track.
                                ledger.finish(id, encodeReply(request, "ERROR", JSONObject().put("code", "EXPIRED_ITEM")))
                            }
                        }
                        "GET_ARTWORK" -> result(sources.getArtwork(args.getString("key"), delivery.watchArtwork))
                        "PLAY_ITEM" -> {
                            respond("ACCEPTED")
                            val payload = JSONObject().put("outcome", "dispatched")
                            sources.playItem(args, {
                                authorized(device, requestLease)
                            }, { renewal -> payload.put("renewal", renewal) }) { error ->
                                val value = if (error == null) respond("RESULT", payload)
                                    else respond("ERROR", playbackError(error))
                                ledger.finish(id, value)
                                releaseGate()
                            }
                        }
                        "SET_PLAYING", "PLAY_ADJACENT" -> {
                            respond("ACCEPTED")
                            fun stillAuthorized() = authorized(device, requestLease)
                            fun complete(error: String?) {
                                val value = respond(if (error == null) "RESULT" else "ERROR", if (error == null) JSONObject().put("outcome", "observed").put("state", currentState()) else JSONObject().put("code", error).put("state", currentState()))
                                ledger.finish(id, value); releaseGate()
                            }
                            if (op == "PLAY_ADJACENT") sources.playAdjacent(args, ::stillAuthorized, ::complete)
                            else sources.setPlaying(args.getBoolean("playing"), stillAuthorized = ::stillAuthorized, done = ::complete)
                        }
                        "PLAY_QUEUE_ITEM" -> {
                            respond("ACCEPTED")
                            sources.playQueueItem(args, { authorized(device, requestLease) }) { error ->
                                val value = when {
                                    error != null -> respond("ERROR", playbackError(error))
                                    args.has("mode") -> respond("RESULT", JSONObject().put("outcome", "observed").put("state", currentState()))
                                    else -> respond("RESULT", JSONObject().put("outcome", "dispatched"))
                                }
                                ledger.finish(id, value); releaseGate()
                            }
                        }
                        "NEXT", "PREVIOUS", "SEEK" -> {
                            sources.command(op, args)
                            result(JSONObject().put("outcome", "dispatched").put("observation", "Await source state; audible completion is not confirmed"))
                        }
                        "ADJUST_VOLUME" -> {
                            val target = args.has("targetVolume")
                            val keys = if (target) setOf("targetVolume", "expectedVolume", "levelToken",
                                "outputRevision", "confirmIncrease") else setOf("delta", "expectedVolume", "profileId")
                            require(args.keys().asSequence().all { it in keys }) { "INVALID_ARGUMENT" }
                            respond("ACCEPTED")
                            val allowed = {
                                authorized(device, requestLease) &&
                                    sources.matchesOutput(op, args)
                            }
                            val finish: (String?) -> Unit = { error ->
                                val data = if (error == null) JSONObject().put("outcome", "observed") else JSONObject().put("code", error)
                                val value = respond(if (error == null) "RESULT" else "ERROR", data.put("state", currentState()))
                                ledger.finish(id, value); releaseGate()
                            }
                            val volume = sources.outputVolume.control
                            if (target) volume.setLevel(args.opt("targetVolume"), args.opt("expectedVolume"),
                                args.opt("levelToken"), args.opt("confirmIncrease"), allowed, finish)
                            else volume.adjust(args.opt("delta"), args.opt("expectedVolume"),
                                args.optString("profileId"), allowed, finish)
                        }
                        else -> error("UNSUPPORTED_CAPABILITY")
                    }
                }
            }
        } catch (e: Exception) {
            if (request.optString("type") == "WATCH_IDLE") return
            val code = e.message?.takeIf { it.matches(Regex("[A-Z_]{3,64}")) } ?: "MALFORMED_MESSAGE"
            val value = respond("ERROR", JSONObject().put("code", code))
            if (reserved) ledger?.finish(request.optString("id"), value)
            releaseGate()
            record("REQUEST_ERROR:$code")
        }
    }
    private fun verifyPhone(args: JSONObject, binding: ByteArray, testOnly: Boolean = false,
                            done: (Boolean) -> Unit) {
        checkProof({ attestations.verify(args, binding, System.currentTimeMillis(), testOnly) }) {
            done(it != null)
        }
    }

    private fun <T : Any> checkProof(verify: () -> T, done: (T?) -> Unit) {
        check(checkingPhone == null) { "DIRECT_CHECK_BUSY" }
        val ticket = Any()
        checkingPhone = ticket
        proofWorker.execute {
            val valid = runCatching(verify).getOrNull()
            main.post {
                if (checkingPhone === ticket) {
                    checkingPhone = null
                    if (started && instance === this) done(valid)
                }
            }
        }
    }

    override fun onDestroy() {
        checkingPhone = null
        proofWorker.shutdownNow()
        started = false
        foregroundMessage = null
        clearTransportAuthorization()
        main.removeCallbacksAndMessages(null)
        unregisterReceiver(bonds)
        ble.stop()
        LibraryWake.cancel()
        sources.close()
        instance = null
        observer?.invoke()
        observer = null
        super.onDestroy()
    }
}
