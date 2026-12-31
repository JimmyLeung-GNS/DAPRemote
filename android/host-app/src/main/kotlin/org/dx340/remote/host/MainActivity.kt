package org.dx340.remote.host

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.ActivityManager
import android.app.NotificationManager
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.os.Bundle
import android.provider.Settings
import android.view.View
import android.widget.*
import org.dx340.remote.sources.MusicFolder

class MainActivity : Activity() {
    private lateinit var content: LinearLayout
    private lateinit var title: TextView
    private lateinit var connection: TextView
    private lateinit var remoteAction: Button
    private lateinit var addPhone: Button
    private lateinit var runInBackground: Button
    private var canLeaveRunning = false
    private var unregisterBack: (() -> Unit)? = null
    private lateinit var stopControl: Button
    private var primaryRequest: String? = null
    private var visible = false
    private var starting = false
    private var startError = false
    private var enableAction: String? = null
    private val checkService = Runnable {
        starting = false
        if (visible) { attach(); refresh() }
    }
    private val radioChanges = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == BluetoothAdapter.ACTION_STATE_CHANGED && visible) syncControl()
        }
    }
    private lateinit var setupSummary: TextView
    private lateinit var setupActions: LinearLayout
    private lateinit var setupToggle: Button
    private lateinit var browsingSummary: TextView
    private lateinit var browsingActions: LinearLayout
    private lateinit var browsingToggle: Button
    private lateinit var technical: TextView
    private lateinit var musicAccess: Button
    private lateinit var wakeOption: CheckBox
    private lateinit var appleMode: Button
    private lateinit var appleCovers: CheckBox
    private lateinit var coverDetails: TextView
    private lateinit var openApple: Button
    private lateinit var testMango: Button
    private lateinit var mangoMode: Button
    private lateinit var appleDetails: TextView
    private lateinit var mangoDetails: TextView
    private lateinit var browsingHelp: TextView
    private lateinit var browsingAccess: Button
    private var appIssues = emptyMap<AssistedSource, String?>()
    private var appleImagesSupported = false
    private lateinit var testMangoHelp: TextView
    private lateinit var controllers: ControllerManagementPanel
    private val approvals by lazy { ControllerApprovalStore(this) }
    private lateinit var certificates: CertificatePanel
    private lateinit var owner: OwnerPanel
    private var showSetup = false
    private var showBrowsing = false
    private var showAdvanced = false
    private var showDiagnostics = false
    private var permissionAction: String? = null
    private val pairingExpiry = Runnable { refresh() }
    private val permissions get() = mutableListOf(Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_ADVERTISE).apply { if (android.os.Build.VERSION.SDK_INT >= 33) add(Manifest.permission.POST_NOTIFICATIONS) }.toTypedArray()
    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (!CompanionReport.removeLegacySnapshot(filesDir))
            Toast.makeText(this, "Couldn’t remove the previous private diagnostic. Reopen Companion to retry.", Toast.LENGTH_LONG).show()
        showSetup = savedInstanceState?.getBoolean("showSetup") ?: false
        showBrowsing = savedInstanceState?.getBoolean("showBrowsing") ?: false
        showAdvanced = savedInstanceState?.getBoolean("showAdvanced") ?: false
        showDiagnostics = savedInstanceState?.getBoolean("showDiagnostics") ?: false
        permissionAction = savedInstanceState?.getString("permissionAction")
        enableAction = savedInstanceState?.getString("enableAction")
        content = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(20), dp(16), dp(20), dp(24)) }
        setContentView(ScrollView(this).apply { addView(content); setOnApplyWindowInsetsListener { view, insets -> val bars = insets.getInsets(android.view.WindowInsets.Type.systemBars()); view.setPadding(bars.left, bars.top, bars.right, bars.bottom); insets } })
        label(PlayerSetup.heading(android.os.Build.MODEL), 16f)
        title = label("", 28f, true).apply {
            setPadding(0, dp(8), 0, dp(4))
            accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
        }
        connection = label("").apply { setPadding(0, 0, 0, dp(8)) }
        runInBackground = button("Keep running in background", primary = true) {
            if (canLeaveRunning) leaveRunning()
        }
        owner = OwnerPanel(this, approvals, { visible }, ::refresh)
        content.addView(owner.view, LinearLayout.LayoutParams(-1, -2))
        remoteAction = button("Enable phone control", primary = true) { primaryRequest?.let(::start) }
        addPhone = button("") {
            if (canLeaveRunning && addPhone.isShown) start("PAIR")
        }
        certificates = CertificatePanel(this, approvals, savedInstanceState, ::refresh, owner::protectAuthority)
        content.addView(certificates.view, LinearLayout.LayoutParams(-1, -2))
        button("Phone volume") { startActivity(Intent(this, VolumeCheckActivity::class.java)) }
        controllers = ControllerManagementPanel(this, ::refresh, approvals)
        content.addView(controllers, LinearLayout.LayoutParams(-1, -2).apply { topMargin = dp(16) })

        section("Access and startup")
        setupSummary = label("")
        setupToggle = button("Review permissions and access") { showSetup = !showSetup; refresh() }
        setupActions = group()
        button("Allow Bluetooth and notifications", setupActions) { requestPermissions(permissions, 340) }
        button("Open Bluetooth settings", setupActions) { startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS)) }
        button("Open playback access settings", setupActions) { startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) }
        label("Android grants playback access through Notification access. Companion uses media sessions to read and control music. It requests no notification messages. Its own notification lets you stop phone control.", parent = setupActions)
        setupActions.addView(CheckBox(this).apply {
            text = "Resume phone control after restarting the player"
            minHeight = dp(48)
            isChecked = HostControlStore(this@MainActivity).resumeAtBoot
            setOnCheckedChangeListener { _, checked -> HostControlStore(this@MainActivity).resumeAtBoot = checked }
        })

        section("Music browsing")
        browsingSummary = label("")
        browsingToggle = button("Review browsing and local checks") { showBrowsing = !showBrowsing; refresh() }
        browsingActions = group()
        musicAccess = button("Choose Music folder", browsingActions) {
            if (MusicFolder.shared(this)) {
                MusicFolder.disconnect(this)
                HostService.instance?.sources?.externalStateChanged()
                refresh()
            } else {
                try { startActivityForResult(MusicFolder.picker(), 343) }
                catch (_: android.content.ActivityNotFoundException) {
                    Toast.makeText(this, "No system folder picker on this player.", Toast.LENGTH_LONG).show()
                }
            }
        }
        label("Choose the Music folder on this player for read-only browsing with the screen off. Companion can also read a matching .lrc file here when you open Lyrics.", parent = browsingActions)
        wakeOption = CheckBox(this).apply {
            text = "Let the phone wake this player for music"
            minHeight = dp(48)
            isChecked = LibraryWake.enabled(this@MainActivity)
            setOnCheckedChangeListener { _, checked ->
                LibraryWake.set(this@MainActivity, checked)
                HostService.instance?.sources?.externalStateChanged()
                refresh()
            }
        }
        browsingActions.addView(wakeOption)
        label("Opening downloads or playing a local file can wake this player and dismiss a swipe screen. Secure locks still need you to unlock.", parent = browsingActions)
        browsingHelp = label("", parent = browsingActions)
        browsingAccess = button("Open Accessibility settings", browsingActions) { openBrowsingAccess() }
        label("Available playback controls work independently of these options.", parent = browsingActions)
        mangoMode = button("Enable optional Mango browsing", browsingActions) {
            toggleBrowsing(AssistedSource.MANGO)
        }
        mangoDetails = label("", parent = browsingActions)
        appleMode = button("Enable optional Apple Music browsing", browsingActions) {
            toggleBrowsing(AssistedSource.APPLE)
        }
        appleDetails = label("", parent = browsingActions)
        appleCovers = CheckBox(this).apply {
            text = "Show Apple Music cover previews on the phone"
            minHeight = dp(48)
            isChecked = AppleCovers.enabled(this@MainActivity)
            setOnCheckedChangeListener { _, checked ->
                AppleCovers.set(this@MainActivity, checked)
                HostService.instance?.sources?.externalStateChanged()
                refresh()
            }
        }
        browsingActions.addView(appleCovers)
        coverDetails = label("", parent = browsingActions)
        openApple = button("Open Apple Music", browsingActions) {
            packageManager.getLaunchIntentForPackage(AssistedSource.APPLE.packageId)?.let { startActivity(it) }
        }
        testMango = button("Test Mango library on this player", browsingActions) { startActivity(Intent(this, BrowseTestActivity::class.java)) }
        testMangoHelp = label("This checks browsing on this player. Test Bluetooth control separately from the phone.", parent = browsingActions)

        section("Advanced")
        lateinit var advanced: LinearLayout
        val advancedToggle = button("Show advanced controls") {
            showAdvanced = !showAdvanced
            advanced.visibility = if (showAdvanced) View.VISIBLE else View.GONE
            (it as Button).text = if (showAdvanced) "Hide advanced controls" else "Show advanced controls"
            refresh()
        }
        advanced = group()
        stopControl = button("Stop Bluetooth remote", advanced) {
            HostControlStore(this).setEnabled(false)
            stopService(Intent(this, HostService::class.java))
            stopControl.isEnabled = false
            content.postDelayed(checkService, 500)
            (content.parent as? ScrollView)?.smoothScrollTo(0, 0)
        }
        button("Probe source capabilities", advanced) { start("PROBE") }
        button("Show / hide technical diagnostics", advanced) { showDiagnostics = !showDiagnostics; refresh() }
        label("Reports include the Android API level, supported apps and controls, connected controller count and recent connection events. They leave out song details and device identifiers. Choose a local folder to keep the copy on this player.", parent = advanced)
        button("Export diagnostics", advanced) {
            startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).setType("application/json").putExtra(Intent.EXTRA_TITLE, "dx340-diagnostic.json").addCategory(Intent.CATEGORY_OPENABLE), 341)
        }
        button("Revoke all controller approvals", advanced) {
            android.app.AlertDialog.Builder(this)
                .setTitle("Remove access for every controller?")
                .setMessage("All phone approvals, requests and installation certificates will be removed. Each remote will need setup again. Music keeps playing.")
                .setNegativeButton(android.R.string.cancel, null)
                .setPositiveButton("Remove all") { _, _ ->
                    val service = HostService.instance
                    if (service != null) service.revokeAll()
                    else HostService.removalSaved(this, approvals.revokeAll())
                    refresh()
                }.show()
        }
        technical = label("", 16f, parent = advanced).apply { setTextIsSelectable(true) }
        advanced.visibility = if (showAdvanced) View.VISIBLE else View.GONE
        advancedToggle.text = if (showAdvanced) "Hide advanced controls" else "Show advanced controls"
        checkApps()
        refresh()
        if (intent.getBooleanExtra("developmentProbe", false) && applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0) start("PROBE")
    }
    private fun label(text: String, size: Float = 16f, heading: Boolean = false, parent: LinearLayout = content): TextView = TextView(this).apply {
        this.text = text; textSize = size; useCompanionPrimaryText(); if (heading) setAccessibilityHeading(true)
    }.also { parent.addView(it) }
    // Some player firmware force-stops the app on a Recents swipe. Finish
    // only this window and omit our own finished launcher task from Recents.
    // The notification and launcher icon can both open Companion again.
    private fun leaveRunning() {
        if (isTaskRoot) runCatching {
            getSystemService(ActivityManager::class.java).appTasks.firstOrNull {
                val info = it.taskInfo
                info.taskId == taskId && info.baseActivity?.packageName == packageName
            }?.setExcludeFromRecents(true)
        }
        finish()
    }

    // Home and switching to another app may leave a live task in Recents.
    // Apply the same window-only close as Back on the idle landing screen.
    // Never do this merely because the display turned off or we were paused.
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (VisibleControl.finishOnLeave(
                ready = canLeaveRunning && !isFinishing && isTaskRoot,
                reviewing = showSetup || showBrowsing || showAdvanced || controllers.reviewingAccess || owner.busy,
                awaitingResult = permissionAction != null || enableAction != null || certificates.busy,
                multiWindow = isInMultiWindowMode,
            )) leaveRunning()
    }

    private fun handleBackWhenReady(ready: Boolean) {
        canLeaveRunning = ready && visible && !isFinishing && isTaskRoot
        if (!canLeaveRunning) {
            unregisterBack?.invoke()
            unregisterBack = null
        } else if (android.os.Build.VERSION.SDK_INT >= 33 && unregisterBack == null) {
            val dispatcher = onBackInvokedDispatcher
            val callback = android.window.OnBackInvokedCallback { if (canLeaveRunning) leaveRunning() }
            dispatcher.registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, callback)
            unregisterBack = { dispatcher.unregisterOnBackInvokedCallback(callback) }
        }
    }

    // API 31–32 and player firmware that dispatches a legacy Back event.
    // Modern gestures use OnBackInvokedDispatcher above. Some Android 13
    // players only honor the opt-in on <application>, not on <activity>.
    @Deprecated("Platform fallback when the modern Back callback is not dispatched")
    @SuppressLint("GestureBackNavigation")
    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (canLeaveRunning) leaveRunning()
        else super.onBackPressed()
    }

    private fun section(text: String) = label(text, 22f, true).apply {
        layoutParams = (layoutParams as LinearLayout.LayoutParams).apply { topMargin = dp(24); bottomMargin = dp(8) }
    }
    private fun group() = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }.also { content.addView(it) }
    private fun button(label: String, parent: LinearLayout = content, primary: Boolean = false,
                       action: (View) -> Unit): Button {
        val button = if (primary) {
            Button(this, null, 0, android.R.style.Widget_Material_Button_Colored)
        } else Button(this)
        button.text = label
        button.isAllCaps = false
        button.minHeight = dp(48)
        button.setOnClickListener(action)
        parent.addView(button)
        return button
    }
    private fun checkApps() {
        appIssues = AssistedSource.entries.associateWith { it.installationIssue(this) }
        appleImagesSupported = appIssues[AssistedSource.APPLE] == null && AppleCovers.supported(this)
    }

    private fun toggleBrowsing(source: AssistedSource) {
        val prefs = getSharedPreferences(source.preferences, MODE_PRIVATE)
        val enabled = prefs.getBoolean("enabled", false)
        checkApps()
        if (!source.canToggle(enabled, appIssues[source])) { refresh(); return }
        val enable = !enabled
        prefs.edit().putBoolean("enabled", enable).apply()
        HostService.instance?.sources?.externalStateChanged(); refresh()
        if (enable && !source.hasAccess(this)) openBrowsingAccess()
    }
    private fun openBrowsingAccess() {
        try {
            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
        } catch (_: android.content.ActivityNotFoundException) {
            Toast.makeText(this, "Open Accessibility in the player’s Settings.", Toast.LENGTH_LONG).show()
        }
    }
    private fun bluetoothOn() = HostControlStore.permissionsGranted(this) && runCatching {
        getSystemService(BluetoothManager::class.java).adapter?.isEnabled == true
    }.getOrDefault(false)
    @SuppressLint("MissingPermission")
    private fun start(action: String) {
        if (!HostControlStore.permissionsGranted(this)) {
            permissionAction = action
            requestPermissions(permissions, 340)
            return
        }
        if (!bluetoothOn()) {
            enableAction = action
            try {
                startActivityForResult(Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE), 342)
            } catch (_: android.content.ActivityNotFoundException) {
                startActivity(Intent(Settings.ACTION_BLUETOOTH_SETTINGS))
            }
            return
        }
        if (action != "RADIO") launchService(action)
    }
    private fun launchService(action: String) {
        startError = false
        try {
            startForegroundService(Intent(this, HostService::class.java).setAction(action))
            starting = true
            content.removeCallbacks(checkService)
            content.postDelayed(checkService, 500)
        } catch (_: RuntimeException) {
            starting = false
            startError = true
        }
        refresh()
    }
    private fun syncControl() {
        attach()
        val on = bluetoothOn()
        val request = VisibleControl.request(HostControlStore(this).enabled, HostControlStore.permissionsGranted(this),
            on, HostService.instance != null, starting, startError, enableAction)
        if (on && !starting) enableAction = null
        if (request != null) { launchService(request); return }
        refresh()
    }
    private fun attach() { HostService.instance?.observer = { runOnUiThread { refresh() } } }
    @SuppressLint("MissingPermission")
    private fun refresh() {
        val service = HostService.instance
        val bluetoothAccess = HostControlStore.permissionsGranted(this)
        val bluetoothOn = bluetoothOn()
        val playbackAccess = getSystemService(NotificationManager::class.java).isNotificationListenerAccessGranted(ComponentName(this, SessionListener::class.java))
        val notifications = getSystemService(NotificationManager::class.java).areNotificationsEnabled()
        val remaining = service?.pairingRemainingMs ?: 0L
        val radio = PhoneControlScreen.resolve(bluetoothAccess, bluetoothOn,
            approved = approvals.hasApproved(), running = service != null,
            restoring = starting || service?.recovering == true, failed = service?.transportNeedsRestart == true,
            advertising = service?.advertising == true, connected = service?.activeControllers?.size ?: 0,
            pending = service?.pending != null, joining = service?.joining == true, seconds = (remaining + 999) / 1000,
            retrying = service?.recovering == true,
            unsupported = service?.advertisingUnsupported == true ||
                !packageManager.hasSystemFeature(PackageManager.FEATURE_BLUETOOTH_LE))
        val ready = radio.request == "PAIR" && bluetoothAccess && bluetoothOn && service?.advertising == true &&
            !service.transportNeedsRestart && service.activeControllers.isEmpty() && !service.joining && remaining == 0L
        val screen = when {
            service?.approvalTests?.active != null -> PhoneControlScreen("Phone approval test",
                "Keep both apps open. Your saved phone and music will stay in place.")
            service?.directSetup == true && service.pending == null -> radio.copy(
                title = "Direct setup · ${(remaining + 999) / 1000}s",
                hint = "Connect with Remote on Android and tap Verify this app. Check matching Bluetooth codes on both screens.")
            service?.directSetup == true -> radio.copy(title = "Android app verified",
                hint = "Enter the new phone’s 8 digits below. Setup closes in ${(remaining + 999) / 1000}s.")
            !owner.configured && !approvals.hasAuthority -> PhoneControlScreen("Choose how to add a phone",
                "Set a PIN for direct approval, or import your trusted computer’s certificate.")
            owner.configured && radio.request == "PAIR" && (!bluetoothAccess || !bluetoothOn || service == null || service.transportNeedsRestart) ->
                radio.copy(action = if (bluetoothOn && bluetoothAccess) "Enable phone control" else radio.action, request = "START")
            !owner.configured && !approvals.ready() -> PhoneControlScreen("Check certificate dates", "Check the player’s date and time. If the computer certificate has expired, replace it below.")
            radio.request == "PAIR" && bluetoothAccess && bluetoothOn && service?.transportNeedsRestart != true && approvals.hasRequest ->
                radio.copy(title = "Certify this installation", hint = "Keep the installation ID visible in Remote. If it’s gone, reconnect the same phone or watch.",
                    action = "Show installation ID again")
            radio.request == "PAIR" && bluetoothAccess && bluetoothOn && service?.transportNeedsRestart != true &&
                approvals.identities().any { approvals.trust(it).let { trust -> !trust.approved && trust.certificate != null } } ->
                radio.copy(title = "Certificate accepted", hint = "Reopen setup and connect from the certified Remote. Enter its 8 digits here to allow control.",
                    action = "Reopen phone setup")
            owner.configured && ready -> radio.copy(
                hint = if (approvals.ready()) "Use your owner PIN or a trusted computer. Both methods need the new phone’s 8 digits."
                    else "Enter the owner PIN here, then verify Remote on the new Android phone.",
                action = if (approvals.ready()) "Use computer certificate" else null,
                request = if (approvals.ready()) "PAIR" else null)
            else -> radio
        }
        // A countdown should not cause a live-region announcement every second.
        title.accessibilityLiveRegion = if (remaining > 0 && service?.pending == null) View.ACCESSIBILITY_LIVE_REGION_NONE else View.ACCESSIBILITY_LIVE_REGION_POLITE
        if (title.text != screen.title) title.text = screen.title
        connection.text = if (startError && service == null) "Android could not start phone control. Check permissions and try again." else screen.hint
        val enabled = HostControlStore(this).enabled
        handleBackWhenReady(screen.canLeaveRunning && enabled && !starting)
        val actions = screen.actions(canLeaveRunning, bluetoothOn)
        owner.render(service, showAdvanced, ready, remaining > 0L)
        primaryRequest = actions.request.takeUnless { owner.busy }
        runInBackground.visibility = if (actions.close) View.VISIBLE else View.GONE
        remoteAction.visibility = if (primaryRequest != null) View.VISIBLE else View.GONE
        remoteAction.text = screen.action
        addPhone.visibility = if (actions.addPhone && !owner.busy) View.VISIBLE else View.GONE
        addPhone.text = screen.action
        stopControl.isEnabled = enabled
        setupSummary.text = listOfNotNull(if (!bluetoothAccess) "Allow nearby devices" else null,
            if (!playbackAccess) "Allow playback access" else null,
            if (!notifications) "Notifications off" else null).joinToString(" · ").ifEmpty { "Bluetooth, playback and notifications allowed" }
        setupActions.visibility = if (showSetup) View.VISIBLE else View.GONE
        setupToggle.text = if (showSetup) "Hide options" else "Manage permissions and startup"
        renderBrowsing()
        certificates.render(showAdvanced, service != null || starting, remaining > 0L)
        certificates.view.visibility = if (owner.busy || service?.directSetup == true) View.GONE else View.VISIBLE
        controllers.visibility = if (service?.approvalTests?.active != null) View.GONE else View.VISIBLE
        controllers.render(service)
        content.removeCallbacks(pairingExpiry)
        if (remaining > 0) content.postDelayed(pairingExpiry, minOf(1000L, remaining + 25))
        technical.visibility = if (showDiagnostics) View.VISIBLE else View.GONE
        technical.text = if (showDiagnostics) service?.diagnostic() ?: "Remote stopped." else ""
    }
    private fun renderBrowsing() {
        val shared = MusicFolder.shared(this)
        musicAccess.text = if (shared) "Stop sharing the Music folder" else "Choose Music folder"
        val help = mutableListOf<String>()
        var canReviewAccess = false
        fun status(source: AssistedSource, bound: Boolean, button: Button,
                   details: TextView, name: String, hint: String): String {
            val enabled = getSharedPreferences(source.preferences, MODE_PRIVATE).getBoolean("enabled", false)
            val granted = bound || source.hasAccess(this)
            val issue = appIssues[source]
            if (granted || (enabled && issue == null)) canReviewAccess = true
            source.accessHelp(enabled, issue, granted, bound)?.let { help.add(it) }
            button.visibility = if (source.showOption(enabled, issue)) View.VISIBLE else View.GONE
            details.visibility = button.visibility
            button.isEnabled = source.canToggle(enabled, issue)
            button.text = if (enabled) "Disable optional $name browsing" else "Enable optional $name browsing"
            details.text = if (issue == null) hint else source.explanation(issue)
            return source.summary(enabled, issue, granted, bound)
        }
        val mango = status(AssistedSource.MANGO,
            MangoAccessibilityService.instance != null, mangoMode, mangoDetails, "Mango",
            "Mango needs Accessibility access to play a file or open playlists. Browsing Music and reading local lyrics can work with the screen off.")
        val apple = status(AssistedSource.APPLE,
            AppleMusicAccessibilityService.instance != null, appleMode, appleDetails, "Apple Music",
            "Apple Music manages downloads. Companion can close Now Playing or Queue to open Downloaded. Search downloads enters your text in Songs. Lyrics are read only on request.")
        val appleIssue = appIssues[AssistedSource.APPLE]
        val mangoIssue = appIssues[AssistedSource.MANGO]
        openApple.visibility = if (appleIssue == "MISSING_SOURCE") View.GONE else View.VISIBLE
        testMango.visibility = if (mangoIssue == null) View.VISIBLE else View.GONE
        testMangoHelp.visibility = testMango.visibility
        val appleEnabled = getSharedPreferences("apple-ui", MODE_PRIVATE).getBoolean("enabled", false)
        appleCovers.visibility = if (appleCovers.isChecked || appleImagesSupported)
            View.VISIBLE else View.GONE
        coverDetails.visibility = appleCovers.visibility
        appleCovers.isEnabled = appleCovers.isChecked || (appleEnabled && appleImagesSupported)
        coverDetails.text = PlayerSetup.coverHelp(appleImagesSupported, appleEnabled)
        browsingSummary.text = PlayerSetup.browsing(shared,
            mango.takeUnless { mangoIssue == "MISSING_SOURCE" },
            apple.takeUnless { appleIssue == "MISSING_SOURCE" })
        browsingHelp.visibility = if (help.isEmpty()) View.GONE else View.VISIBLE
        browsingHelp.text = help.joinToString("\n")
        browsingAccess.visibility = if (canReviewAccess) View.VISIBLE else View.GONE
        browsingActions.visibility = if (showBrowsing) View.VISIBLE else View.GONE
        browsingToggle.text = if (showBrowsing) "Hide browsing options" else "Manage browsing"
    }
    override fun onResume() {
        super.onResume()
        matchCompanionStatusBar()
        checkApps()
        visible = true
        startError = false
        val filter = IntentFilter(BluetoothAdapter.ACTION_STATE_CHANGED)
        if (android.os.Build.VERSION.SDK_INT >= 33) registerReceiver(radioChanges, filter, Context.RECEIVER_EXPORTED)
        else registerReceiver(radioChanges, filter)
        HostService.instance?.retryIfDormant()
        syncControl()
    }
    override fun onPause() {
        visible = false
        owner.pause()
        handleBackWhenReady(false)
        unregisterReceiver(radioChanges)
        HostService.instance?.observer = null
        content.removeCallbacks(pairingExpiry)
        content.removeCallbacks(checkService)
        starting = false
        super.onPause()
    }
    override fun onSaveInstanceState(outState: Bundle) {
        certificates.save(outState)
        outState.putBoolean("showSetup", showSetup); outState.putBoolean("showBrowsing", showBrowsing); outState.putBoolean("showAdvanced", showAdvanced); outState.putBoolean("showDiagnostics", showDiagnostics)
        outState.putString("permissionAction", permissionAction)
        outState.putString("enableAction", enableAction)
        super.onSaveInstanceState(outState)
    }
    @Deprecated("Activity permission result callback for the dependency-free companion")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 340) {
            val action = permissionAction; permissionAction = null
            if (action != null && this.permissions.take(2).all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }) start(action)
        }
        refresh()
    }
    @Deprecated("Activity result API for dependency-free diagnostic app")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        certificates.result(requestCode, resultCode, data)
        if (requestCode == 343 && resultCode == RESULT_OK) {
            val shared = data != null && MusicFolder.connect(this, data)
            if (!shared) Toast.makeText(this, "Choose Music in internal storage.", Toast.LENGTH_LONG).show()
            HostService.instance?.sources?.externalStateChanged()
            refresh()
        }
        if (requestCode == 342 && resultCode != RESULT_OK) enableAction = null
        if (requestCode == 341 && resultCode == RESULT_OK) {
            try {
                val uri = requireNotNull(data?.data)
                require(uri.scheme == "content")
                val report = HostService.instance?.diagnostic() ?: "{\"status\":\"stopped\"}"
                checkNotNull(contentResolver.openOutputStream(uri, "wt")).use { it.write(report.toByteArray()) }
            } catch (_: Exception) {
                Toast.makeText(this, "Couldn’t save diagnostics. Choose another location.", Toast.LENGTH_LONG).show()
            }
        }
    }
}
