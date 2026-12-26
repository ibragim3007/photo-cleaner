package com.cleanme.core.resources

import android.content.Context
import androidx.annotation.PluralsRes
import androidx.annotation.StringRes
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton

/** Texts for places without a screen: notifications, background jobs, toasts from ViewModels. */
@Singleton
class Strings @Inject constructor(@param:ApplicationContext private val context: Context) {
    val resources get() = context.resources
    val format: DSFormat get() = DSFormat(context.resources)

    fun get(@StringRes id: Int, vararg args: Any): String = context.resources.getString(id, *args)
    fun plural(@PluralsRes id: Int, count: Int, vararg args: Any): String =
        context.resources.getQuantityString(id, count, *(if (args.isEmpty()) arrayOf(count) else args))
}
