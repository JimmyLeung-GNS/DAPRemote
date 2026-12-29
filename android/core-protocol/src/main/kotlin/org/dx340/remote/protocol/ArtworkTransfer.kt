package org.dx340.remote.protocol

/** One foreground artwork pass on one approved link. The screen alone
 * never requests a faster connection, nor can a browse restart a pass. */
class ArtworkTransfer(private val priority: (Boolean) -> Boolean) {
    var active = false
        private set
    private var requested = false
    private var raised = false

    fun visible(value: Boolean) {
        active = value
        if (value) return
        if (raised) runCatching { priority(false) }
        raised = false
        requested = false
    }

    fun beginPage() {
        if (!active || requested) return
        requested = true
        raised = runCatching { priority(true) }.getOrDefault(false)
    }
}
