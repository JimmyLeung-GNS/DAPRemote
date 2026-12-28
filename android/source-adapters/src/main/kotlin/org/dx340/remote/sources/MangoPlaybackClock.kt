package org.dx340.remote.sources

/**
 * Mango 4.1.37 can publish the next queue item with a fresh timestamp but the
 * last whole-second sample of the previous recording. Android projects that
 * position (and caps it at the new duration) on every controller read. Keep
 * the original callback to distinguish this case from a seek. Display only.
 */
internal class MangoPlaybackClock {
    data class Tick(val item: Long, val position: Long, val updatedAt: Long)
    private data class Reading(val elapsed: Long, val at: Long, val advancing: Boolean)

    private class Anchor(val song: MusicLyrics.Song, val raw: Tick, val rollover: Boolean,
                         confirmed: Boolean) {
        var confirmed = confirmed
            private set
        val key by lazy(LazyThreadSafetyMode.NONE) {
            LyricClockSample.key("com.ibasso.music", song.epoch, song.title, song.artist,
                song.album, song.duration, song.item, song.number)
        }
        var reading: Reading? = null
        // A presentation estimate for the current callback only. Unlike a
        // direct second this can survive a refresh while Mango is hidden.
        var correction: Reading? = null
        fun position(at: Long) = (if (rollover) 0L else raw.position) + (at - raw.updatedAt)

        fun observe(value: Reading) {
            reading = value
            // On late attachment we may never have seen the previous song.
            // Do not lose the proven offset to a later GET_STATE projection.
            // Preserve fractional precision unless the discrepancy is material.
            val old = correction
            val predicted = if (old == null) position(value.at) else old.elapsed + (value.at - old.at)
            if (kotlin.math.abs(minOf(song.duration, predicted) - value.elapsed) <= 1_500L) return
            // A discontinuity revokes the old evidence immediately. Never
            // fall back to a previously confirmed resume after a jump.
            confirmed = false
            correction = value.takeIf { it.advancing }
        }

        fun atBoundary(at: Long): Boolean {
            // A resume can drift, or this recording may itself have inherited
            // the prior tail. Prefer independent Mango seconds for this check
            // only, never as a new live reading or a replacement for a seek.
            val direct = reading?.takeIf { it.advancing && at - it.at in 0L..120_000L }
            val outgoing = if (direct == null) position(at) else direct.elapsed + (at - direct.at)
            return song.duration - outgoing in -2_000L..2_000L
        }
    }

    private var anchor: Anchor? = null
    private var pending: Tick? = null
    private var paused: Pair<MusicLyrics.Song, Tick>? = null

    fun clear() {
        anchor = null
        pending = null
        paused = null
    }

    // A normal resume has two independent samples for this exact recording.
    // An attachment mid-song has only one, possibly the previous song's end.
    fun pause(song: MusicLyrics.Song?, tick: Tick, now: Long) {
        clear()
        if (song == null || song.item <= 0 || song.item != tick.item || tick.updatedAt !in 1..now ||
            song.title.isBlank() || song.artist.isBlank() || song.album.isBlank() || song.epoch.isBlank() ||
            song.duration !in 1..86_400_000L || tick.position !in 0 until song.duration) return
        paused = song to tick
    }

    // Reuse the verified on-screen seconds already sent to a reader. Two
    // controllers can receive the same value. Never renew it on a duplicate.
    fun visibleTime(key: String, elapsed: Long, at: Long) {
        val a = anchor ?: return
        if (pending != null || key != a.key || at < a.raw.updatedAt ||
            elapsed !in 0..a.song.duration || elapsed % 1_000 != 0L) return
        val prior = a.reading
        if (prior != null && (at <= prior.at || elapsed == prior.elapsed)) return
        val advancing = prior != null && elapsed > prior.elapsed && at - prior.at <= 4_000L &&
            (elapsed - prior.elapsed) - (at - prior.at) in -1_200L..1_200L
        a.observe(Reading(elapsed, at, advancing))
    }

