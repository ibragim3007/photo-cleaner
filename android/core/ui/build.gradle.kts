plugins {
    alias(libs.plugins.cleanme.android.library)
    alias(libs.plugins.cleanme.android.compose)
    alias(libs.plugins.cleanme.hilt)
}

dependencies {
    api(projects.core.designsystem)
    api(projects.core.model)
    implementation(projects.core.common)
    implementation(projects.core.media)
    implementation(projects.core.data)
    implementation(projects.core.premium)
    implementation(projects.core.analytics)
    implementation(projects.core.jobs)
    implementation(libs.androidx.core)
    implementation(libs.androidx.activity.compose)
    implementation(libs.androidx.lifecycle.viewmodel.compose)
    implementation(libs.androidx.hilt.navigation.compose)
    api(libs.coil.compose)
    implementation(libs.coil.video)
    implementation(libs.media3.exoplayer)
    implementation(libs.media3.ui.compose)
}
