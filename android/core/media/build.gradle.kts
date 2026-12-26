plugins {
    alias(libs.plugins.cleanme.android.library)
    alias(libs.plugins.cleanme.hilt)
}

dependencies {
    api(projects.core.model)
    implementation(projects.core.common)
    implementation(libs.androidx.core)
    implementation(libs.androidx.exifinterface)
}
