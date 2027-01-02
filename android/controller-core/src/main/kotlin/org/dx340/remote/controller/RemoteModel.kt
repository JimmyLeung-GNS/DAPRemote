package org.dx340.remote.controller

import android.annotation.SuppressLint
import android.Manifest
import android.bluetooth.BluetoothManager
import android.content.pm.PackageManager
import org.dx340.remote.ble.CentralPhase
import org.dx340.remote.protocol.PlayerDiscovery
import org.dx340.remote.protocol.PlayerLinkRecovery
import org.dx340.remote.protocol.ApprovalRetry
import org.dx340.remote.protocol.ApprovalTestProtocol
import android.bluetooth.BluetoothDevice
import android.content.Context
import android.os.Handler
import android.os.Looper
import org.dx340.remote.ble.BleCentral
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import org.dx340.remote.protocol.RequestJournal
import org.dx340.remote.protocol.MusicLyricCompression
import org.dx340.remote.protocol.RequestSequence
import org.dx340.remote.protocol.ControllerSession
import org.dx340.remote.protocol.AppAuthentication
import org.dx340.remote.protocol.InstallationRequest
import org.dx340.remote.protocol.ControlProposal
import org.dx340.remote.protocol.ReplyBudget
import org.dx340.remote.protocol.PlayerStateCheck
import org.dx340.remote.protocol.PlayerActionCheck
import org.dx340.remote.protocol.BrowseContext
import org.dx340.remote.protocol.BrowseContextTransition
import org.dx340.remote.protocol.BrowseReset
import org.dx340.remote.protocol.ConnectionSetupDeadline
import org.dx340.remote.protocol.DirectApproval
import org.dx340.remote.protocol.AssistedPageUse
import org.dx340.remote.protocol.HostReplyGate
import org.dx340.remote.protocol.HostReplyDecision

private const val DISPATCHED_STATUS = "Playback request sent."
private const val REFRESH_TIMEOUT_STATUS = "Player update timed out. Refresh again."
private const val LOST_REPLY_STATUS = "No reply. Checking the player without repeating the action…"
private const val MANGO_STOPPED_STATUS = "Mango stopped. Try Local folders or refresh Mango’s music index."

