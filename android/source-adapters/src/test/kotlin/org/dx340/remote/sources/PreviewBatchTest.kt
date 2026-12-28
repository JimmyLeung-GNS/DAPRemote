package org.dx340.remote.sources

import org.junit.Assert.*
import org.junit.Test

class PreviewBatchTest {
    @Test fun brokenSharedUriCannotMixEmbeddedArtworkBetweenSongs() {
        val page = PreviewBatch<String, String>()
        assertEquals("first", page.resolve(0, "bad", 11, { throw SecurityException() }, { "first" }))
        assertEquals("second", page.resolve(1, "bad", 12, { null }, { "second" }))
        assertNull(page.resolve(2, "bad", null, { null }, { error("no embedded picture") }))
        assertEquals(mapOf(0 to "first", 1 to "second"), page.verified { it + 11 })
        assertEquals(mapOf(1 to "second"), page.verified { 12 })
        assertTrue(page.verified { null }.isEmpty())
    }

    @Test fun providerPreferredForQueuesAndOnlySuccessfulReadsAreShared() {
        val page = PreviewBatch<String, String>()
        var reads = 0
        var conversions = 0
        fun row(i: Int) = page.resolve(i, "cover", i, {
            if (++reads == 1) null else "provider"
        }, { conversions++; "embedded" })
        assertEquals("embedded", row(0))
        assertEquals("provider", row(1))
        assertEquals("provider", row(2))
        assertEquals(2, reads)
        assertEquals(1, conversions)
        assertEquals(mapOf(1 to "provider", 2 to "provider"), page.verified { null })
    }

    @Test fun photographWithoutUriMustRetainItsOwnGeneration() {
        val page = PreviewBatch<String, String>()
        assertEquals("only", page.resolve(0, null, 8, { error("no URI") }, { "only" }))
        assertNull(page.resolve(1, null, 9, { error("no URI") }, { error("recycled") }))
        assertEquals(mapOf(0 to "only"), page.verified { 8 })
        assertTrue(page.verified { 9 }.isEmpty())
    }

    @Test fun nativeBrowserUsesTheSourceBitmapFirstAndCanStillUseTheProvider() {
        val page = PreviewBatch<String, String>(preferEmbedded = true)
        var reads = 0
        fun provider(@Suppress("UNUSED_PARAMETER") uri: String): String = "source".also { reads++ }
        assertEquals("direct", page.resolve(0, "one", 10, ::provider, { "direct" }))
        assertEquals(0, reads)
        assertEquals("source", page.resolve(1, "one", 11, ::provider, { null }))
        assertEquals(1, reads)
        assertEquals(mapOf(1 to "source"), page.verified { null })
    }
}
