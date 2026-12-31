package org.dx340.remote.host

/** A single action for the current radio, enrollment and ownership state. */
internal data class PhoneControlScreen(val title: String, val hint: String, val action: String? = null,
                                      val request: String? = null, val canLeaveRunning: Boolean = false) {
    // Closing this window never opens pairing. If the player is already
    // listening, enrolling a different phone is a separate secondary action.
    fun canOfferPin(connected: Boolean) = request == "PAIR" ||
        (connected && request == null && canLeaveRunning)

    data class Actions(val close: Boolean, val request: String?, val addPhone: Boolean)
    fun actions(canClose: Boolean, bluetoothOn: Boolean): Actions {
        val background = canLeaveRunning && canClose && bluetoothOn
        return Actions(close = background, request = request.takeUnless { background },
            addPhone = background && request == "PAIR")
    }

    companion object {
        fun resolve(permission: Boolean, bluetooth: Boolean, approved: Boolean, running: Boolean,
                    restoring: Boolean, failed: Boolean, advertising: Boolean, connected: Int,
                    pending: Boolean, joining: Boolean, seconds: Long, retrying: Boolean = false,
                    unsupported: Boolean = false): PhoneControlScreen {
            val start = if (approved) "START" else "PAIR"
            // Only finish the landing window after setup is complete. A saved
            // service can wait for the radio or a scheduled transport retry.
            val readyToLeave = approved && running && !pending && !joining && seconds == 0L
            return when {
                unsupported -> PhoneControlScreen("Phone control unavailable",
                    "This player doesn’t support Bluetooth LE advertising. Headphones can still work without it.")
                !permission -> PhoneControlScreen("Allow nearby devices", "Companion uses Bluetooth to connect to your phone.", "Allow Bluetooth", start)
                !bluetooth -> PhoneControlScreen("Bluetooth is off",
                    if (running) "Phone control will resume when Bluetooth is on." else "Use Bluetooth to control music from your phone.",
                    "Turn on Bluetooth", if (running) "RADIO" else start, canLeaveRunning = readyToLeave && !restoring)
                retrying -> PhoneControlScreen("Restoring phone control", "Keep Bluetooth on. Companion will try again automatically. You can turn off the display.", canLeaveRunning = readyToLeave)
                restoring -> PhoneControlScreen("Starting phone control…", "Keep your phone nearby.")
                !running -> PhoneControlScreen("Phone control is off", "Music plays on this player. Your phone is the remote.",
                    if (approved) "Enable phone control" else "Set up first phone", start)
                failed -> PhoneControlScreen("Bluetooth needs a restart", "Restart phone control, then reconnect from your phone.", "Restart phone control", start)
                !advertising -> PhoneControlScreen("Starting phone control…", "Waiting for Bluetooth to start.")
                connected > 0 -> PhoneControlScreen(HostNotice.connectedTitle(connected),
                    "Approved remotes can control together. Use Home or Back to leave Companion running.", canLeaveRunning = readyToLeave)
                pending && seconds > 0 -> PhoneControlScreen("Approve your phone", "Enter the code from Remote below. Setup closes in ${seconds}s.")
                pending -> PhoneControlScreen("Setup expired", "Reopen setup and tap Connect again on your phone.", "Reopen phone setup", "PAIR")
                seconds > 0 -> PhoneControlScreen("Ready to pair · ${seconds}s",
                    "Tap Connect in Remote. Swipe down for a pairing request. Confirm matching codes. Certify new installations before entering the 8 digits here.")
                joining -> PhoneControlScreen("Connecting…", if (approved) "Waiting for your phone to finish connecting."
                    else "Swipe down for the Bluetooth pairing request. Confirm only matching codes on both devices.")
                !approved -> PhoneControlScreen("Add your first phone", "Open setup here, then tap Connect in the phone app.", "Set up first phone", "PAIR")
                else -> PhoneControlScreen("Ready to connect", "Open Remote on your approved phone. Use Home or Back here. Swiping away can stop phone control.", "Set up a new phone", "PAIR", canLeaveRunning = readyToLeave)
            }
        }
    }
}

/** Decide what belongs on the landing screen without changing radio or approval state.
 * The protected code comparison is a separate view and never renders this screen. */
internal data class SetupPresentation(
    val illustration: Boolean,
    val toggle: Boolean,
    val settings: Boolean,
    val controllers: Boolean,
    val certificates: Boolean,
    val close: Boolean,
) {
    companion object {
        fun resolve(expanded: Boolean, connected: Boolean, canClose: Boolean, pairing: Boolean,
                    testing: Boolean, busy: Boolean, needsFile: Boolean, room: Boolean): SetupPresentation {
            val toggle = !pairing && !testing && !busy
            val settings = toggle && expanded
            return SetupPresentation(
                illustration = room && !pairing && !testing && !needsFile && !settings,
                toggle = toggle,
                settings = settings,
                controllers = !testing && (pairing || settings),
                certificates = !testing && (needsFile || settings),
                close = canClose && !busy && !pairing && !testing && (connected || settings),
            )
        }
    }
}

/** Keep the service listening for Bluetooth even when Companion opens with the radio off. */
internal object VisibleControl {
    fun finishOnLeave(ready: Boolean, reviewing: Boolean, awaitingResult: Boolean, multiWindow: Boolean) =
        ready && !reviewing && !awaitingResult && !multiWindow

    fun request(enabled: Boolean, permission: Boolean, bluetooth: Boolean, running: Boolean,
                starting: Boolean, failed: Boolean, pending: String?): String? {
        if (starting || !permission) return null
        if (bluetooth && pending in setOf("START", "PAIR", "PROBE")) return pending
        return if (enabled && !running && !failed) "RESUME" else null
    }
}
