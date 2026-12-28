package org.dx340.remote.sources

import org.junit.Assert.*
import org.junit.Test

class SupportedSourcesTest {
    @Test fun applicationIdentityDoesNotDependOnTheDeviceOrPresentationOrder() {
        val reversed = SupportedSources.packages.reversed()
        assertEquals(listOf("Apple Music", "Mango Player"), reversed.map(SupportedSources::displayName))
        for (apps in listOf(reversed, listOf("com.apple.android.music"), listOf("com.ibasso.music"))) {
            for (app in apps) {
                val adapter = SupportedSources.adapter(app, mango = "folders", apple = "downloads")
                assertEquals(if (app == "com.ibasso.music") "folders" else "downloads", adapter)
            }
        }
    }

    @Test fun unregisteredPackageGetsNeitherNameNorAssistedAdapter() {
        for (id in listOf("", "com.vendor.music", "com.apple.android.music.beta", "Mango Player")) {
            assertNull(SupportedSources.adapter(id, "folders", "downloads"))
            assertThrows(IllegalArgumentException::class.java) { SupportedSources.displayName(id) }
        }
        assertNull(SupportedSources.adapter(SupportedSources.APPLE, "folders", null))
        assertNull(SupportedSources.adapter(SupportedSources.MANGO, null, "downloads"))
    }
}