    /** Only normal 1x PLAYING samples enter this clock. A pause/stop clears it. */
    fun playback(tick: Tick?, track: MusicLyrics.Song?, now: Long) {
        if (tick == null || tick.item <= 0 || tick.position !in 0..86_400_000L ||
            tick.updatedAt !in 1..now) return clear()
        if (tick == anchor?.raw) return
        if (pending != null && pending != tick) paused = null
        pending = tick
        if (track != null) metadata(track, now)
    }

    // The queue ordinal and metadata are separate Android callbacks in either order.
    fun metadata(song: MusicLyrics.Song, now: Long) {
        val tick = pending ?: return
        if (song.item != tick.item || song.title.isBlank() || song.artist.isBlank() ||
            song.duration !in 1..86_400_000L) return
        val old = anchor
        if (old != null && old.song.epoch == song.epoch && old.song.item + 1 == tick.item &&
            old.song.title == song.title && old.song.artist == song.artist &&
            old.song.duration == song.duration && now - tick.updatedAt in 0..1_500L) {
            // Still seeing the outgoing title. Do not bind its position to the new ordinal.
            return
        }
        val boundary = old != null && old.song.epoch == song.epoch &&
            old.song.item + 1 == tick.item && old.song.title != song.title &&
            old.song.duration > 5_000L && old.song.album.isNotBlank() && song.album.isNotBlank() &&
            now - tick.updatedAt in 0..1_500L && tick.updatedAt > old.raw.updatedAt &&
            old.atBoundary(tick.updatedAt)
        // At a natural boundary Mango either carries over its final sample
        // or reports exactly zero. Only carry a trusted clock through the
        // latter case. A zero on attachment, skip or seek proves nothing.
        val rollover = boundary && old.song.duration - tick.position in 0L..1_350L
        val freshStart = boundary && tick.position == 0L &&
            (old.confirmed || old.correction != null)
        val resumed = paused?.let { (prior, last) ->
            prior == song && tick.updatedAt > last.updatedAt && now - tick.updatedAt in 0..1_500L &&
                tick.position - last.position in -1_000L..1_500L && tick.position < song.duration
        } == true
        paused = null
        anchor = Anchor(song, tick, rollover, rollover || resumed || freshStart)
        pending = null
    }

    /** Avoid advertising lyrics for the outgoing title with the incoming ordinal. */
    fun changing(song: MusicLyrics.Song, now: Long): Boolean {
        val tick = pending ?: return false
        val old = anchor?.song ?: return false
        return now - tick.updatedAt in 0..1_500L && song.item == tick.item &&
            old.epoch == song.epoch && old.item + 1 == song.item && old.title == song.title
    }

    // A controller read advances both position and timestamp, even if Mango
    // hasn't sent a new playback callback. Only an exact projection of that
    // callback may share its identity. No time tolerance that could mask a seek.
    private fun projection(song: MusicLyrics.Song, sample: Tick, now: Long): Anchor? {
        val a = anchor ?: return null
        if (pending != null || song != a.song || sample.item != song.item ||
            sample.updatedAt !in a.raw.updatedAt..now) return null
        val age = sample.updatedAt - a.raw.updatedAt
        val expected = minOf(song.duration, a.raw.position + age)
        return a.takeIf { sample == a.raw || sample.position == expected }
    }

    /** Identity for comparing state pushes only. Never replace the displayed position. */
    fun observation(song: MusicLyrics.Song, sample: Tick, now: Long): Tick =
        projection(song, sample, now)?.raw ?: sample

    /** Ignore an estimate immediately if a newer seek or playback state wins the callback race. */
    fun estimate(song: MusicLyrics.Song, sample: Tick, now: Long): PlaybackPosition? {
        val a = projection(song, sample, now) ?: return null
        a.correction?.takeIf { it.at <= now }?.let {
            return PlaybackPosition.snapshot(it.elapsed, song.duration, 1.0, true, it.at, now)
        }
        if (!a.confirmed) return null
        return PlaybackPosition.snapshot(if (a.rollover) 0L else a.raw.position, song.duration, 1.0,
            true, a.raw.updatedAt, now)
    }
}
