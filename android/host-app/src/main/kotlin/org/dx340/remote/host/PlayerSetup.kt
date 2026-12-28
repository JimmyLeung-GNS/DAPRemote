package org.dx340.remote.host

/** The model is a local hint, never an identifier for discovery or approval. */
internal object PlayerSetup {
    fun heading(model: String?): String {
        val label = model?.filterNot(Char::isISOControl)?.trim()?.take(60)
        return if (label.isNullOrBlank() || label.equals("unknown", ignoreCase = true)) "DAP Companion"
            else "DAP Companion · $label"
    }

    fun coverHelp(supported: Boolean, enabled: Boolean): String {
        if (!supported) return "Cover previews are unavailable for this version of Apple Music. You can turn them off here."
        val setup = if (enabled) "" else "Enable Apple Music browsing first. "
        return setup + "When you browse, Companion temporarily captures the Apple Music screen to crop covers. " +
            "It sends only small pictures to your approved phone and never saves the screen image."
    }

    fun browsing(shared: Boolean, mango: String?, apple: String?): String {
        val apps = listOfNotNull(mango?.let { "Mango · $it" }, apple?.let { "Apple Music · $it" })
        val folder = "Music folder · " + if (shared) "shared" else "not shared"
        if (apps.isEmpty()) return "$folder\nNo supported music app is enabled. Check Mango Player or Apple Music."
        val hint = if (mango == null) "\nLocal file playback needs Mango Player." else ""
        return "$folder\n" + apps.joinToString("    ") + hint
    }
}
