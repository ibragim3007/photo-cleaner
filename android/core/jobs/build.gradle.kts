plugins {
    alias(libs.plugins.cleanme.android.library)
    alias(libs.plugins.cleanme.hilt)
}

dependencies {
    implementation(projects.core.common)
    implementation(projects.core.model)
    implementation(projects.core.resources)
    implementation(libs.androidx.core)
}
