plugins {
    alias(libs.plugins.cleanme.android.library)
    alias(libs.plugins.cleanme.hilt)
    alias(libs.plugins.kotlin.serialization)
}

dependencies {
    implementation(projects.core.common)
    implementation(projects.core.model)
    implementation(projects.core.media)
    implementation(libs.mlkit.face)
}
