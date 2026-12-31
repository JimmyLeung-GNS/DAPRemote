package org.dx340.remote.host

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

    fun openDirect(permit: OwnerPin.Permit) {
        check(permit.take(OwnerPin.Use.DIRECT))
        open()
        directTicket = Any()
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

    fun disconnected(device: T) {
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
