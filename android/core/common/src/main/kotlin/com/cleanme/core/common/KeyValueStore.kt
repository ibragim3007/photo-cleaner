package com.cleanme.core.common

import android.content.SharedPreferences
import androidx.core.content.edit
import java.time.Instant

/**
 * Small settings and counters, read synchronously.
 *
 * SharedPreferences rather than DataStore on purpose: the first frame already depends on these
 * values (is onboarding done, how many swipes are left), and the file is loaded before it.
 */
interface KeyValueStore {
    fun string(key: String): String?
    fun long(key: String): Long?
    fun double(key: String): Double?
    fun boolean(key: String): Boolean?
    fun contains(key: String): Boolean

    fun put(key: String, value: String?)
    fun put(key: String, value: Long?)
    fun put(key: String, value: Double?)
    fun put(key: String, value: Boolean?)
    fun remove(key: String)
    fun clear()

    fun int(key: String): Int? = long(key)?.toInt()
    fun put(key: String, value: Int?) = put(key, value?.toLong())
    fun instant(key: String): Instant? = long(key)?.let(Instant::ofEpochMilli)
    fun put(key: String, value: Instant?) = put(key, value?.toEpochMilli())
}

class PreferencesStore(private val preferences: SharedPreferences) : KeyValueStore {
    override fun string(key: String): String? = read(key) { getString(key, null) }
    override fun long(key: String): Long? = read(key) { getLong(key, 0) }
    override fun double(key: String): Double? = long(key)?.let(Double::fromBits)
    override fun boolean(key: String): Boolean? = read(key) { getBoolean(key, false) }
    override fun contains(key: String): Boolean = preferences.contains(key)

    override fun put(key: String, value: String?) = write(key, value) { putString(key, it) }
    override fun put(key: String, value: Long?) = write(key, value) { putLong(key, it) }
    override fun put(key: String, value: Double?) = write(key, value) { putLong(key, it.toRawBits()) }
    override fun put(key: String, value: Boolean?) = write(key, value) { putBoolean(key, it) }
    override fun remove(key: String) = preferences.edit { remove(key) }
    override fun clear() = preferences.edit(commit = true) { clear() }

    private inline fun <T> read(key: String, get: SharedPreferences.() -> T): T? =
        if (preferences.contains(key)) preferences.get() else null

    private inline fun <T : Any> write(key: String, value: T?, put: SharedPreferences.Editor.(T) -> Unit) =
        preferences.edit { if (value == null) remove(key) else put(value) }
}

/** For tests and previews. */
class InMemoryStore : KeyValueStore {
    private val values = mutableMapOf<String, Any>()

    override fun string(key: String) = values[key] as? String
    override fun long(key: String) = values[key] as? Long
    override fun double(key: String) = values[key] as? Double
    override fun boolean(key: String) = values[key] as? Boolean
    override fun contains(key: String) = key in values
    override fun put(key: String, value: String?) = set(key, value)
    override fun put(key: String, value: Long?) = set(key, value)
    override fun put(key: String, value: Double?) = set(key, value)
    override fun put(key: String, value: Boolean?) = set(key, value)
    override fun remove(key: String) { values.remove(key) }
    override fun clear() = values.clear()

    private fun set(key: String, value: Any?) {
        if (value == null) values.remove(key) else values[key] = value
    }
}
