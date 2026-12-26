plugins {
    alias(libs.plugins.cleanme.android.library)
    alias(libs.plugins.cleanme.android.compose)
    alias(libs.plugins.cleanme.hilt)
    alias(libs.plugins.kotlin.serialization)
}

dependencies {
    api(projects.core.compress)
    implementation(projects.core.common)
    implementation(projects.core.model)
    implementation(projects.core.media)
    implementation(projects.core.data)
    implementation(projects.core.designsystem)
    implementation(libs.androidx.core)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.biometric)
    implementation(libs.androidx.exifinterface)
}
