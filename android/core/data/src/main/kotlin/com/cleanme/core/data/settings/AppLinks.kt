package com.cleanme.core.data.settings

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.Settings
import com.cleanme.core.common.BuildInfo
import com.cleanme.core.premium.BillingGateway
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton

/** Everything the app opens outside itself. */
@Singleton
class AppLinks @Inject constructor(
    @param:ApplicationContext private val context: Context,
    private val build: BuildInfo,
    private val billing: BillingGateway,
) {
    /** “1.0 (12)”. */
    val version: String get() = "${build.versionName} (${build.versionCode})"

    fun openPrivacy() = view("https://caring-nyala-cfa.notion.site/CleanMe-Privacy-Policy-4407a5398e0c80c19338ef35bc41e485")
    fun openTerms() = view("https://caring-nyala-cfa.notion.site/CleanMe-Terms-of-Use-4407a5398e0c8046995de52577ba697f")
    fun openSubscriptions() = view("https://play.google.com/store/account/subscriptions?package=${build.applicationId}")
    fun openStorePage() {
        if (!view("market://details?id=${build.applicationId}")) view("https://play.google.com/store/apps/details?id=${build.applicationId}")
    }

    /** The app's own page in the system settings: permissions, notifications, language. */
    fun openAppSettings() = start(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)))

    fun openLanguageSettings() {
        val isOpen = Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            start(Intent(Settings.ACTION_APP_LOCALE_SETTINGS, Uri.fromParts("package", context.packageName, null)))
        if (!isOpen) openAppSettings()
    }

    fun openNotificationSettings() =
        start(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName))

    /** The phone's gallery, where the trash is. */
    fun openGallery(): Boolean = start(Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_GALLERY)) ||
        start(Intent(Intent.ACTION_VIEW, MediaStore.Images.Media.EXTERNAL_CONTENT_URI))

    /** A letter that already says which version and system it's about, and the RevenueCat ID. */
    fun writeToSupport(): Boolean {
        val details = supportDetails(build, Build.VERSION.RELEASE, billing.customerId)
        val uri = Uri.parse("mailto:$SUPPORT?subject=CleanMe&body=${Uri.encode("\n\n\n$details")}")
        return start(Intent(Intent.ACTION_SENDTO, uri))
    }

    private fun view(url: String) = start(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    private fun start(intent: Intent) = runCatching { context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }.isSuccess

    companion object {
        const val SUPPORT = "contact@indare.app"

        internal fun supportDetails(build: BuildInfo, system: String, customerId: String?) =
            "CleanMe ${build.versionName} (${build.versionCode}) · Android $system" + customerId?.let { "\nRevenueCat ID: $it" }.orEmpty()
    }
}
