package org.dx340.remote.host

import android.app.Activity
import android.app.AlertDialog
import android.os.SystemClock
import android.text.InputFilter
import android.text.InputType
import android.view.MotionEvent
import android.view.View
import android.view.WindowManager
import android.view.inputmethod.EditorInfo
import android.widget.*
import org.dx340.remote.protocol.AuthorizationSession

/** Local-only PIN entry. No saved fields, clipboard operations or Intent extras. */
internal class OwnerPanel(
    private val activity: Activity,
    private val store: ControllerApprovalStore,
    private val foreground: () -> Boolean,
    private val changed: () -> Unit
) {
    val view = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
    private val owner = OwnerSecurity.pin(activity)
    var configured = runCatching { owner.configured }.getOrDefault(true)
        private set
    private var dialog: AlertDialog? = null
    private var running = false
    private var generation = 0
    private var previous: List<Any?>? = null
    private var consent: OwnerSetupConsent.Ticket<AuthorizationSession.Lease>? = null
    private var witness: HostService? = null
    private var prompted = false
    val alternatives = LinearLayout(activity).apply { orientation = LinearLayout.VERTICAL }
    private var testTicker: TextView? = null
    private var testField: EditText? = null
    private var testSecure = false
    val busy get() = dialog != null || consent != null || running || testTicker != null
    private val tick = Runnable { if (foreground()) changed() }
    private val requiresWitness get() = store.hasAuthority || store.identities().isNotEmpty() || store.hasRequest

    private var retryUntil = 0L
    private var checkingDelay = false
    val waitingForPin get() = checkingDelay || retrySeconds > 0L
    private val retrySeconds get() = ((retryUntil - SystemClock.elapsedRealtime() + 999L) / 1000L).coerceAtLeast(0)
    private fun delayText(seconds: Long) =
        "Owner PIN paused. Try again in ${seconds / 60}:${(seconds % 60).toString().padStart(2, '0')}."

    fun resume() {
        if (!configured) return
        val current = generation
        checkingDelay = true
        OwnerSecurity.worker.execute {
            // On the same worker as verification. No guesses and no writes.
            val remaining = runCatching { owner.retryAfterMs() }.getOrNull()
            val deadline = remaining?.let { SystemClock.elapsedRealtime() + it }
            activity.runOnUiThread {
                if (!live() || current != generation) return@runOnUiThread
                checkingDelay = false
                if (deadline != null) retryUntil = deadline
                previous = null
                changed()
            }
        }
    }

    fun pause() {
        generation++
        checkingDelay = false
        HostService.instance?.approvalTests?.clear()
        previous = null
        endTestView()
        view.removeCallbacks(tick)
        dialog?.dismiss()
        clearWitness()
    }

    private fun clearWitness() {
        prompted = false
        consent?.let { witness?.cancelOwnerSetup(it) }
        consent = null
        witness = null
    }

    private fun live() = foreground() && !activity.isDestroyed && !activity.isFinishing
    private fun note(text: String) = Toast.makeText(activity, text, Toast.LENGTH_LONG).show()
    private fun label(text: String) = TextView(activity).apply {
        this.text = text
        textSize = 16f
        useCompanionPrimaryText()
    }

    private fun button(text: String, primary: Boolean = false, run: () -> Unit) = object : Button(activity) {
        override fun onFilterTouchEventForSecurity(event: MotionEvent): Boolean =
            super.onFilterTouchEventForSecurity(event) &&
                event.flags and MotionEvent.FLAG_WINDOW_IS_PARTIALLY_OBSCURED == 0
    }.apply {
        filterTouchesWhenObscured = true
        this.text = text
        useRemoteStyle(primary)
        setOnClickListener { if (live() && isShown && !running) run() }
    }

    private fun field(hint: String) = object : EditText(activity) {
        override fun onFilterTouchEventForSecurity(event: MotionEvent): Boolean =
            super.onFilterTouchEventForSecurity(event) &&
                event.flags and MotionEvent.FLAG_WINDOW_IS_PARTIALLY_OBSCURED == 0
    }.apply {
        this.hint = hint
        inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD
        importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        imeOptions = EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING or EditorInfo.IME_ACTION_DONE
        isSaveEnabled = false
        isLongClickable = false
        filterTouchesWhenObscured = true
        filters = arrayOf(InputFilter.LengthFilter(13))
    }

    private fun readAndClear(field: EditText): CharArray {
        val text = field.text
        return CharArray(text.length).also { text.getChars(0, text.length, it, 0); text.clear() }
    }

    private fun submit(task: () -> OwnerPin.Result, complete: (OwnerPin.Result) -> Unit) {
        val current = generation
        running = true
        previous = null
        changed()
        OwnerSecurity.worker.execute {
            val result = runCatching(task)
            activity.runOnUiThread {
                running = false
                configured = runCatching { owner.configured }.getOrDefault(true)
                if (!live()) return@runOnUiThread
                if (current == generation) {
                    result.onSuccess(complete).onFailure {
                        note(if (it.message == "PIN_CHANGE_EXPIRED")
                            "PIN change expired. Confirm the current PIN again."
                        else "Couldn’t use protected storage. Unlock the player and try again. Computer certificates are still available.")
                    }
                }
                previous = null
                changed()
            }
        }
    }

    private fun prompt(title: String, hint: String, create: Boolean, action: String,
                       accepted: (CharArray, CharArray) -> Unit) {
        if (!live() || running || dialog != null) return
        val first = field(if (create) "New owner PIN" else "Owner PIN")
        val repeat = field("Confirm owner PIN")
        val message = label(hint)
        val fields = LinearLayout(activity).apply {
            orientation = LinearLayout.VERTICAL
            val dp = (20 * resources.displayMetrics.density).toInt()
            setPadding(dp, dp / 2, dp, 0)
            addView(message)
            addView(first)
            if (create) addView(repeat)
        }
        val sheet = AlertDialog.Builder(activity).setTitle(title)
            .setView(ScrollView(activity).apply { addView(fields) })
            .setNegativeButton(android.R.string.cancel, null).create()
        fun finish() {
            val pin = readAndClear(first)
            val confirmation = readAndClear(repeat)
            if (!OwnerPin.valid(pin) || create && !pin.contentEquals(confirmation)) {
                pin.fill('\u0000')
                confirmation.fill('\u0000')
                message.text = if (create) "Enter the same 6–12 digits in both fields." else "Enter your 6–12 digit owner PIN."
                first.requestFocus()
                return
            }
            sheet.dismiss()
            accepted(pin, confirmation)
        }
        fields.addView(button(action, primary = true) { finish() })
        sheet.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        sheet.setOnDismissListener {
            first.text.clear()
            repeat.text.clear()
            if (dialog === sheet) dialog = null
            if (live()) changed()
        }
        dialog = sheet
        sheet.show()
    }

    private fun unlock(use: OwnerPin.Use, explanation: String, allowed: (OwnerPin.Permit) -> Unit) {
        if (waitingForPin) {
            if (!checkingDelay) note(delayText(retrySeconds))
            return
        }
        prompt("Enter owner PIN", explanation, false, "Continue") { pin, _ ->
            submit({ owner.verify(pin, use) }) { result ->
                when {
                    result.permit != null -> allowed(result.permit)
                    result.waitMs > 0 -> {
                        retryUntil = SystemClock.elapsedRealtime() + result.waitMs
                        note(delayText(retrySeconds))
                    }
                    else -> note("Owner PIN didn’t match. No access was granted.")
                }
            }
        }
    }

    fun protectAuthority(action: () -> Unit) {
        if (!configured) {
            if (live() && !running) action()
        } else unlock(OwnerPin.Use.TRUST_COMPUTER, "Confirm this change to your trusted computer.") {
            if (it.take(OwnerPin.Use.TRUST_COMPUTER)) action()
        }
    }

    private fun newPin(change: OwnerPin.Permit? = null) {
        val ticket = consent
        prompt(if (change == null) "Set owner PIN" else "Change owner PIN",
            if (change == null) "Choose 6–12 digits for adding phones. Enter this PIN only on the player."
            else "Choose 6–12 private digits and confirm within 30 seconds. Existing approvals will stay in place.",
            true, "Save owner PIN") { pin, repeat ->
            if (change == null && requiresWitness && (ticket == null ||
                    witness?.consumeOwnerSetup(ticket) != true)) {
                pin.fill('\u0000')
                repeat.fill('\u0000')
                clearWitness()
                note("Start again with one certified phone connected.")
                changed()
            } else {
                clearWitness()
                submit({
                    if (change == null) owner.create(pin, repeat) else owner.change(change, pin, repeat)
                    OwnerPin.Result()
                }) { note("Owner PIN saved on this player.") }
            }
        }
    }

    private fun begin(service: HostService?) {
        if (!requiresWitness) { newPin(); return }
        val ticket = service?.beginOwnerSetup()
        if (ticket == null) {
            note("Connect one phone approved with a computer certificate first.")
            return
        }
        witness = service
        consent = ticket
        changed()
    }

    private fun endTestView() {
        testField?.text?.clear()
        testField = null
        testTicker = null
        view.keepScreenOn = false
        if (testSecure) activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        testSecure = false
    }

    private fun countdown(test: ApprovalRehearsal) = "Test ends in ${(test.remainingMs + 999) / 1000}s"

    private fun renderTest(manager: ApprovalTestManager, test: ApprovalRehearsal) {
        val secure = WindowManager.LayoutParams.FLAG_SECURE
        testSecure = activity.window.attributes.flags and secure == 0
        if (testSecure) activity.window.addFlags(secure)
        view.keepScreenOn = true
        testTicker = label(countdown(test)).also { view.addView(it) }
        fun say(text: String) = view.addView(label(text))
        when (test.stage) {
            ApprovalRehearsal.Stage.OPEN ->
                say("On the connected phone, open Remote → Setup → Privacy and tap Test phone approval.")
            ApprovalRehearsal.Stage.CHALLENGE, ApprovalRehearsal.Stage.CHECKING ->
                say("Checking the Android app on your phone…")
            ApprovalRehearsal.Stage.CODE -> {
                say(if (test.incorrect == 0) "App verified. Enter the 8 digits shown on your phone."
                    else "That test code didn’t match. Attempts left: ${3 - test.incorrect}.")
                val input = field("8-digit test code").apply {
                    filters = arrayOf(InputFilter.LengthFilter(9))
                }
                testField = input
                view.addView(input)
                fun confirm() {
                    if (!live() || input !== testField || test !== manager.active) return
                    val digits = readAndClear(input)
                    try {
                        if (digits.size != 8 || digits.any { it !in '0'..'9' }) {
                            note("Enter all 8 digits from Remote.")
                        } else manager.approve(test, String(digits))
                    } finally { digits.fill('\u0000') }
                }
                input.setOnEditorActionListener { _, id, _ ->
                    if (id == EditorInfo.IME_ACTION_DONE) { confirm(); true } else false
                }
                view.addView(button("Approve test only") { confirm() })
            }
            else -> say("Checking the temporary approval on a new Bluetooth connection…")
        }
        view.addView(button("Cancel approval test") { manager.cancel(test) })
    }

    fun render(service: HostService?, advanced: Boolean, ready: Boolean, window: Boolean, showMethods: Boolean = false) {
        view.removeCallbacks(tick)
        val waiting = consent
        if (waiting != null) {
            if (service == null || service !== witness || !service.ownerSetupCurrent(waiting)) {
                clearWitness()
                dialog?.dismiss()
                if (live()) note("PIN setup ended. Keep one certified phone connected and try again.")
            } else {
                view.postDelayed(tick, 1000)
            }
        }
        val seconds = consent?.let { (it.deadline - SystemClock.elapsedRealtime() + 999) / 1000 }
        val connected = service?.activeControllers?.isNotEmpty() == true
        val canConfirm = !configured && service?.ownerWitness() != null
        val manager = service?.approvalTests
        val test = manager?.active
        val peer = if (configured && !window && test == null) service?.testController() else null
        if (test != null) {
            testTicker?.text = countdown(test)
            view.postDelayed(tick, 1000)
        }
        val delay = retrySeconds
        if (delay > 0L && !window) view.postDelayed(tick, 1000L)
        val state = listOf(showMethods, configured, running, advanced, ready, window, connected, canConfirm, delay, checkingDelay,
            store.ready(),
            service?.epoch, store.hasRequest, requiresWitness, seconds, consent?.confirmed,
            test, test?.stage, test?.incorrect, manager?.feedback, peer)
        if (state == previous) return
        previous = state
        endTestView()
        view.removeAllViews()
        alternatives.removeAllViews()
        fun say(text: String) = view.addView(label(text))
        fun action(text: String, primary: Boolean = false, run: () -> Unit) =
            view.addView(button(text, primary, run))
        fun option(text: String, run: () -> Unit) = alternatives.addView(button(text, run = run))
        if (test != null) {
            renderTest(manager, test)
            return
        }
        manager?.feedback?.let { say(it) }
        when {
            running || checkingDelay -> say("Checking protected storage…")
            window -> Unit
            delay > 0L -> {
                say(delayText(delay))
            }
            seconds != null && consent?.confirmed == true -> {
                say("Phone confirmed. Save your PIN within $seconds seconds.")
                action("Create owner PIN", primary = true) { newPin() }
                action("Cancel PIN setup") { clearWitness(); changed() }
                if (live() && dialog == null && !prompted) { prompted = true; newPin() }
            }
            seconds != null -> {
                say("On your certified Android phone, open Setup → Privacy → Allow PIN setup. Confirm within $seconds seconds.")
                action("Cancel PIN setup") { clearWitness(); changed() }
            }
            !configured -> {
                if (!requiresWitness || canConfirm) {
                    action("Set owner PIN", primary = true) { begin(service) }
                    say(if (canConfirm) "Your certified phone confirms this first setup. Choose your PIN only on this player."
                        else "Use this PIN on the player to approve an iPhone or Android phone.")
                } else say("To set an owner PIN, connect one Android phone approved with a computer certificate.")
            }
            peer != null && manager != null && showMethods -> {
                option("Test phone approval") {
                    unlock(OwnerPin.Use.APPROVAL_TEST,
                        "Test a temporary phone identity for 60 seconds. Your phone will briefly reconnect. Its saved approval stays in place.") {
                        if (!manager.start(peer, it)) note("Keep one approved phone connected and try again.")
                    }
                }
                alternatives.addView(label("Practise approving this phone without adding or replacing any device."))
            }
            ready && !store.hasRequest -> {
                action("Add phone", primary = true) {
                    unlock(OwnerPin.Use.PLAYER, "Enter your player PIN, then tap Connect on the new phone or Watch.") {
                        if (service == null || !service.openDirect(it, player = true))
                            note("Wait for Bluetooth to finish connecting, then try Add phone again.")
                    }
                }
            }
        }
        if (!connected && !window && !running && !checkingDelay && !store.hasRequest && seconds == null) {
            if (showMethods && ready && configured) {
                if (AccountAuthority.configured != null && delay == 0L) option("Add a signed-in phone") {
                    unlock(OwnerPin.Use.ACCOUNT, "Enter your player PIN, then compare the codes on both devices.") {
                        if (service == null || !service.openDirect(it, account = true))
                            note("Wait for Bluetooth and disconnect active remotes first.")
                    }
                }
                if (store.ready()) option("Use a computer certificate") { service?.openPairing() }
            }
        }
        if (configured && showMethods && advanced && !window && !running && !checkingDelay && delay == 0L) option("Change owner PIN") {
            unlock(OwnerPin.Use.CHANGE, "Enter your current PIN to choose a new one.") { newPin(it) }
        }
    }
}
