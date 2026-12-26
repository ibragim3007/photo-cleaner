plugins {
    alias(libs.plugins.cleanme.android.library)
    alias(libs.plugins.cleanme.hilt)
    alias(libs.plugins.kotlin.serialization)
}

dependencies {
    api(projects.core.analysis)
    api(projects.core.media)
    api(projects.core.model)
    implementation(projects.core.common)
    implementation(projects.core.resources)
    implementation(projects.core.analytics)
    implementation(projects.core.premium)
    implementation(projects.core.jobs)
    implementation(platform(libs.firebase.bom))
    implementation(libs.firebase.config)
    implementation(libs.androidx.core)
    implementation(libs.androidx.work)
}
