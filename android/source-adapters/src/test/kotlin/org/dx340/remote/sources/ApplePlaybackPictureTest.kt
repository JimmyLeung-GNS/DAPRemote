package org.dx340.remote.sources

import org.junit.Assert.*
import org.junit.Test

class ApplePlaybackPictureTest {
    private val track = "1".repeat(64)
    private val picture = "2".repeat(64)
    private val uri = "content://com.apple.android.music.provider.ArtworkProvider/a/b/c/1"

    @Test fun readsOnlyOnceForAnUnchangedTrackAndCurrentPublicDescriptor() {
        val slot = ApplePlaybackPicture()
        assertNull(slot.begin())
        for (other in listOf("https://invalid.example/art", "content://other/a", "$uri" + "x".repeat(1025))) {
            assertNull(slot.select(track, other))
            assertNull(slot.begin())
        }
        assertNull(slot.select(track, uri))
        val request = requireNotNull(slot.begin())
        assertFalse(request.matches(uri + "2"))
        assertTrue(request.matches(uri))
        assertNull(slot.select(track, uri))
        assertNull(slot.begin())
        assertTrue(slot.complete(request, true) { picture })
        assertEquals(picture, slot.select(track, uri))
        assertNull(slot.begin())
        assertNull(slot.select(track, uri + "2"))
        assertNotNull(slot.begin())
        assertNull(slot.select("no track", uri))
        assertNull(slot.begin())
    }

    @Test fun noOldSongAfterAChangeReturnOrDisconnect() {
        for (boundary in listOf("track", "icon", "disconnect", "new session")) {
            val slot = ApplePlaybackPicture()
            slot.select(track, uri)
            val stale = requireNotNull(slot.begin())
            when (boundary) {
                "track" -> slot.select("a".repeat(64), uri)
                "icon" -> slot.select(track, uri + "2")
                "new session" -> slot.clear()
            }
            assertNull(slot.select(track, uri))
            assertFalse(slot.complete(stale, boundary != "disconnect") { error("stale picture") })
            assertNull(slot.select(track, uri))
            val fresh = requireNotNull(slot.begin())
            assertTrue(slot.complete(fresh, true) { picture })
        }
    }

    @Test fun unavailableOrInvalidImagesDoNotLoopOnEveryClockTick() {
        for (result in listOf(null, "not-a-key")) {
            val slot = ApplePlaybackPicture()
            slot.select(track, uri)
            assertFalse(slot.complete(requireNotNull(slot.begin()), true) { result })
            repeat(20) {
                assertNull(slot.select(track, uri))
                assertNull(slot.begin())
            }
        }
    }

    @Test fun onlyActiveImageRecipientsCanRequestAnOptionalRead() {
        val phone = StateChanges()
        val watch = StateChanges(watchUpdates = true, watchArtwork = true)
        assertFalse(StateChanges(watchUpdates = true).acceptsArtwork)
        assertTrue(watch.acceptsArtwork)
        watch.dim()
        assertFalse(watch.acceptsArtwork)
        assertTrue(phone.acceptsArtwork)
    }
}
