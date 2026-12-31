package org.dx340.remote.host

/** Explicit owner authorization for an installation on this one connection.
 * No app can request this ticket over Bluetooth. The player checks the PIN
 * before issuing it and still requires a signed challenge and a local code. */
internal class PlayerWindow(permit: OwnerPin.Permit) {
    init { check(permit.take(OwnerPin.Use.PLAYER)) }
    private var claimed = false
    var hardware = false
        private set
    fun claim(androidProof: Boolean): Boolean {
        if (claimed) return false
        claimed = true
        hardware = androidProof
        return true
    }
    companion object {
        const val VERSION = "DPL1"
        // Remote 42 includes display preferences with every signed AUTHORIZE.
        // No attestation, account token or certificate request belongs here.
        private val flags = setOf("musicLyricsZlib", "mangoTime", "watchUpdates", "watchLyrics", "watchArtwork")
        fun accepts(args: org.json.JSONObject) = args.keys().asSequence().all {
            it in flags && args.opt(it) is Boolean
        }
    }
}

/** Only the player opens this window. A request is specific to one live BLE subscription.
 * The clock is checked at use time too, since a sleeping player may delay the UI timer. */
internal class PairingWindow<T : Any>(private val now: () -> Long) {
    class Request<T : Any>(val device: T, val link: Any)
    enum class Result { APPROVED, DENIED, WRONG_CODE, CLOSED }

    private var mistakes = 0
    var directTicket: Any? = null
        private set
    private var deadline = 0L
    val remainingMs get() = (deadline - now()).coerceAtLeast(0)
    val expired get() = deadline != 0L && remainingMs == 0L
    var pending: Request<T>? = null
        private set

    fun open() {
        directTicket = null
        pending = null
        mistakes = 0
        deadline = now() + 60_000
    }

    fun openPlayer(permit: OwnerPin.Permit) {
        val ticket = PlayerWindow(permit)
        open()
        directTicket = ticket
    }

    fun openDirect(permit: OwnerPin.Permit) {
        check(permit.take(OwnerPin.Use.DIRECT))
        open()
        directTicket = Any()
    }

    fun openAccount(permit: OwnerPin.Permit, authority: AccountAuthority) {
        check(permit.take(OwnerPin.Use.ACCOUNT))
        open()
        directTicket = AccountWindow(authority)
    }

    fun openTest(permit: OwnerPin.Permit) {
        check(permit.take(OwnerPin.Use.APPROVAL_TEST))
        open()
        directTicket = Any()
    }

    fun close() {
        directTicket = null
        deadline = 0
        pending = null
    }

    // Only the PIN and comparison flow can admit a new controller alongside
    // existing ones. Computer import, proof tests and account setup stay exclusive.
    fun allowsSetup(connected: Boolean) =
        remainingMs > 0L && (!connected || directTicket is PlayerWindow)

    fun keepOnJoin(device: T) =
        directTicket is PlayerWindow && remainingMs > 0L && pending?.device != device

    fun disconnected(device: T, approvedPeer: Boolean = false) {
        // An already approved remote can sleep or reconnect without consuming
        // the new device’s one-use window. Never retain a lost candidate.
        if (approvedPeer && keepOnJoin(device)) return
        if (directTicket != null) close()
        else if (pending?.device == device) pending = null
    }

    fun request(device: T, link: Any?): Boolean {
        if (link == null || remainingMs == 0L || pending != null) return false
        pending = Request(device, link)
        return true
    }

    fun approve(request: Request<T>, liveLink: Any?, bonded: Boolean, idle: Boolean, codeMatches: Boolean,
                save: (T) -> Unit): Result {
        if (pending !== request || liveLink !== request.link || !bonded || !idle || remainingMs == 0L) return Result.DENIED
        if (!codeMatches) {
            if (++mistakes < 3) return Result.WRONG_CODE
            close()
            return Result.CLOSED
        }
        save(request.device)
        close()
        return Result.APPROVED
    }
}
