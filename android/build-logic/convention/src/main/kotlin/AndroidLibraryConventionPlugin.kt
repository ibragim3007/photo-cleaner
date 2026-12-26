import com.android.build.api.dsl.LibraryExtension
import org.gradle.api.JavaVersion
import org.gradle.api.Plugin
import org.gradle.api.Project
import org.gradle.api.tasks.testing.Test
import org.gradle.kotlin.dsl.configure
import org.gradle.kotlin.dsl.dependencies
import org.gradle.kotlin.dsl.project
import org.gradle.kotlin.dsl.withType

/** An Android library. Its namespace follows its path: `:core:data` → `com.cleanme.core.data`. */
class AndroidLibraryConventionPlugin : Plugin<Project> {
    override fun apply(target: Project) = with(target) {
        pluginManager.apply("com.android.library")
        extensions.configure<LibraryExtension> {
            namespace = "com.cleanme" + path.replace(':', '.')
            compileSdk = version("compileSdk").toInt()
            defaultConfig { minSdk = version("minSdk").toInt() }
            compileOptions {
                sourceCompatibility = JavaVersion.VERSION_17
                targetCompatibility = JavaVersion.VERSION_17
            }
            testOptions.unitTests {
                isIncludeAndroidResources = true
                isReturnDefaultValues = true
            }
        }
        configureKotlin()
        // A module without tests of its own is fine.
        tasks.withType<Test>().configureEach { failOnNoDiscoveredTests.set(false) }
        dependencies {
            add("testImplementation", library("junit"))
            add("testImplementation", library("coroutines-test"))
            add("testImplementation", testFixtures(project(":core:model")))
        }
    }
}
