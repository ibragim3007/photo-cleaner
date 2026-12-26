plugins {
    alias(libs.plugins.cleanme.jvm.library)
    alias(libs.plugins.kotlin.serialization)
    `java-test-fixtures`
}

dependencies {
    api(libs.serialization.json)
}
