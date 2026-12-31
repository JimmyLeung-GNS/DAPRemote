package org.dx340.remote.host

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.pm.PackageManager
import android.text.InputFilter
import android.text.InputType
import android.view.MotionEvent
import android.view.inputmethod.EditorInfo
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import org.dx340.remote.protocol.PeerAdmission

internal data class ApprovedControllerState(val address: String, val label: String, val connection: String,
    val verified: Boolean = true, val expiry: String? = null, val direct: Boolean = false, val onPlayer: Boolean = false, val account: Boolean = false)
internal data class PendingControllerState(val address: String, val label: String, val bonded: Boolean,
    val request: PairingWindow.Request<BluetoothDevice>? = null)
internal data class ControllerAccessState(val approved: List<ApprovedControllerState>, val pending: PendingControllerState?, val windowOpen: Boolean, val hostEpoch: String?)

/** Local owner controls only; never exposed as a command on the BLE protocol. */
@SuppressLint("MissingPermission")
class ControllerManagementPanel(context: Context, private val changed: () -> Unit,
    private val store: ControllerApprovalStore = ControllerApprovalStore(context),
    private val runningService: () -> HostService? = { HostService.instance }) : LinearLayout(context) {
    private var rendered = ""
    private var showApproved = false
    internal val reviewingAccess get() = showApproved || previous?.pending != null
    private var previous: ControllerAccessState? = null
    private var requestNotice: String? = null
    init { orientation = VERTICAL }
    private fun caption(text: String, heading: Boolean = false) {
        addView(TextView(context).apply { this.text = text; textSize = if (heading) 22f else 16f; useCompanionPrimaryText(); if (heading) setAccessibilityHeading(true) })
    }
    private fun action(text: String, enabled: Boolean = true, run: () -> Unit) {
        addView(object : Button(context) {
            override fun onFilterTouchEventForSecurity(event: MotionEvent): Boolean =
                super.onFilterTouchEventForSecurity(event) &&
                    event.flags and MotionEvent.FLAG_WINDOW_IS_PARTIALLY_OBSCURED == 0
        }.apply {
            filterTouchesWhenObscured = true
            this.text = text; isEnabled = enabled
            useRemoteStyle()
            setOnClickListener { run(); changed() }
        })
    }
    private fun label(address: String, device: BluetoothDevice?): String {
        val name = runCatching { device?.name }.getOrNull()?.replace(Regex("[\\p{Cntrl}\u202A-\u202E\u2066-\u2069]"), "")?.trim()?.take(60)?.takeIf { it.isNotEmpty() } ?: "Controller"
        return "$name · ${address.takeLast(8)}"
    }
    fun render(service: HostService?) {
        val ids = store.identities().sorted()
        val canReadBluetooth = context.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
        val bonded = if (canReadBluetooth) runCatching {
            context.getSystemService(BluetoothManager::class.java).adapter?.takeIf { it.isEnabled }?.bondedDevices?.associateBy { it.address }
        }.getOrNull() else null
        val request = service?.pending?.takeIf { canReadBluetooth }
        val pending = request?.device
        val pendingBonded = canReadBluetooth && runCatching { pending?.bondState == BluetoothDevice.BOND_BONDED }.getOrDefault(false)
        val labels = ids.associateWith { label(it, bonded?.get(it)) }
        val current = service?.activeControllers.orEmpty().map { it.controller }.toSet()
        val approved = ids.map { address ->
            val display = labels.getValue(address).let { if (labels.values.count { value -> value == it } > 1) "$it · $address" else it }
            val trust = store.trust(address)
            val verified = trust.pin != null
            val connection = when {
                trust.direct && !verified -> "Direct approval unavailable or expired. Check the clock, revoke this entry and set up again."
                trust.certificate == null -> "Certificate missing or expired. Check the date and run setup again."
                !verified -> "Certified. Reopen phone setup for the 8-digit approval."
                address in current -> "Connected"
                bonded == null -> "Bluetooth status unavailable"
                address in bonded -> "Paired"
                else -> "Pair again to reconnect"
            }
            val expiry = trust.expiresAt?.let { java.text.DateFormat.getDateInstance().format(java.util.Date(it)) }
            ApprovedControllerState(address, display, connection, verified, expiry, trust.direct, trust.onPlayer, trust.accountOwner != null)
        }
        renderSnapshot(ControllerAccessState(approved,
            pending?.let { PendingControllerState(it.address, label(it.address, it), pendingBonded, request) },
            service != null && service.pairingRemainingMs > 0, service?.epoch))
    }
    /** Also used by the isolated debug fixture, whose service provider cannot approve live devices. */
    internal fun renderSnapshot(state: ControllerAccessState) {
        val oldPending = previous?.pending
        if (oldPending != null && state.pending == null) requestNotice =
            if (state.approved.any { it.verified && it.address == oldPending.address }) "Approved. Waiting for the phone to finish connecting."
            else if (!state.windowOpen) "Request ended. Open setup again to add a phone."
            else "Request ended. Tap Connect again on the phone."
        if (state.pending != null || state.approved.any { it.connection == "Connected" } ||
            (state.windowOpen && previous?.windowOpen != true)) requestNotice = null
        if (state.approved.isEmpty()) showApproved = false
        previous = state
        val key = "$state:$showApproved:$requestNotice"
        if (key == rendered) return
        rendered = key; removeAllViews()
        caption(if (state.pending != null) "Phone request" else "Controller access", true)
        val pending = state.pending
        if (pending == null) {
            requestNotice?.let { caption(it) }
            if (state.approved.any { it.connection == "Connected" }) {
                caption("Approved phones and watches can control together. To pair a new remote, disconnect all active remotes first.")
            }
        }
        else {
            caption("Requesting access: ${pending.label}")
            if (!pending.bonded) caption("Complete Bluetooth pairing on both devices first.")
            else if (!state.windowOpen) caption("This request expired. Start setup again for a new request.")
            else if (state.approved.size >= PeerAdmission.MAX_CONTROLLERS && state.approved.none { it.address == pending.address }) caption("Revoke an unused controller before adding another.")
            else {
                caption("Enter the 8 digits shown in your trusted Remote app. Approval allows playback control and access to song details, library items, covers and lyrics.")
                val input = object : EditText(context) {
                    override fun onFilterTouchEventForSecurity(event: MotionEvent): Boolean =
                        super.onFilterTouchEventForSecurity(event) &&
                            event.flags and MotionEvent.FLAG_WINDOW_IS_PARTIALLY_OBSCURED == 0
                }.apply {
                    hint = "8-digit Remote code"
                    inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_VARIATION_PASSWORD
                    // Do not silently approve a longer pasted value with a matching prefix.
                    filters = arrayOf(InputFilter.LengthFilter(9))
                    isLongClickable = false
                    importantForAutofill = IMPORTANT_FOR_AUTOFILL_NO
                    imeOptions = EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING or EditorInfo.IME_ACTION_DONE
                    isSaveEnabled = false
                    filterTouchesWhenObscured = true
                }
                addView(input)
                val feedback = TextView(context).apply {
                    useCompanionPrimaryText()
                    textSize = 16f
                    accessibilityLiveRegion = ACCESSIBILITY_LIVE_REGION_POLITE
                    visibility = GONE
                }
                addView(feedback)
                fun retry(message: String) {
                    feedback.visibility = VISIBLE
                    feedback.text = message
                    input.requestFocus()
                }
                action("Approve ${pending.label}") {
                    val code = input.text.toString()
                    if (!code.matches(Regex("[0-9]{8}"))) {
                        retry("Enter all 8 digits from Remote.")
                    } else {
                        input.text.clear()
                        val result = pending.request?.let { request ->
                            runningService()?.takeIf { it.epoch == state.hostEpoch }?.approve(request, code)
                        }
                        when (result) {
                            PairingWindow.Result.APPROVED -> Unit
                            PairingWindow.Result.WRONG_CODE -> retry("Code didn’t match. Check Remote again.")
                            PairingWindow.Result.CLOSED -> Toast.makeText(context,
                                "Three codes didn’t match. Setup closed.", Toast.LENGTH_LONG).show()
                            else -> Toast.makeText(context, "Approval failed. Check pairing and restart setup.", Toast.LENGTH_LONG).show()
                        }
                    }
                }
            }
        }
        if (state.windowOpen) action(if (pending == null) "Cancel phone setup" else "Decline and close setup") {
            runningService()?.takeIf { it.epoch == state.hostEpoch }?.cancelPairing(pending?.request)
        }
        if (state.approved.any { !it.verified }) caption("Some saved controllers still need setup. Review their status below.")
        if (state.approved.isEmpty()) caption("No approved controllers yet.")
        else action("${if (showApproved) "Hide" else "Show"} saved controllers (${state.approved.size})") { showApproved = !showApproved }
        if (showApproved) {
            caption("Revoking access disconnects that controller. Music keeps playing.")
            state.approved.forEach { controller ->
                caption("${controller.label}\n${controller.connection}")
                controller.expiry?.let { caption(when {
                    controller.onPlayer -> "Verified on this player until $it"
                    controller.account -> "Account approval until $it"
                    controller.direct -> "Direct approval until $it"
                    else -> "Certificate valid until $it"
                }) }
                action("Revoke access for ${controller.label}") {
                    android.app.AlertDialog.Builder(context)
                        .setTitle("Remove this controller?")
                        .setMessage("This removes this controller’s approval and any installation certificate. To reconnect, set it up again. Music keeps playing.")
                        .setNegativeButton(android.R.string.cancel, null)
                        .setPositiveButton("Remove access") { _, _ ->
                            val running = runningService()
                            if (running != null) running.revokeController(controller.address)
                            else HostService.removalSaved(context, store.revoke(controller.address))
                            changed()
                        }.show()
                }
            }
        }
    }
}
