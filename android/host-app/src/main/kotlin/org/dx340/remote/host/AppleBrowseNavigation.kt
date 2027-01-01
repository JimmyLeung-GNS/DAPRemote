package org.dx340.remote.host

import org.dx340.remote.protocol.ReplyBudget
import org.dx340.remote.sources.ApplePlayerPanel
import org.dx340.remote.sources.ParsedAppleUi

/** One browse, including any panel dismissal, grid return and list settling.
 * All limits are offsets from the same start, never a fresh timer per action. */
internal class AppleBrowseNavigation(
    private val openedAt: Long,
    private val section: String?,
    cold: Boolean,
    gridReturn: Boolean,
    page: Int,
    freshRoot: Boolean
) {
    private val initialMs = when {
        section == null -> 6000L
        cold -> 9000L
        else -> 7900L
    }
    val negotiated = gridReturn && ReplyBudget.supportsGridReturn(section, page, freshRoot)
    val panels = ApplePlayerPanel.Navigation()
    val top = AppleLibraryTop()

    // A single Back proves dispatch only. The next one requires a different,
    // ordered page under the same panel, track and window, sampled twice.
    private val panelProgress get() = negotiated && panels.steps >= 2
    val limitMs: Long get() = when {
        panelProgress -> AppleLibraryTop.MAX_SECTION_MS
        section != null && top.started -> top.sectionLimitMs(negotiated)
        else -> initialMs
    }
    fun expired(now: Long) = now - openedAt >= limitMs

    fun checkPanelReturn(window: Int, focused: (Int) -> Boolean, currentTrack: () -> String?) {
        if (!panels.started) return
        require(panels.sameWindow(window) && panels.sameTrack(currentTrack()) && focused(window)) {
            "UI_ACTION_INTERRUPTED"
        }
    }

    // Live window resolution is a blocking Android call. Global Back targets
    // the focused app, so the earlier two samples cannot stand in for these
    // final checks. A failed check must never count as a successful step.
    companion object {
        fun checkBack(expected: ApplePlayerPanel.View, checkRequest: () -> Unit,
                      liveWindow: () -> Int?, currentTrack: () -> String?, focused: (Int) -> Boolean) {
            checkRequest()
            require(liveWindow() == expected.window && currentTrack() == expected.track &&
                focused(expected.window)) { "UI_ACTION_INTERRUPTED" }
            checkRequest()
        }
    }

    // Preserve the original 21 reads plus one per distinct grid scroll.
    // After confirmed progress, allow two samples per panel and four reads
    // for the Downloaded shortcut and the settled root. Never reset on redraw.
    val readLimit get() = 21 + top.steps + if (panelProgress) 2 * panels.steps + 4 else 0
    var reads = 0
        private set
    var stopReason: String? = null
        private set
    fun beginRootRead(now: Long): Boolean {
        if (stopReason != null) return false
        stopReason = when {
            expired(now) -> "deadline"
            reads >= readLimit -> "reads"
            else -> null
        }
        if (stopReason != null) return false
        reads++
        return true
    }

    private var fromPlaylist = false
    fun dismissPanel(view: ApplePlayerPanel.View?, now: Long, dispatch: (ApplePlayerPanel.View) -> Unit): Boolean {
        if (view == null || expired(now)) {
            panels.resetSample()
            return false
        }
        if (!panels.ready(view, now)) return false
        dispatch(view)
        if (view.page == ApplePlayerPanel.Page.PLAYLIST) fromPlaylist = true
        panels.sent(view)
        return true
    }

    // A title and empty list can remain visible through several redraws.
    // When backing out of a known playlist, don't turn that shell into a
    // successful empty Playlists response. Unrelated empty sections are valid.
    private var fingerprint: String? = null
    private var since = 0L
    fun resetRows() { fingerprint = null }

    fun rowsReady(before: String, page: ParsedAppleUi, first: Boolean, now: Long): Boolean {
        if ((section != null && expired(now)) || page.fingerprint == before ||
            (page.rows.isEmpty() && (page.scroll != null || page.playlist)) ||
            (fromPlaylist && section == "Playlists" &&
                (page.title != section || page.downloadedRoot || page.playlist || page.rows.isEmpty() ||
                    page.rows.any { !it.browsable || it.playable || it.title.isBlank() }))) {
            resetRows()
            return false
        }
        if (fingerprint != page.fingerprint || now < since) {
            fingerprint = page.fingerprint
            since = now
            return false
        }
        return now - since >= when {
            page.visibleAlbumFingerprint != null && first -> 1050L
            page.playlist && !page.hiddenTitle -> 720L
            else -> 450L
        }
    }
}
