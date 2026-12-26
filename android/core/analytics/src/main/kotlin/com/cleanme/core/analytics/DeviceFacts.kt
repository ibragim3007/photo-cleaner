package com.cleanme.core.analytics

import android.os.Build
import java.util.Locale

/** What the dashboard knows about the phone. */
internal class DeviceFacts(val appVersion: String, val environment: String) {
    val osVersion: String = "Android ${Build.VERSION.RELEASE}"
    val model: String = "${Build.MANUFACTURER} ${Build.MODEL}".take(50)

    fun locale(): String = Locale.getDefault().run { if (country.isEmpty()) language else "${language}_$country" }
    fun language(): String? = Locale.getDefault().language.ifEmpty { null }
    fun country(): String? = Locale.getDefault().country.takeIf { it.length == 2 }
}
