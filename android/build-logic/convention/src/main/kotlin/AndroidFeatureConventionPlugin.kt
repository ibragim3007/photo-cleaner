import org.gradle.api.Plugin
import org.gradle.api.Project
import org.gradle.kotlin.dsl.dependencies
import org.gradle.kotlin.dsl.project

/**
 * A screen or a family of screens. Features see the core layers and never each other:
 * they reach other screens through `AppNavigator` from `:core:ui`.
 */
class AndroidFeatureConventionPlugin : Plugin<Project> {
    override fun apply(target: Project) = with(target) {
        pluginManager.apply("cleanme.android.library")
        pluginManager.apply("cleanme.android.compose")
        pluginManager.apply("cleanme.hilt")
        dependencies {
            for (module in CORE) add("implementation", project(":core:$module"))
            add("implementation", library("androidx-core"))
            add("implementation", library("androidx-activity-compose"))
            add("implementation", library("androidx-lifecycle-viewmodel-compose"))
            add("implementation", library("androidx-hilt-navigation-compose"))
            add("implementation", library("coroutines-android"))
        }
    }

    private companion object {
        val CORE = listOf(
            "model", "common", "resources", "designsystem", "analytics", "premium", "media", "analysis", "compress", "data", "vault",
            "jobs", "ui",
        )
    }
}
