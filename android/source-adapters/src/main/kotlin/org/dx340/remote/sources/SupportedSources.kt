package org.dx340.remote.sources

/** Source identity is an application id, never a player model or a list index.
 * Display order can change without redirecting another app's assisted actions.
 * A new source needs an explicit adapter and separate capability checks. */
object SupportedSources {
    const val MANGO = "com.ibasso.music"
    const val APPLE = "com.apple.android.music"

    private val names = linkedMapOf(MANGO to "Mango Player", APPLE to "Apple Music")
    val packages: List<String> = names.keys.toList()

    fun displayName(id: String): String = requireNotNull(names[id]) { "MISSING_SOURCE" }

    internal fun <T> adapter(id: String, mango: T?, apple: T?): T? = when (id) {
        MANGO -> mango
        APPLE -> apple
        else -> null
    }
}
