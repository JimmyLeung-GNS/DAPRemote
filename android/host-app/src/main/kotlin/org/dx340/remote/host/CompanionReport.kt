package org.dx340.remote.host

import org.dx340.remote.sources.SupportedSources
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Main thread only. Never accept a source snapshot, request, device identifier or wall clock. */
internal class CompanionReport {
    private enum class Event {
        ADVERTISING, CONNECTED, CONNECTION_FAILED, ENCRYPTED_SUBSCRIPTION, SUBSCRIPTION_DISABLED,
        PAIRING_WINDOW, NEW_CONTROLLER, CONTROLLER_APPROVED, APPROVAL_DENIED, CONTROLLER_CONNECTED,
        PAIRING_CANCELLED, PAIRING_EXPIRED, ACCESS_REVOKED, BLUETOOTH_OFF, BLUETOOTH_PAUSED,
        AUTHORITY_REQUIRED, CERTIFICATE_REQUEST,
        BLUETOOTH_RECOVERING, BLE_START_FAILED, BLE_START_TIMEOUT, BLE_REPLY_TIMEOUT, BOOTSTRAP_TIMEOUT,
        REQUEST_ERROR, SERVICE_RECOVERED, PACKAGE_UPDATE_RECOVERED, VISIBLE_RECOVERY, BOOT_RECOVERY, OTHER
    }

    private val events = ArrayDeque<Event>()

    fun record(message: String) {
        val code = message.substringBefore(':')
        val event = Event.entries.firstOrNull { it.name == code } ?: Event.OTHER
        if (events.size == 200) events.removeFirst()
        events.addLast(event)
    }

    fun snapshot(api: Int, controllers: Int, installed: (String) -> Boolean,
                 capabilities: (String) -> JSONObject): JSONObject {
        val sources = JSONArray()
        for (id in SupportedSources.packages) {
            val source = JSONObject().put("id", id).put("installed", installed(id))
            val flags = JSONObject()
            val caps = capabilities(id)
            for (key in publicFlags) (caps.opt(key) as? Boolean)?.let { flags.put(key, it) }
            sources.put(source.put("capabilities", flags))
        }
        return JSONObject().put("formatVersion", 1).put("androidApi", api)
            .put("controllerCount", controllers).put("sources", sources)
            .put("events", JSONArray(events.map { it.name }))
    }

    companion object {
        private val publicFlags = listOf("canPlay", "canPause", "canSeek", "canNext", "canPrevious",
            "canReadQueue", "canBrowse", "canPlayItem", "canReadMusicLyrics", "canReadCovers",
            "canBrowseMusicFolder", "canWakeForLibrary", "canAdjustVolume")

        // Earlier versions kept the latest source snapshot here. Never touch picker destinations.
        fun removeLegacySnapshot(filesDir: File): Boolean {
            val file = File(filesDir, "diagnostic.json")
            return !file.exists() || file.delete()
        }
    }
}
