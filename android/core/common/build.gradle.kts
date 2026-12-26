plugins {
    alias(libs.plugins.cleanme.android.library)
    alias(libs.plugins.cleanme.hilt)
    alias(libs.plugins.kotlin.serialization)
}

dependencies {
    api(libs.coroutines.android)
    api(libs.serialization.json)
    implementation(libs.androidx.core)
    implementation(libs.androidx.lifecycle.process)
}