@SuppressLint("MissingPermission")
class RemoteModel(private val context: Context, private val connectionServiceActive: () -> Boolean = { false }) {
    // The retained native reference client has no interactive attestation UI.
    @Suppress("DEPRECATION")
    private val appVersion by lazy { context.packageManager.getPackageInfo(context.packageName, 0).longVersionCode }
    private val supportsDirectSetup get() = appVersion >= DirectApproval.MIN_ANDROID_VERSION
    private val supportsTest get() = appVersion >= ApprovalTestProtocol.MIN_VERSION
    private val debugLogging = context.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0
    var observer: (() -> Unit)? = null
    var mangoTimeObserver: ((Map<String, Any>) -> Unit)? = null
    private val mangoTimer = MangoTimer()
    val supportsMangoTime get() = mangoTimer.supported && authorized
    internal var connectionObserver: (() -> Unit)? = null
    private fun update() { connectionObserver?.invoke(); observer?.invoke() }
    private val artworkRead = DeferredArtwork()
    private val playbackArt = PlaybackArtwork(java.io.File(context.cacheDir, "dx340"))
    private val snapshotFile = java.io.File(context.cacheDir, "dx340-metadata.json")
    var status = "Enable Bluetooth, then find your player."; private set
    var mangoStopped = false; private set
    private val session = ControllerSession()
    private var appAuth: AppAuthentication.Controller? = null
    private val account = AccountHandshake(android.os.SystemClock::elapsedRealtime)
    private var verifyingAccount = false
    private var needsCertificate = false
    private var directStep: String? = null
    private var compareCode = false
    private val verificationConsent = PlayerVerificationConsent(android.os.SystemClock::elapsedRealtime)
    val privateSetup get() = testingApproval || connectionPhase == "approval" || connectionPhase == "certificate"
    private var supportsDirectCheck = false
    private var canConfirmOwner = false
    private var securityFeedback: String? = null
    private var generatingProof = false
    private var canTest = false
    private val securityOperations = setOf("CHECK_DIRECT_APPROVAL", "OWNER_CHALLENGE", "OWNER_CONFIRM",
        ApprovalTestProtocol.OPERATION)
    private val securityBusy get() = testingApproval || generatingProof || pending.values.any { it in securityOperations }
    private var pendingInstallationID: String? = null
    // Never overwrite the approved player just to remember an unfinished setup.
    private var certifyingPlayer: BluetoothDevice? = null
    private val journal = RequestJournal { android.os.SystemClock.elapsedRealtime() }
    private val stateCheck = PlayerStateCheck()
    private val actionCheck = PlayerActionCheck()
    private val requestSequence = RequestSequence()
    val volumeReadPending get() = actionCheck.waitingForLevel
    val stateReadPending get() = stateCheck.waiting
    private val diagnosticSessionId = UUID.randomUUID().toString()
    private val controlProposal = ControlProposal()
    val canRequestControl get() = !authorized && controlProposal.available && pending.values.none { it == "REQUEST_CONTROL" }
    val authorized get() = session.authorized && bluetoothAccess() && bluetoothOn()
    var state = JSONObject(); private set
    var stateSampleId = ""; private set
    private var stateReceivedAt: Long? = null
    val stateAgeMs get() = stateReceivedAt?.let { (android.os.SystemClock.elapsedRealtime() - it).coerceAtLeast(0) }
    var sources = JSONArray(); private set
    var library = JSONObject(); private set
    var queue = JSONArray(); private set
    var queueRevision = ""; private set
    var queuePage = JSONObject(); private set
    val queueLoading get() = activeQueueId?.let { pending.containsKey(it) } == true
    val epoch get() = session.hostEpoch
    val artworkBytes get() = playbackArt.image.takeIf { authorized }
    private val main = Handler(Looper.getMainLooper())
    private val test = ApprovalTestSession(main, ::testPlayer,
        { send(ApprovalTestProtocol.OPERATION, it) }, ::reconnectTest, ::update)
    val testingApproval get() = test.active
    private val pending get() = session.pending
    private val mutations = PlayerActionCheck.mutations
    val mutationPending get() = pending.values.any { it in mutations }
    private data class BrowseLocation(val source: String, val epoch: String, val parent: String?)
    private val browseLocations = mutableMapOf<String, BrowseLocation>()
    private var activeBrowseId: String? = null
    private data class QueueLocation(val source: String, val epoch: String, val offset: Int, val revision: String?)
    private val queueLocations = mutableMapOf<String, QueueLocation>()
    private var activeQueueId: String? = null
    private val devices = linkedMapOf<String, BluetoothDevice>()
    private val nearby = NearbyPlayers(android.os.SystemClock::elapsedRealtime)
    private var nearbyExpiry: Runnable? = null
    private val connectionPreferences = context.getSharedPreferences("approved-player", Context.MODE_PRIVATE)
    private var discoveryIssue: String? = null
    private var connectionPhase = "idle"
        set(value) { field = value; discoveryIssue = null; journal.phase(value) }
    private var discoveryGeneration = 0L
    private val approvalRetry = ApprovalRetry()
    private var approvalCheck: Runnable? = null
    private val setupDeadline = ConnectionSetupDeadline()
    private val assistedPageUse = AssistedPageUse()
    private var setupTimeout: Runnable? = null
    val found get() = devices.values.toList()
    private var automaticSearch = false
    private val ble: BleCentral = BleCentral(context, { status = it; update() }, ::discovered, { beginSetupDeadline(); send("HELLO", bootstrap = true) }, ::receive,
        phase = ::centralPhaseChanged, interruptedSetup = { ConnectionSetupDeadline.interrupted(connectionPhase) },
        serviceOwnsPlayer = { device ->
            connectionServiceActive() && resumeOnOpen && bluetoothReady && savedId == device.address
        }) {
        verifyingAccount = false
        if (appAuth != null) {
            account.cancel()
            verificationConsent.cancel()
        }
        compareCode = false
        appAuth = null
        canTest = false
        test.lost()
        needsCertificate = false
        directStep = null
        supportsDirectCheck = false
        canConfirmOwner = false
        securityFeedback = null
        generatingProof = false
        pendingInstallationID = null
        certifyingPlayer = null
        endNearby()
        cancelSetupDeadline(); cancelApprovalCheck(); stateCheck.clear(); actionCheck.clear()
        requestSequence.clear(); stateSampleId = ""; mangoTimer.reset()
        if (library.optBoolean("loading")) library = JSONObject()
        // BleCentral publishes the replacement phase synchronously after invalidation.
        // Never expose a "connected" snapshot with an already-cleared authorization.
        mangoStopped = false
        cancelLyrics()
        artworkRead.clear()
        playbackArt.select(null)
        abandonAssistedPage(); journal.abandon(); session.lost(); controlProposal.clear(); browseLocations.clear(); queueLocations.clear(); activeBrowseId = null; activeQueueId = null; status = "Disconnected. Cached lists may be stale; reconnect to control."
    }
    init {
        journal.phase("idle")
        runCatching {
            if (snapshotFile.length() in 1..262144) {
                val cached = JSONObject(snapshotFile.readText())
                state = cached.optJSONObject("state") ?: JSONObject(); library = cached.optJSONObject("library") ?: JSONObject(); sources = cached.optJSONArray("sources") ?: JSONArray()
                if (library.optBoolean("loading")) library = JSONObject()
                if (library.optBoolean("uiAssisted")) library.put("invalidated", true)
                status = "Cached metadata is stale. Connect to your player before controlling playback."
            }
        }
    }
    private fun bluetoothAccess() = listOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT).all { context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
    private fun bluetoothOn() = bluetoothAccess() && runCatching { context.getSystemService(BluetoothManager::class.java).adapter?.isEnabled == true }.getOrDefault(false)
    val bluetoothReady get() = bluetoothOn()
    private val supportsBle = context.packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE)
    /** Live link, active setup, or a saved player pending with Android. */
    internal val needsConnectionService get() = bluetoothReady && (authorized ||
        connectionPhase in setOf("searching", "connecting", "retrying", "waiting", "approval", "busy", "switching"))
    // Local cache partition only. Never include this identifier in BLE requests or reports.
    private val coverScope: String? get() = if (!authorized) null else ble.connectedDevice?.address?.let(RecentPlayers::scope)
    private val savedId get() = connectionPreferences.getString("id", null)
    private val waitTicket: String? get() = ble.waitTicket?.takeIf {
        connectionPhase == "waiting" && !authorized && !canRequestControl && resumeOnOpen &&
            bluetoothReady && ble.connectedDevice?.address == savedId && savedId != null
    }
    // UI/reconnect preference only. Companion independently verifies every request.
    private val needsAppSetup get() = savedId != null &&
        connectionPreferences.getString("appAuth", null) != InstallationRequest.VERSION
    private val recent get() = connectionPreferences.getString("recentPlayers", null)
    // Local phone labels only. Never use a label or its key for authorization.
    fun knownNameScope(device: BluetoothDevice): String? {
        val id = device.address
        val scope = RecentPlayers.scope(id)
        return scope.takeIf { id == savedId || it in recent.orEmpty().take(8 * 33).split(',') }
    }
    val connectionSetup: JSONObject get() = JSONObject()
        .put("installationID", pendingInstallationID?.takeIf { connectionPhase == "certificate" && !authorized && bluetoothReady })
        .put("directStep", directStep?.takeIf { !authorized && bluetoothReady })
        .put("compareCode", true.takeIf { compareCode && connectionPhase == "approval" && !authorized && bluetoothReady })
        .put("canConfirmOwner", canConfirmOwner && authorized)
        .put("canCheckDirect", supportsDirectCheck && authorized)
        .put("canTestApproval", canTest && authorized)
        .put("testStep", test.step)
        .put("testCode", test.code?.takeIf { authorized && mangoTimer.visible })
        .put("testFeedback", test.feedback?.takeIf { authorized })
        .put("securityFeedback", securityFeedback?.takeIf { authorized })
        .put("securityBusy", securityBusy)
        .put("checkingAccount", true.takeIf { connectionPhase == "approval" && (account.pending || verifyingAccount) })
        .put("accountBinding", account.binding?.takeIf { connectionPhase == "approval" && !authorized && bluetoothReady })
        .put("verificationCode", if (connectionPhase == "approval" && !account.pending && !verifyingAccount && directStep == null && !needsCertificate && !authorized && bluetoothReady)
            appAuth?.verificationCode else null)
        .put("coverScope", coverScope)
        .put("savedNameScope", if (needsAppSetup) null else savedId?.let(RecentPlayers::scope))
        .put("waitTicket", waitTicket)
        .put("discoveryIssue", discoveryIssue?.takeIf { bluetoothReady && connectionPhase == "failed" })
        .put("activeSuffix", nearby.activeSuffix)
        .put("nearbyPhase", nearby.phase).put("nearbyTicket", nearby.ticket)
        .put("phase", when { !supportsBle -> "unsupported"; !bluetoothAccess() -> "permission"; !bluetoothOn() -> "bluetoothOff"; authorized -> "connected"; canRequestControl -> "busy"; else -> connectionPhase })
        .put("savedName", connectionPreferences.getString("name", "Player"))
        .put("needsAppSetup", needsAppSetup)
        .put("hasSavedPlayer", !connectionPreferences.getString("id", null).isNullOrEmpty())
        .put("resumeOnOpen", resumeOnOpen)
    private var resumeOnOpen: Boolean
        get() = !needsAppSetup && connectionPreferences.getBoolean("resume", false)
        set(value) { connectionPreferences.edit().putBoolean("resume", value).apply() }
    private fun savedDevice(): BluetoothDevice? = runCatching {
        val id = connectionPreferences.getString("id", null) ?: return null
        context.getSystemService(BluetoothManager::class.java).adapter?.getRemoteDevice(id)
            ?.takeIf { it.bondState == BluetoothDevice.BOND_BONDED }
    }.getOrNull()

    fun artworkScreen(active: Boolean) {
        ble.artworkScreen(active && canReopenAppleLibrary &&
            state.optJSONObject("capabilities")?.opt("canReadCovers") == true)
    }

    fun remoteVisibilityChanged(visible: Boolean) {
        mangoTimer.visible = visible
        ble.remoteVisibilityChanged(visible)
        // Foreground already requests GET_STATE. Stop only this reader when leaving.
        if (!visible) {
            verificationConsent.cancel()
            test.cancel()
            if (nearby.ticket != null) { endNearby(); update() }
            syncMangoTimer()
        }
    }
    private fun syncMangoTimer() {
        if (!mangoTimer.needsSync || !authorized || pending.size >= 8) return
        if (!mangoTimer.visible) send("SUBSCRIBE_STATE", JSONObject().put("mangoTime", false))
        else if (mangoTimeObserver != null && !stateCheck.waiting) send("GET_STATE")
    }

    /** Called only by a resumed activity. No permission prompt, fresh pairing or fallback device. */
    fun resumeSavedPlayer(startForeground: () -> Unit) {
        if (!resumeOnOpen || !bluetoothReady || authorized || canRequestControl) return
        val target = savedDevice() ?: return
        if (!PlayerLinkRecovery.canResume(resumeOnOpen, connectionPhase, connectionPreferences.getString("id", null), target.address)) return
        try {
            startForeground()
            open(target, resume = true)
        } catch (_: RuntimeException) {
            connectionPhase = "failed"
            status = "Couldn’t resume phone control. Tap Connect to try again."
            update()
        }
    }
    private fun centralPhaseChanged(value: CentralPhase) {
        // The returning player wins, even before the service handshake.
        if (connectionPhase == "waiting" && value != CentralPhase.WAITING) endNearby()
        connectionPhase = when (value) {
            CentralPhase.SEARCHING -> "searching"
            CentralPhase.CONNECTING, CentralPhase.CHECKING -> "connecting"
            CentralPhase.RETRYING -> "retrying"
            CentralPhase.WAITING -> "waiting"
            CentralPhase.SERVICE_UNAVAILABLE, CentralPhase.FAILED -> "failed"
            CentralPhase.IDLE -> "idle"
        }
        if (value == CentralPhase.SERVICE_UNAVAILABLE) discoveryIssue = "service"
        update()
    }
    private fun endNearby() {
        if (nearby.ticket == null) return
        nearbyExpiry?.let(main::removeCallbacks)
        nearbyExpiry = null
        nearby.clear()
        ble.stopScan()
        devices.clear()
    }
    fun cancelNearby(ticket: String) {
        if (nearby.ticket == ticket) { endNearby(); update() }
    }
    fun searchNearby(player: String?, wait: String? = null) {
        val current = if (wait != null) {
            player == null && wait == waitTicket
        } else {
            authorized && player != null && player == coverScope
        }
        check(current && mangoTimer.visible && !mutationPending && nearby.phase != "searching") {
            "Check your connection before searching again."
        }
        val active = ble.connectedDevice ?: error("Reconnect to your player first.")
        endNearby()
        devices.clear()
        val ticket = nearby.begin(active.address, wait)
        fun finish(success: Boolean) {
            if (!nearby.finish(ticket, success)) return
            if (!success) devices.clear()
            if (nearby.phase == "ready") {
                nearbyExpiry = Runnable {
                    if (nearby.expire(ticket)) {
                        nearbyExpiry = null
                        devices.clear()
                        update()
                    }
                }.also { main.postDelayed(it, NearbyPlayers.RESULT_LIFETIME_MS) }
            }
            update()
        }
        try {
            ble.scan(nearby = { device ->
                val stillCurrent = if (wait != null) wait == waitTicket else authorized
                if (stillCurrent && nearby.offer(ticket, device.address)) {
                    devices[device.address] = device
                    update()
                }
            }, completed = ::finish)
        } catch (_: RuntimeException) { finish(false) }
        update()
    }
    fun switchPlayer(ticket: String, id: String) {
        val device = devices[id]
        val wait = waitTicket
        check((authorized || wait != null) && mangoTimer.visible && !mutationPending && device != null &&
            nearby.permits(ticket, ble.connectedDevice?.address, id, wait)) {
            "Search for nearby players again before switching."
        }
        endNearby()
        open(device)
    }
    fun scan() = discoverPlayers(automatic = false)
    fun searchPlayers() { disconnect(); discoverPlayers(automatic = false) }
    fun connectPlayer(signedIn: Boolean = false, addPhone: Boolean = false) {
        check(!signedIn || !addPhone)
        if (authorized || canRequestControl || connectionPhase in setOf("searching", "connecting", "retrying", "waiting", "approval", "busy", "switching")) return
        if (!bluetoothOn()) { status = "Enable Bluetooth and allow Nearby Devices access to connect."; update(); return }
        account.cancel()
        verificationConsent.cancel()
        if (!signedIn && connectionPhase == "certificate") {
            certifyingPlayer?.let { open(it) } ?: searchPlayers()
            return
        }
        val remembered = savedDevice()
        if (remembered == null) disconnect()
        if (signedIn) account.start()
        if (addPhone && supportsDirectSetup && mangoTimer.visible) verificationConsent.begin()
        if (remembered != null) open(remembered)
        else discoverPlayers(automatic = true)
    }
    private fun discovered(device: BluetoothDevice) {
        if (devices.put(device.address, device) != null) return
        if (automaticSearch && device.address == connectionPreferences.getString("id", null)) open(device)
        else update()
    }
    private fun discoverPlayers(automatic: Boolean) {
        cancelApprovalCheck(); val generation = ++discoveryGeneration
        automaticSearch = automatic
        devices.clear()
        runCatching {
            ble.scan { success ->
                if (generation != discoveryGeneration) return@scan
                if (!success) { connectionPhase = "failed"; update(); return@scan }
                val choice = PlayerDiscovery.finish(devices.keys, connectionPreferences.getString("id", null))
                val target = choice.target
                if (automatic && target != null) open(devices.getValue(target))
                else {
                    connectionPhase = if (devices.isEmpty()) "failed" else "choosing"
                    if (devices.isEmpty()) discoveryIssue = "empty"
                    status = if (devices.isEmpty()) "No compatible player found. Start Companion on your player, keep it nearby, then try again."
                        else "Choose the player you want to control."
                    update()
                }
            }
        }.onFailure { connectionPhase = "failed"; status = it.message ?: "Bluetooth unavailable" }
        update()
    }
    fun connect(device: BluetoothDevice) {
        if (connectionPhase !in setOf("searching", "choosing") || devices[device.address] != device || !bluetoothReady) return
        open(device)
    }
    private fun open(device: BluetoothDevice, resume: Boolean = false) {
        discoveryGeneration++
        devices.clear()
        cancelApprovalCheck()
        val saved = !needsAppSetup && device.address == connectionPreferences.getString("id", null) && device == savedDevice()
        if (!saved) resumeOnOpen = false
        ble.connect(device, saved, resume)
    }
    private fun rememberApprovedPlayer() {
        val device = ble.connectedDevice ?: return
        val name = runCatching { device.name }.getOrNull()?.replace(Regex("[\\p{Cntrl}\u202A-\u202E\u2066-\u2069]"), "")?.trim()?.take(60)?.takeIf { it.isNotEmpty() } ?: "Player"
        val previous = savedId
        if (previous != device.address) {
            // The other player may use the same source, epoch or track title.
            state = JSONObject(); stateReceivedAt = null; stateSampleId = ""
            sources = JSONArray(); library = JSONObject(); retireQueue()
        }
        val approved = RecentPlayers.afterGrant(recent, previous?.let(RecentPlayers::scope), RecentPlayers.scope(device.address))
        connectionPreferences.edit().putString("id", device.address).putString("name", name)
            .putString("appAuth", InstallationRequest.VERSION)
            .putString("recentPlayers", approved.joinToString(",")).putBoolean("resume", true).apply()
    }
    private fun cancelApprovalCheck() {
        approvalCheck?.let(main::removeCallbacks); approvalCheck = null; approvalRetry.clear()
    }
    private fun awaitLocalApproval() {
        val ticket = approvalRetry.begin()
        if (approvalCheck != null) return
        fun schedule() {
            approvalCheck = Runnable {
                approvalCheck = null
                if (!approvalRetry.current(ticket)) return@Runnable
                if (approvalRetry.mayCheck(ticket, setupDeadline.active, authorized, pending.values.any { it == "AUTHORIZE" })) authorize()
                if (approvalRetry.current(ticket)) schedule()
            }.also { main.postDelayed(it, 1500) }
        }
        schedule()
    }
    fun disconnect() { resumeOnOpen = false; releaseLink() }
    private fun releaseLink() {
        verificationConsent.cancel()
        account.cancel()
        test.cancel()
        discoveryGeneration++
        devices.clear()
        // BleCentral clears the old link and invokes the same session cleanup used for a dropout.
        ble.disconnect()
    }
    internal fun leLinkReleased(device: BluetoothDevice) = ble.leLinkReleased(device)
    internal fun recheckWaitingBond() = ble.recheckWaitingBond()
    internal fun bluetoothAvailabilityChanged() {
        // Adapter shutdown need not deliver a GATT connection-loss callback.
        if (!bluetoothAccess()) disconnect()
        else if (!bluetoothReady) releaseLink()
        else update()
    }
    fun refreshOnForeground() {
        if (!bluetoothReady) { bluetoothAvailabilityChanged(); status = "Enable Bluetooth and allow access to connect."; update(); return }
        if (expireSetupIfNeeded()) return
        if (authorized) actionCheck.requireLevel()
        if (authorized && !stateCheck.waiting) send("GET_STATE") else update()
    }
    fun close() { test.cancel(); ble.stopScan(); ble.disconnect(); main.removeCallbacksAndMessages(null) }
    fun authorizeAccount(binding: String, proof: String): Boolean {
        if (!mangoTimer.visible || !bluetoothReady || authorized || connectionPhase != "approval" ||
            epoch.isBlank() || pending.isNotEmpty() || expireSetupIfNeeded() || appAuth == null ||
            !account.consume(binding, proof)) return false
        verifyingAccount = true
        controlProposal.clear()
        send("AUTHORIZE", JSONObject().put("accountProof", proof), bootstrap = true)
        return pending.containsValue("AUTHORIZE")
    }

    fun authorize() {
        if (account.pending || verifyingAccount || directStep != null || authorized || epoch.isBlank() || pending.isNotEmpty() || expireSetupIfNeeded()) return
        controlProposal.clear()
        send("AUTHORIZE", bootstrap = true)
    }

    private fun testPlayer(): String? {
        if (!canTest || !authorized || !resumeOnOpen || !mangoTimer.visible || pending.size >= 8 ||
            mutationPending || nearby.ticket != null) return null
        val saved = savedDevice() ?: return null
        return saved.address.takeIf { saved == ble.connectedDevice }
    }

    fun startApprovalTest() {
        check(!securityBusy && testPlayer() != null) { "Keep one saved player connected and try again." }
        securityFeedback = null
        test.start()
    }

    fun cancelApprovalTest() = test.cancel()

    private fun reconnectTest(address: String) {
        check(testPlayer() == address && testingApproval)
        val current = checkNotNull(ble.connectedDevice)
        // Retire this GATT subscription. Reopen the exact saved player using
        // Remote's normal identity, bond and reconnection policy.
        ble.connect(current, approvedBond = true, resume = true)
    }

    /** These operations require a deliberate user action in the foreground. */
    fun confirmOwnerSetup() {
        check(authorized && canConfirmOwner && !securityBusy && pending.size < 8)
        securityFeedback = "Checking the PIN setup request on your player…"
        send("OWNER_CHALLENGE")
        update()
    }

    fun verifyAndroidApp(checkOnly: Boolean) {
        check(!securityBusy && pending.size < 8 && bluetoothReady && !expireSetupIfNeeded())
        if (checkOnly) check(authorized && supportsDirectCheck)
        else check(!authorized && directStep == "confirm" && setupDeadline.active && pending.isEmpty())
        val auth = checkNotNull(appAuth)
        val binding = auth.directBinding(checkOnly)
        generatingProof = true
        if (checkOnly) securityFeedback = "Checking compatibility with this player…"
        else directStep = "checking"
        update()
        Thread({
            val evidence = runCatching { AndroidInstallationProof.generate(binding) }.getOrNull()
            main.post {
                if (auth !== appAuth) return@post
                generatingProof = false
                if (expireSetupIfNeeded() || !bluetoothReady || authorized != checkOnly) return@post
                if (!mangoTimer.visible && !checkOnly) {
                    directStep = "confirm"
                    status = "Return to Remote to verify this phone."
                } else if (evidence == null || pending.size >= 8) {
                    if (checkOnly) securityFeedback = errorMessage("DIRECT_UNAVAILABLE")
                    else directFailure()
                } else if (checkOnly) {
                    send("CHECK_DIRECT_APPROVAL", evidence)
                } else if (directStep == "checking" && setupDeadline.active) {
                    send("AUTHORIZE", evidence, bootstrap = true)
                }
                update()
            }
        }, "RemoteAppCheck").start()
    }

    private fun directFailure() {
        disconnect()
        connectionPhase = "failed"
        status = errorMessage("DIRECT_UNAVAILABLE")
    }
    private fun cancelSetupDeadline() {
        setupTimeout?.let(main::removeCallbacks); setupTimeout = null; setupDeadline.clear()
    }
    private fun beginSetupDeadline() {
        if (setupDeadline.active) return
        val ticket = setupDeadline.begin(android.os.SystemClock.elapsedRealtime())
        setupTimeout = Runnable { expireSetupIfNeeded(ticket) }.also { main.postDelayed(it, ConnectionSetupDeadline.TIMEOUT_MS) }
    }
    private fun expireSetupIfNeeded(ticket: Long? = null): Boolean {
        if (authorized || !setupDeadline.expired(android.os.SystemClock.elapsedRealtime(), ticket)) return false
        // Close unfinished setup without changing saved approvals or replaying a command.
        val reason = ConnectionSetupDeadline.interrupted(connectionPhase) ?: ConnectionSetupDeadline.MESSAGE
        disconnect(); connectionPhase = "failed"; status = reason; update()
        return true
    }
    fun requestControl() {
        if (!canRequestControl || pending.isNotEmpty() || expireSetupIfNeeded()) return
        val revision = controlProposal.consume() ?: return
        connectionPhase = "switching"
        status = "Requesting control on this phone…"
        send("REQUEST_CONTROL", JSONObject().put("ownershipRevision", revision), bootstrap = true)
    }
    // A one-shot method reply keeps lyric text out of model snapshots, logs,
    // notification state and disk. The shared screen drops it on dismissal.
    private data class LyricsRequest(val id: String, val key: String, val field: String, val version: String?,
                                     val reply: (JSONObject) -> Unit)
    private var lyricsRequest: LyricsRequest? = null
    fun readLyrics(key: String, musicFile: Boolean = false, version: String? = null, reply: (JSONObject) -> Unit) {
        val field = if (musicFile) "musicLyricsKey" else "lyricsKey"
        if (!authorized || state.opt(field) != key || !key.matches(Regex("[a-f0-9]{64}")))
            return reply(JSONObject().put("code", "EXPIRED_ITEM"))
        if (mutationPending || pending.values.any { it == "GET_LYRICS" || it == "BROWSE" })
            return reply(JSONObject().put("code", "UI_BUSY"))
        if (version != null && (!musicFile || !version.matches(Regex("list|[a-f0-9]{32}"))))
            return reply(JSONObject().put("code", "INVALID_ARGUMENT"))
        send("GET_LYRICS", JSONObject().put("key", key).apply {
            if (musicFile) put("musicFile", true)
            if (version != null) put("version", version)
        })
        val id = pending.entries.singleOrNull { it.value == "GET_LYRICS" }?.key
            ?: return reply(JSONObject().put("code", "SOURCE_NOT_READY"))
        lyricsRequest = LyricsRequest(id, key, field, version, reply)
    }
    fun cancelLyrics() {
        val request = lyricsRequest ?: return
        lyricsRequest = null
        request.reply(JSONObject().put("code", "EXPIRED_ITEM"))
    }
    private fun lyricsResult(id: String, type: String, data: JSONObject) {
        val request = lyricsRequest?.takeIf { it.id == id } ?: return
        lyricsRequest = null
        val valid = authorized && state.opt(request.field) == request.key
        request.reply(if (valid) lyricReply(type, data, request.key, request.field == "musicLyricsKey", request.version)
            else JSONObject().put("code", "EXPIRED_ITEM"))
    }
    private fun retireQueue() {
        queue = JSONArray(); queueRevision = ""; queuePage = JSONObject()
        activeQueueId = null; queueLocations.clear()
    }
    fun send(type: String, args: JSONObject = JSONObject(), bootstrap: Boolean = false, artworkSync: Boolean = false) {
        if (expireSetupIfNeeded()) return
        if (!bootstrap && !authorized) { status = "Reconnect and authorize before controlling playback."; update(); return }
        if (library.optBoolean("invalidated") && (type == "PLAY_ITEM" || type == "BROWSE" && !args.isNull("parent"))) {
            status = "This page expired. Browse the library again."; update(); return
        }
        if (library.has("playlistCheckRevision") && (type == "PLAY_ITEM" ||
                type == "BROWSE" && !args.isNull("parent") && (args.opt("parent") != "ui:check-playlist" ||
                    args.opt("page") != library.opt("page") || args.opt("revision") != library.opt("playlistCheckRevision")))) {
            status = "Check this playlist on the player first."; update(); return
        }
        if (type in mutations && mutationPending) { status = "Wait for the current playback action to finish."; update(); return }
        if (type == "ADJUST_VOLUME" && volumeReadPending) { status = "Checking player volume…"; update(); return }
        if (type == "GET_STATE" && stateCheck.waiting) return
        if (pending.size >= 8) { status = "Wait for pending commands."; update(); return }
        val id = requestSequence.next(bootstrap)
        val renew = type == "PLAY_ITEM" && assistedReady && library.optBoolean("uiAssisted") &&
            AssistedPageUse.tracks(state.optString("source"), args.optString("item"), true,
                args.optString("revision"), library.optString("revision"))
        val payload = when {
            renew -> JSONObject(args.toString()).put("renewPage", true)
            type == "AUTHORIZE" || type == "REQUEST_CONTROL" ->
                JSONObject(mangoTimer.arguments(type, args, mangoTimeObserver != null).toString())
                    .put(MusicLyricCompression.CAPABILITY, true)
                    .put("approvalTest", ApprovalTestProtocol.VERSION.takeIf { supportsTest })
            else -> mangoTimer.arguments(type, args, mangoTimeObserver != null)
        }
        val request = JSONObject().put("v", 1).put("id", id).put("type", type)
        val packet = try {
            if (type == "HELLO") {
                check(bootstrap && epoch.isEmpty())
                val auth = ControllerIdentity.open(checkNotNull(ble.connectedDevice).address)
                appAuth = auth
                pendingInstallationID = null
                request.put("args", JSONObject().put("appAuth", AppAuthentication.VERSION)
                    .put("appCert", InstallationRequest.VERSION)
                    .put("accountApproval", account.offer())
                    .put("directApproval", DirectApproval.VERSION.takeIf { supportsDirectSetup && !account.pending })
                    .put("appKey", auth.encodedKey)).toString().toByteArray()
            } else {
                if (needsCertificate) {
                    check(type == "AUTHORIZE" && bootstrap)
                    payload.put("certificateProof", checkNotNull(appAuth).certificateProof())
                }
                request.put("hostEpoch", epoch).put("args", payload)
                if (!bootstrap) request.put("source", state.optString("source")).put("sourceEpoch", state.optString("sourceEpoch"))
                checkNotNull(appAuth).sign(request.toString().toByteArray())
            }
        } catch (_: Exception) {
            if (type == ApprovalTestProtocol.OPERATION) { test.failed(); return }
            disconnect(); connectionPhase = "failed"
            status = "Remote couldn’t use its app key. Unlock this phone and connect again."
            update(); return
        }
        if (type == "BROWSE" || type in mutations) mangoStopped = false
        session.register(id, type)
        actionCheck.begin(id, type)
        if (type == "GET_STATE") stateCheck.begin(id)
        journal.begin(id, type, state.optString("source"))
        // Choosing an album, folder or playlist can replace the entire queue.
        // A later deliberate Queue visit reads it again, even if the reply was lost.
        if (type == "PLAY_ITEM") retireQueue()
        if (type == "PLAY_ITEM") assistedPageUse.begin(id, state.optString("source"), state.optString("sourceEpoch"),
            library.optString("revision"), AssistedPageUse.tracks(state.optString("source"), args.optString("item"),
                assistedBrowsing, args.optString("revision"), library.optString("revision")))
        if (type == "GET_QUEUE") {
            queueLocations[id] = QueueLocation(state.optString("source"), state.optString("sourceEpoch"), args.optInt("offset", 0), if (args.isNull("revision")) null else args.optString("revision"))
            activeQueueId = id
        }
        if (type == "BROWSE") {
            browseLocations[id] = BrowseLocation(state.optString("source"), state.optString("sourceEpoch"), if (args.isNull("parent")) null else args.optString("parent"))
            activeBrowseId = id; library = JSONObject().put("loading", true); status = "Loading library…"; update()
        }
        update()
        try {
            ble.send(packet, submitted = {
                journal.writeSubmitted(id)
                if (type == "GET_STATE" && pending.size == 1) {
                    ble.watchRefreshWrite {
                        pending[id] == "GET_STATE" && stateCheck.stalledWrite(
                            id, authorized && resumeOnOpen, otherPending = pending.size != 1)
                    }
                }
                if (debugLogging) android.util.Log.i("DX340RemoteClient", "WRITE_SUBMITTED:$type")
            }, acknowledged = {
                journal.writeAcknowledged(id)
                stateCheck.acknowledged(id)
                actionCheck.delivered(id)
            })
            if (debugLogging) android.util.Log.i("DX340RemoteClient", "QUEUED:$type")
        }
        catch (e: Exception) {
            actionCheck.finish(id)
            journal.finish(id, "send_failed"); pending.remove(id); stateCheck.clear(id); retireAssistedPage(id); browseLocations.remove(id); queueLocations.remove(id)
            commandFinished(type)
            if (type == ApprovalTestProtocol.OPERATION) { test.failed(); update(); return }
            if (type in securityOperations) {
                securityFeedback = "Couldn’t reach your player. Try again."
                update(); return
            }
            if (bootstrap) { ble.handshakeFailed(); return }
            if (type == "SUBSCRIBE_STATE") return
            if (id == activeBrowseId) library = JSONObject()
            status = e.message ?: "Send failed"; update(); return
        }
        val replyBudget = ReplyBudget.milliseconds(type, args.optString("item"), args.opt("appleGridReturn") == true,
            args.opt("musicFile") == true, artworkSync)
        val started = android.os.SystemClock.elapsedRealtime()
        val expire = Runnable {
            if (pending.remove(id) == null) return@Runnable
            journal.finish(id, "timeout")
            commandFinished(type)
            if (type == ApprovalTestProtocol.OPERATION) { test.failed(); update(); return@Runnable }
            if (type in securityOperations) {
                securityFeedback = "The check timed out. Check the player before trying again."
                update(); return@Runnable
            }
            if (type == "GET_ARTWORK" || type == "SUBSCRIBE_STATE") return@Runnable
            if (type == "GET_LYRICS") {
                lyricsResult(id, "ERROR", JSONObject().put("code", "SOURCE_TIMEOUT"))
                update(); return@Runnable
            }
            if (bootstrap) { ble.handshakeFailed(); return@Runnable }
            if (type == "GET_STATE") {
                when (stateCheck.expired(id, authorized && resumeOnOpen, pending.isNotEmpty())) {
                    PlayerStateCheck.Outcome.RECOVER -> { ble.stateReadFailed(); return@Runnable }
                    PlayerStateCheck.Outcome.INCONCLUSIVE -> status = REFRESH_TIMEOUT_STATUS
                    else -> Unit
                }
                update()
                return@Runnable
            }
            retireAssistedPage(id); browseLocations.remove(id); queueLocations.remove(id)
            if (id == activeBrowseId) library = JSONObject()
            when (actionCheck.expired(id, authorized && resumeOnOpen, stateCheck.waiting)) {
                PlayerActionCheck.Next.RECONNECT -> {
                    // The tail may still be queued. Retire it with this link.
                    ble.unfinishedAction()
                    return@Runnable
                }
                PlayerActionCheck.Next.READ -> {
                    status = LOST_REPLY_STATUS
                    send("GET_STATE")
                    return@Runnable
                }
                PlayerActionCheck.Next.NONE -> status = if (stateCheck.waiting) LOST_REPLY_STATUS
                    else "No reply. Check the player before trying again."
            }
            update()
        }
        fun checkTimeout() {
            if (pending[id] != type) return
            if (artworkSync && type == "BROWSE" && id == activeBrowseId && canReopenAppleLibrary &&
                state.optJSONObject("capabilities")?.opt("canReadCovers") == true &&
                browseLocations[id]?.let { it.source == state.optString("source") &&
                    it.epoch.isNotEmpty() && it.epoch == state.optString("sourceEpoch") } == true) {
                val remaining = ble.artworkPageWaitMs(id, epoch, android.os.SystemClock.elapsedRealtime() - started)
                if (remaining > 0L) {
                    main.postDelayed(::checkTimeout, remaining)
                    return
                }
            }
            val read = lyricsRequest
            if (type == "GET_LYRICS" && authorized && read?.id == id && read.field == "musicLyricsKey" &&
                read.version != "list" && state.opt(read.field) == read.key) {
                val delay = ble.musicFileWaitMs(id, epoch, read.key, android.os.SystemClock.elapsedRealtime() - started)
                if (delay > 0L) {
                    main.postDelayed(::checkTimeout, delay)
                    return
                }
            }
            expire.run()
        }
        main.postDelayed(::checkTimeout, replyBudget)
    }
    fun browse(parent: String? = null, page: Int = 0, section: String? = null, knownCovers: List<String>? = null,
               songQuery: String? = null, artworkSync: Boolean = false) {
        val args = JSONObject().put("parent", parent ?: JSONObject.NULL).put("page", page)
            .put("revision", if (parent == null) JSONObject.NULL
                else if (parent == "ui:check-playlist" && library.has("playlistCheckRevision")) library.getString("playlistCheckRevision")
                else library.optString("revision", state.optString("sourceEpoch")))
        if (section != null) args.put("section", section)
        if (songQuery != null) args.put("songQuery", songQuery)
        if (canReopenAppleLibrary && state.optJSONObject("capabilities")?.opt("appleGridReturn") == true &&
            ReplyBudget.supportsGridReturn(section, page, parent == null)) args.put("appleGridReturn", true)
        if (knownCovers != null) args.put("knownCovers", JSONArray(knownCovers.take(96)))
        val caps = state.optJSONObject("capabilities")
        if (knownCovers != null && songQuery == null && caps?.opt("canReadLibraryQueueCovers") == true &&
            caps.opt("canReadQueueCovers") == true &&
            (caps.opt("browseMode") == "ui-assisted" || parent?.startsWith("mango-ui:") == true))
            args.put("queueCovers", true)
        // Both the reply window and the connection hint stay local.
        val syncing = artworkSync && knownCovers != null &&
            canReopenAppleLibrary && caps?.opt("canReadCovers") == true
        if (syncing) ble.artworkPage()
        send("BROWSE", args, artworkSync = syncing)
    }
    private fun retireAssistedPage(id: String, renewal: JSONObject? = null) {
        if (!assistedPageUse.finish(id, state.optString("source"), state.optString("sourceEpoch"), library.optString("revision"))) return
        // Keep the rendered rows in place. Only a fresh, matching folder proof
        // can supply new controls. A missing/invalid proof disables all old IDs.
        if (!assistedReady || renewal == null ||
            !MangoPageUpdate.apply(library, renewal, state.optString("source"), state.optString("sourceEpoch"))) {
            library.put("invalidated", true)
        }
    }
    private fun abandonAssistedPage() {
        // A pending browse has no cached page to retain after its request dies.
        if (library.optBoolean("loading")) library = JSONObject()
        if (assistedPageUse.abandon(state.optString("source"), state.optString("sourceEpoch"), library.optString("revision")) || library.optBoolean("uiAssisted")) {
            library.put("invalidated", true)
        }
    }
    fun readQueue(offset: Int = 0) = send("GET_QUEUE", JSONObject().put("offset", offset)
        .put("revision", if (offset == 0) JSONObject.NULL else queueRevision))
    private fun receive(bytes: ByteArray, firstFrameAt: Long) {
        if (expireSetupIfNeeded()) return
        try {
            val reply = JSONObject(String(bytes, Charsets.UTF_8))
            if (reply.opt("type") == "MANGO_TIME") {
                val event = mangoTimer.observation(reply, state, epoch, stateSampleId, authorized,
                    android.os.SystemClock.elapsedRealtime() - firstFrameAt) ?: return
                mangoTimeObserver?.invoke(event)
                return
            }
            require(reply.getInt("v") == 1)
            val id = reply.optString("id"); val type = reply.getString("type"); val data = reply.getJSONObject("data")
            if (type == "CONTROL_CHANGED") {
                if (!HostReplyGate.currentNotice(reply.opt("id") as? String, epoch, reply.opt("hostEpoch") as? String, authorized)) return
                when (data.optString("code")) {
                    HostReplyGate.ACCESS_REVOKED -> {
                        // Keep this player's saved identity and offline library,
                        // but never suggest an ordinary reconnect after removal.
                        if (savedId == ble.connectedDevice?.address)
                            connectionPreferences.edit().remove("appAuth").putBoolean("resume", false).apply()
                        disconnect(); connectionPhase = "failed"
                        status = "The player removed Remote’s access. Open phone setup on the player to verify again."
                        update()
                    }
                    "CONTROL_MOVED" -> {
                        disconnect(); connectionPhase = "moved"
                        status = "Control moved to another device. Music stays on your player."; update()
                    }
                }
                return
            }
            val operation = pending[id]
            val route = HostReplyGate.classify(type, operation, epoch, reply.opt("hostEpoch") as? String ?: "", authorized)
            if (route == HostReplyDecision.IGNORE) return
            if (route == HostReplyDecision.RECONNECT) {
                disconnect(); connectionPhase = "failed"; status = HostReplyGate.CHANGED_MESSAGE; update(); return
            }
            if (type != "ACCEPTED") stateCheck.clear(id)
            if (type == "ACCEPTED") actionCheck.delivered(id) else actionCheck.finish(id)
            stateCheck.heardFromPlayer(type == "STATE_CHANGED" || data.optJSONObject("state") != null)
            // Observe only matched, current-host replies; no payload/identity fields enter the journal.
            journal.reply(id, type, data.optString("outcome"), data.optString("code"))
            val location = browseLocations[id]
            val queueLocation = queueLocations[id]
            if (type != "ACCEPTED") queueLocations.remove(id)
            if (type != "ACCEPTED" && id.isNotEmpty()) pending.remove(id)?.let(::commandFinished)
            if (type != "ACCEPTED" && reply.optString("hostEpoch") == epoch) {
                val renew = type == "RESULT" && operation == "PLAY_ITEM" && data.optString("outcome") == "dispatched"
                retireAssistedPage(id, if (renew) data.optJSONObject("renewal") else null)
            }
            if (operation in securityOperations) {
                if (type == "ACCEPTED") return
                journal.markTerminalApplied(id)
                if (!authorized) return
                if (operation == ApprovalTestProtocol.OPERATION) {
                    if (type == "RESULT") test.received(data) else test.failed()
                    update()
                    return
                }
                val nonce = data.optString("ownerChallenge")
                securityFeedback = when {
                    type != "RESULT" -> if (operation == "CHECK_DIRECT_APPROVAL")
                        "Couldn’t check this phone. Try again or use certificate setup."
                        else "Tap Set owner PIN on your player first. Keep only this certified phone connected."
                    operation == "OWNER_CHALLENGE" && canConfirmOwner && nonce.matches(Regex("[0-9a-f-]{36}")) -> {
                        send("OWNER_CONFIRM", JSONObject().put("ownerChallenge", nonce))
                        "Confirming the request on your player…"
                    }
                    operation == "OWNER_CONFIRM" && data.opt("confirmed") == true ->
                        "Confirmed. Finish setting your PIN on your player."
                    operation == "CHECK_DIRECT_APPROVAL" && data.opt("compatible") == true ->
                        "This player verified your Android app. Direct approval is supported. Your current approval is unchanged."
                    else -> errorMessage("DIRECT_UNAVAILABLE")
                }
                update()
                return
            }
            if (operation == "SUBSCRIBE_STATE") {
                if (type != "ACCEPTED") journal.markTerminalApplied(id)
                return
            }
            if (operation == "GET_LYRICS") {
                if (type != "ACCEPTED") {
                    journal.markTerminalApplied(id)
                    lyricsResult(id, type, data)
                    update()
                }
                return
            }
            if (route == HostReplyDecision.HELLO) {
                journal.markTerminalApplied(id)
                try {
                    require(data.opt("appCert") == InstallationRequest.VERSION)
                    needsCertificate = data.get("needsCertificate") as Boolean
                    compareCode = data.opt("compareCode") == true
                    if (compareCode) {
                        require(!needsCertificate && (data.has("directApproval") || account.pending))
                    }
                    supportsDirectCheck = data.opt("supportsDirectCheck") == true
                    if (data.has("directApproval")) {
                        require(supportsDirectSetup && !needsCertificate && data.opt("directApproval") == DirectApproval.VERSION)
                        directStep = "confirm"
                    }
                    val auth = checkNotNull(appAuth)
                    auth.begin(data.optString("appAuth"), data.optString("challenge"))
                    account.receive(data.opt("accountApproval"), needsCertificate, data.has("directApproval"),
                        data.optString("challenge"), auth.encodedKey)
                } catch (_: Exception) {
                    val error = if (account.pending) "ACCOUNT_SETUP_REQUIRED" else "APP_AUTH_REQUIRED"
                    disconnect(); connectionPhase = "failed"; status = errorMessage(error); update(); return
                }
                journal.abandon("session_reset"); controlProposal.clear(); session.hello(reply.getString("hostEpoch"))
                val verifyNow = verificationConsent.consume(compareCode, directStep == "confirm", mangoTimer.visible)
                if (account.binding != null) {
                    ble.pauseReconnection()
                    connectionPhase = "approval"
                    status = "Verifying this phone…"
                    update(); return
                }
                if (directStep != null) {
                    ble.pauseReconnection()
                    connectionPhase = "approval"
                    if (verifyNow) {
                        status = "Checking this phone…"
                        runCatching { verifyAndroidApp(checkOnly = false) }.onFailure { directFailure(); update() }
                        return
                    }
                    status = "Confirm direct setup on this phone."
                    update(); return
                }
                authorize(); return
            }
            if (type == "ERROR" && operation == "HELLO") {
                journal.markTerminalApplied(id)
                disconnect(); connectionPhase = "failed"; status = errorMessage(data.optString("code")); update(); return
            }
            if (operation == "AUTHORIZE" || operation == "REQUEST_CONTROL") {
                val code = data.optString("code")
                if (directStep != null) {
                    if (type != "ERROR" || code != "LOCAL_APPROVAL_REQUIRED" || directStep != "checking") {
                        journal.markTerminalApplied(id)
                        directFailure()
                        update(); return
                    }
                    directStep = null
                }
                if (needsCertificate || code == "CERTIFICATE_REQUIRED") {
                    journal.markTerminalApplied(id)
                    val installation = if (needsCertificate && type == "ERROR" && code == "CERTIFICATE_REQUIRED")
                        appAuth?.installationID else null
                    val player = ble.connectedDevice
                    disconnect()
                    pendingInstallationID = installation
                    certifyingPlayer = player?.takeIf { installation != null }
                    connectionPhase = if (installation == null) "failed" else "certificate"
                    status = errorMessage(if (installation != null || code in setOf("CERTIFICATE_REQUEST_BUSY",
                        "CONTROLLER_LIMIT", "APP_SETUP_REQUIRED", "APP_KEY_CHANGED", "APPROVAL_SAVE_FAILED")) code
                        else "CERTIFICATE_PROOF_INVALID")
                    update(); return
                }
                val decision = controlProposal.reply(operation, type, data.opt("authorized") == true, code,
                    reply.optString("hostEpoch"), epoch, data.opt("ownershipRevision") as? String ?: "")
                when (decision) {
                    ControlProposal.Reply.PENDING -> return
                    ControlProposal.Reply.FAILED -> {
                        journal.markTerminalApplied(id)
                        disconnect(); connectionPhase = "failed"
                        status = if (code in setOf("STALE_CONTROL", "CONTROL_REQUEST_USED", "APP_AUTH_REQUIRED", "APP_SETUP_REQUIRED", "APP_KEY_CHANGED", "ACCOUNT_SETUP_REQUIRED")) errorMessage(code)
                            else "The player couldn’t confirm control. Connect again."
                        update(); return
                    }
                    ControlProposal.Reply.OFFER, ControlProposal.Reply.APPROVAL -> {
                        resumeOnOpen = false
                        ble.pauseReconnection()
                        if (decision == ControlProposal.Reply.OFFER) {
                            cancelApprovalCheck(); connectionPhase = "busy"
                        } else {
                            verifyingAccount = false
                            connectionPhase = "approval"; awaitLocalApproval()
                        }
                        status = errorMessage(code); journal.markTerminalApplied(id); update(); return
                    }
                    ControlProposal.Reply.GRANTED -> {
                        session.approve(epoch); cancelSetupDeadline(); cancelApprovalCheck()
                        canConfirmOwner = supportsDirectCheck && AndroidInstallationProof.canConfirmOwner(data)
                        canTest = supportsTest && data.opt("approvalTest") == ApprovalTestProtocol.VERSION
                        mangoTimer.grant(data)
                        requestSequence.install(data.opt("requestSeries") as? String, data.opt("requestCursor") as? String)
                        rememberApprovedPlayer(); connectionPhase = "connected"
                        ble.resumeReconnection(); status = "Connected to player"
                        test.granted()
                    }
                }
            }
            if (type == "ERROR") {
                data.optJSONObject("state")?.takeIf { reply.optString("hostEpoch") == epoch }?.let {
                    applyState(it, firstFrameAt, false)
                    data.optJSONArray("sources")?.let { list -> sources = list }
                }
                if (operation == "GET_ARTWORK") { journal.markTerminalApplied(id); update(); return }
                browseLocations.remove(id)
                if (id == activeBrowseId) library = JSONObject()
                if (id == activeQueueId) { queue = JSONArray(); queueRevision = ""; queuePage = JSONObject() }
                val code = data.optString("code", "Unknown source error")
                if (operation == "PLAY_QUEUE_ITEM" && code in setOf("STALE_LIBRARY", "EXPIRED_ITEM")) {
                    // Do not send another selection or republish a late continuation.
                    retireQueue()
                }
                mangoStopped = code == "MANGO_PLAYBACK_STOPPED" && operation == "PLAY_ITEM" &&
                    state.optString("source") == "com.ibasso.music" && state.optInt("playbackState") in setOf(1, 7)
                status = errorMessage(code, operation)
                if (operation == "ADJUST_VOLUME" && volumeReadPending) send("GET_STATE")
                journal.markTerminalApplied(id); update(); return
            }
            if (type == "ACCEPTED") { status = "Waiting for source…"; update(); return }
            if (reply.optString("hostEpoch") != epoch) { disconnect(); return }
            data.optJSONObject("state")?.let { applyState(it, firstFrameAt, operation !in listOf("AUTHORIZE", "REQUEST_CONTROL")) }
            if (type == "STATE_CHANGED") applyState(data, firstFrameAt)
            if (type == "RESULT" && operation == "GET_STATE" && data.optJSONObject("state") != null &&
                (status == DISPATCHED_STATUS || status == REFRESH_TIMEOUT_STATUS || status == LOST_REPLY_STATUS)) {
                // This confirms a state refresh, not that the earlier command took effect.
                status = "Player state refreshed."
            }
            data.optJSONArray("sources")?.let { sources = it }
            if (operation == "BROWSE") {
                browseLocations.remove(id)
                if (id != activeBrowseId || location == null || location.source != state.optString("source") || location.epoch != state.optString("sourceEpoch")) return
                library = data.put("requestedParent", location.parent ?: JSONObject.NULL).put("scopeSource", location.source).put("scopeEpoch", location.epoch)
                retireCoveredPage()
                status = "Library loaded. Offline availability is source dependent."
            }
            if (operation == "GET_QUEUE" && id == activeQueueId && queueLocation != null && queueLocation.source == state.optString("source") && queueLocation.epoch == state.optString("sourceEpoch")) {
                val items = data.getJSONArray("items"); val revision = data.getString("revision")
                val offset = data.optInt("offset", 0); val total = data.optInt("total", items.length())
                val next = if (data.isNull("nextOffset")) null else data.getInt("nextOffset")
                require(revision.isNotEmpty() && (queueLocation.revision == null || revision == queueLocation.revision))
                require(offset == queueLocation.offset && offset in 0..10000 && items.length() <= 50 && total in (offset + items.length())..10000)
                require(if (next == null) offset + items.length() == total else items.length() > 0 && next == offset + items.length() && next < total)
                queue = items; queueRevision = revision
                queuePage = JSONObject().put("offset", offset).put("total", total).put("nextOffset", next ?: JSONObject.NULL)
                status = "Queue loaded."
            }
            if (operation == "GET_ARTWORK") {
                val key = data.opt("key") as? String
                val encoded = data.opt("base64") as? String
                if (key != null && playbackArt.needs(key) && encoded != null && encoded.length in 1..65536) {
                    runCatching { android.util.Base64.decode(encoded, android.util.Base64.NO_WRAP) }
                        .getOrNull()?.let { playbackArt.receive(key, it) }
                }
            }
            if (data.optString("outcome") == "dispatched") {
                // A pre-action refresh may still be outstanding. Always ask
                // for a post-action sample, without repeating the action.
                stateCheck.clear()
                status = DISPATCHED_STATUS
                send("GET_STATE")
            }
            if (operation == "ADJUST_VOLUME") {
                if (volumeReadPending) send("GET_STATE")
                else if (data.optString("outcome") == "observed") status = "Volume updated."
            } else if (data.optString("outcome") == "observed") status = "Playback state confirmed by source."
            val snapshot = JSONObject().put("state", state).put("sources", sources)
                .put("library", if (library.optBoolean("loading") || library.optBoolean("uiAssisted")) JSONObject() else library).toString()
            if (snapshot.toByteArray().size <= 262144) runCatching { snapshotFile.writeText(snapshot) }
            journal.markTerminalApplied(id)
            update()
            // Visibility may have changed during the grant or a pending foreground read.
            syncMangoTimer()
        } catch (_: Exception) { disconnect(); status = "Invalid host reply; reconnect."; update() }
    }
    /** Deliberate user export only; normal snapshots never contain this journal. */
    fun diagnostics(): String {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        return JournalReportJson.encode(journal)
            .put("modelInstanceId", diagnosticSessionId)
            .put("app", JSONObject().put("id", context.packageName).put("versionName", info.versionName).put("versionCode", info.longVersionCode))
            .put("os", JSONObject().put("version", android.os.Build.VERSION.RELEASE).put("api", android.os.Build.VERSION.SDK_INT).put("model", android.os.Build.MODEL))
            .put("platform", "android").put("authorized", authorized)
            .put("connectionPhase", connectionSetup.optString("phase"))
            .put("timingScope", "Native send start to first platform-accepted ATT write submission, last successful ATT request-write response callback, protocol ACCEPTED, and matched decoded reply measured separately. Includes encoding, queue and callback delay; reply also includes reassembly. No UI-tap or acoustic timing.")
            .put("privacy", "Current model instance only. No music metadata, arguments, Bluetooth identities or credentials. Process restart clears this history.")
            .toString(2)
    }
    private fun isAssistedReady(snapshot: JSONObject): Boolean {
        val caps = snapshot.optJSONObject("capabilities") ?: return false
        return caps.optBoolean(if (caps.optString("browseMode") == "ui-assisted") "canBrowse" else "canBrowseFolders")
    }
    val assistedBrowsing get() = library.optBoolean("uiAssisted") || state.optJSONObject("capabilities")?.optString("browseMode") == "ui-assisted"
    val assistedReady get() = authorized && isAssistedReady(state)
    private fun retireCoveredPage() {
        if (BrowseContextTransition.covered(state.opt("source") as? String, state.opt("sourceEpoch") as? String,
                library.opt("scopeSource") as? String, library.opt("scopeEpoch") as? String,
                (library.opt("playlistCheckRevision") ?: library.opt("revision")) as? String, state.opt("appleCoveredRevision") as? String,
                library.opt("uiAssisted") == true)) library.put("invalidated", true)
    }

    private fun commandFinished(type: String) {
        if (type == "GET_ARTWORK") artworkRead.complete()
        scheduleArtwork()
    }

    private fun scheduleArtwork() {
        val ticket = artworkRead.schedule(authorized && pending.isEmpty()) ?: return
        main.postDelayed({
            val key = artworkRead.take(ticket, authorized && pending.isEmpty()) ?: return@postDelayed
            if (playbackArt.needs(key)) send("GET_ARTWORK", JSONObject().put("key", key))
            if ("GET_ARTWORK" !in pending.values) artworkRead.complete()
        }, 300)
    }

    private fun applyState(new: JSONObject, firstFrameAt: Long, notifyLibraryChange: Boolean = true) {
        if (authorized) journal.playback(new.optString("source"), new.opt("playbackState") as? Int,
            new.optJSONObject("capabilities")?.opt("restartCurrent") == true, new.opt("outputRevision") as? String)
        lyricsRequest?.let { if (it.key != new.opt(it.field)) cancelLyrics() }
        fun context(value: JSONObject) = BrowseContext(value.optString("source"), value.optString("sourceEpoch"),
            value.optJSONObject("capabilities")?.optString("browseMode") ?: "", isAssistedReady(value))
        val transition = BrowseContextTransition.evaluate(context(state), context(new),
            library.length() > 0 || activeBrowseId != null,
            queue.length() > 0 || queuePage.length() > 0 || queueRevision.isNotEmpty() || activeQueueId != null,
            assistedBrowsing || activeBrowseId?.let { browseLocations[it]?.parent?.startsWith("mango-ui:") } == true,
            notifyLibraryChange && authorized)
        if (transition.reset == BrowseReset.ALL) {
            library = JSONObject(); activeBrowseId = null; browseLocations.clear(); retireQueue()
        } else if (transition.reset == BrowseReset.ASSISTED) {
            // Keep native pages/queues, but never republish an assisted frame across grant/sleep changes.
            library = JSONObject(); activeBrowseId = null; browseLocations.clear()
        }
        transition.message?.let { status = it }
        if (mangoStopped && (transition.reset == BrowseReset.ALL || new.optInt("playbackState") !in setOf(1, 7))) {
            mangoStopped = false
            if (status == MANGO_STOPPED_STATUS) status = "Player state refreshed."
        }
        state = new
        retireCoveredPage()
        val artKey = new.opt("artworkKey") as? String
        playbackArt.select(artKey)
        artworkRead.select(artKey?.takeIf(playbackArt::needs))
        scheduleArtwork()
        stateReceivedAt = firstFrameAt
        actionCheck.observedState()
        stateSampleId = UUID.randomUUID().toString()
    }
    private val canReopenAppleLibrary get() =
        assistedReady && state.optString("source") == "com.apple.android.music" &&
            state.optJSONObject("capabilities")?.let {
                it.optBoolean("appleSections") && it.optBoolean("canWakeForLibrary")
            } == true

    private fun errorMessage(code: String, operation: String? = null) = when (code) {
        "CONTROLLER_BUSY" -> "Another approved controller has control. Open Setup to take control on this phone."
        "REQUEST_EXPIRED", "REQUEST_ID_REUSED" -> "This action has expired. Check the player before trying again."
        "STALE_REQUEST_SERIES" -> "This connection changed. Connect again to check the current player."
        "STALE_CONTROL", "CONTROL_REQUEST_USED" -> "Control changed. Connect again to check who has control."
        "STALE_VOLUME" -> "Volume changed on the player. Check the new level before adjusting."
        "VOLUME_AT_BOUNDARY" -> "This is the edge of the locally confirmed range. Recheck volume on your player to use another range."
        "VOLUME_PROFILE_CHANGED" -> "The audio output changed. Check the new level before adjusting."
        "VOLUME_VERIFICATION_REQUIRED", "VOLUME_SOURCE_NOT_READY" -> "Check the selected output and volume limits in Companion."
        "UI_PERMISSION_REQUIRED" -> "On your player, enable the selected app’s optional browsing service in Accessibility settings."
        "UI_SCREEN_UNLOCK_REQUIRED" ->
            if (operation == "BROWSE" && canReopenAppleLibrary) "Try Library again. If it stays closed, unlock the player."
            else "Wake and unlock the player for assisted browsing."
        "APPLE_REGION_NOTICE" -> "Apple Music has a region notice. Dismiss it on the player, then reload."
        "APPLE_SESSION_STARTED" -> "Apple Music reopened. Tap Library to load your music."
        "APPLE_SELECTION_UNCONFIRMED" -> "The song may already be playing. Check Player before choosing again."
        "UI_PLAYER_COVERED" -> "Now Playing covered the list. Tap Library to reopen it and choose a song."
        "UI_UNEXPECTED_SCREEN" -> "Browse again. Check player for prompts."
        "UI_FOREGROUND_REQUIRED", "UI_SETUP_REQUIRED", "UI_STORAGE_CONTEXT_REQUIRED" ->
            if (canReopenAppleLibrary) "Tap Library to reopen Apple Music. If it still won’t open, check the player for a prompt."
            else "Open the music app’s library on the player, then refresh."
        "UI_VERSION_UNVERIFIED" -> "The selected player changed. Assisted browsing needs revalidation."
        "UI_ACTIVE_PAGE_UNVERIFIED", "UI_TREE_CHANGED", "UI_ACTION_TIMEOUT", "UI_ACTION_INTERRUPTED" -> "The player's screen changed or did not settle. Refresh the library before retrying."
        "UI_MODE_DISABLED" -> "On your player, enable the selected app’s optional browsing mode."
        "MANGO_PLAYBACK_STOPPED" -> MANGO_STOPPED_STATUS
        "MISSING_SOURCE" -> "This music app is unavailable. Check the player or choose another app."
        "SOURCE_NOT_READY" -> "Choose a song in Library to start playback on the player."
        "OUTPUT_CHANGED" -> if (operation == "ADJUST_VOLUME") "The audio output changed. Check the new level before adjusting."
            else "Audio output changed. Check the track before pressing Play."
        "STALE_SOURCE" -> "The player changed. Check the current track before trying again."
        "OTHER_SOURCE_PLAYING" -> "Pause the other music app first."
        "MANGO_PLAYBACK_UNCONFIRMED" -> "Mango didn’t confirm this track. Check what’s playing."
        "STALE_LIBRARY", "EXPIRED_ITEM" ->
            if (operation == "PLAY_QUEUE_ITEM" || operation == "GET_QUEUE") "Queue changed. Refresh queue and choose the song again."
            else if (canReopenAppleLibrary) "The list changed. Tap Library and choose the song again."
            else if (library.optBoolean("musicFolder")) "List changed. Reload the folder."
            else "The library changed. Refresh before selecting a track."
        "UI_BUSY", "SOURCE_BUSY" -> "Wait for the current action to finish."
        "LOCAL_APPROVAL_REQUIRED" -> if (compareCode)
            "Compare all 8 digits. Tap Codes match on your player only if they match."
            else "Enter the 8 digits from Remote in Companion on your player."
        "APP_AUTH_REQUIRED" -> "Update Companion and Remote together for installation certificates."
        "CERTIFICATE_REQUIRED" -> "Save the request in Companion. Read this installation ID to your trusted computer."
        "CERTIFICATE_REQUEST_BUSY" -> "Finish or discard the other certificate request in Companion first."
        "CERTIFICATE_PROOF_INVALID" -> "Installation verification failed. Reopen setup on your player and try again."
        "APPROVAL_SAVE_FAILED" -> "Companion couldn’t save the request. Check player storage."
        "CONTROLLER_LIMIT" -> "Remove an unused controller on the player first."
        "ACCOUNT_SETUP_REQUIRED" -> "In Companion, choose More options → Add a signed-in phone, then connect again."
        "APP_SETUP_REQUIRED" -> "In Companion, tap Add phone and enter your player PIN. Then connect again."
        "DIRECT_UNAVAILABLE", "DIRECT_CHECK_BUSY", "USE_CERTIFICATE_SETUP" ->
            "Direct verification is unavailable. Check both clocks or choose computer certificate setup on the player."
        "APP_KEY_CHANGED" -> "Remote’s key changed. If you reinstalled Remote, revoke its old access in Companion and set up again."
        else -> "Action failed ($code). Refresh the player to check its state."
    }
}
