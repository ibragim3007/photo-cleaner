package com.cleanme.core.common

/** What kind of build this is. Filled in by the app module from its `BuildConfig`. */
data class BuildInfo(
    val isDebug: Boolean,
    /** Tester builds always run as Premium. */
    val forcePremium: Boolean,
    val versionName: String,
    val versionCode: Int,
    val applicationId: String,
    val revenueCatKey: String,
    val analyticsUrl: String,
)

/**
 * Switches for trying things out, debug builds only:
 *
 *     adb shell am start -n <id>/com.cleanme.app.MainActivity --ez premium true --ei swipeQuotaUsed 149
 *
 * Read once, when the process starts from that intent.
 */
class LaunchFlags {
    private var values: Map<String, String> = emptyMap()

    fun load(extras: Map<String, String>) {
        values = extras
    }

    operator fun contains(name: String): Boolean = values[name].let { it != null && it != "false" }
    fun int(name: String): Int? = values[name]?.toIntOrNull()
    fun string(name: String): String? = values[name]
}
