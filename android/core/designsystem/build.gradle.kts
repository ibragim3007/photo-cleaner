plugins {
    alias(libs.plugins.cleanme.android.library)
    alias(libs.plugins.cleanme.android.compose)
}

dependencies {
    api(projects.core.resources)
    implementation(libs.androidx.core)
    implementation(libs.androidx.activity.compose)
}
