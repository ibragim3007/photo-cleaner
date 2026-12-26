package com.cleanme.core.analytics

import android.content.Context
import android.os.Bundle
import com.google.firebase.FirebaseApp
import com.google.firebase.analytics.FirebaseAnalytics

/** Mirrors events to Firebase. Absent until the app has a `google-services.json`. */
internal class FirebaseSink private constructor(private val analytics: FirebaseAnalytics) {
    fun log(name: String, params: Map<String, Any>) {
        val bundle = Bundle()
        for ((key, value) in params) {
            if (value is Number) bundle.putLong(key, value.toLong()) else bundle.putString(key, value.toString())
        }
        analytics.logEvent(name, bundle)
    }

    companion object {
        fun create(context: Context): FirebaseSink? =
            if (FirebaseApp.getApps(context).isEmpty()) null else FirebaseSink(FirebaseAnalytics.getInstance(context))
    }
}
