import java.util.Properties

plugins {
    alias(libs.plugins.cleanme.android.application)
    alias(libs.plugins.cleanme.android.compose)
    alias(libs.plugins.cleanme.hilt)
    alias(libs.plugins.kotlin.serialization)
}

// Firebase joins in once its file is here (see README); without it the app runs the same.
if (file("google-services.json").exists()) apply(plugin = libs.plugins.google.services.get().pluginId)

/** The upload key: `keystore.properties` next to `settings.gradle.kts`, never in git. */
val signing = rootProject.file("keystore.properties").takeIf { it.exists() }?.let { file ->
    Properties().apply { file.inputStream().use(::load) }
}

android {
    namespace = "com.cleanme.app"

    defaultConfig {
        applicationId = "ibragim.photocleaner"
        versionCode = 1
        versionName = "1.0"
        buildConfigField("boolean", "FORCE_PREMIUM", "false")
        buildConfigField("String", "REVENUECAT_KEY", "\"${property("cleanme.revenueCatKey")}\"")
        buildConfigField("String", "ANALYTICS_URL", "\"${property("cleanme.analyticsUrl")}\"")
    }

    if (signing != null) {
        signingConfigs.create("release") {
            storeFile = rootProject.file(signing.getProperty("storeFile"))
            storePassword = signing.getProperty("storePassword")
            keyAlias = signing.getProperty("keyAlias")
            keyPassword = signing.getProperty("keyPassword")
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
            buildConfigField("String", "ANALYTICS_URL", "\"${property("cleanme.analyticsUrl.debug")}\"")
        }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            signingConfig = signingConfigs.findByName("release")
        }
        /** The release as testers get it: Premium always on, nothing sent to analytics. */
        create("beta") {
            initWith(getByName("release"))
            matchingFallbacks += "release"
            applicationIdSuffix = ".beta"
            signingConfig = signingConfigs.getByName("debug")
            buildConfigField("boolean", "FORCE_PREMIUM", "true")
            buildConfigField("String", "ANALYTICS_URL", "\"\"")
        }
    }

    buildFeatures.buildConfig = true
    lint {
        // One report for the whole app.
        checkDependencies = true
        warningsAsErrors = false
        // Versions move together, by hand.
        disable += setOf("GradleDependency", "NewerVersionAvailable", "AndroidGradlePluginVersion", "OldTargetApi")
        // Portrait on purpose, like the iPhone app; words come from the iOS catalog, plurals included.
        disable += setOf("LockedOrientationActivity", "DiscouragedApi", "PluralsCandidate")
    }
    androidResources.localeFilters += listOf("en", "ru")
    packaging.resources.excludes += "/META-INF/{AL2.0,LGPL2.1}"
}

dependencies {
    for (module in listOf("model", "common", "resources", "designsystem", "analytics", "premium", "media", "analysis", "data", "vault", "jobs", "ui")) {
        implementation(project(":core:$module"))
    }
    for (module in listOf("onboarding", "home", "album", "swipe", "similar", "junk", "compress", "vault", "tournament", "paywall", "settings")) {
        implementation(project(":feature:$module"))
    }
    implementation(libs.androidx.core)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.navigation.compose)
    implementation(libs.androidx.hilt.navigation.compose)
    implementation(libs.androidx.work)
    implementation(libs.serialization.json)
}
