import com.android.build.api.dsl.ApplicationExtension
import com.android.build.api.dsl.LibraryExtension
import org.gradle.api.Plugin
import org.gradle.api.Project
import org.gradle.kotlin.dsl.dependencies
import org.gradle.kotlin.dsl.findByType
import org.gradle.kotlin.dsl.withType
import org.jetbrains.kotlin.gradle.tasks.KotlinCompile

class AndroidComposeConventionPlugin : Plugin<Project> {
    override fun apply(target: Project) = with(target) {
        pluginManager.apply("org.jetbrains.kotlin.plugin.compose")
        extensions.findByType<LibraryExtension>()?.buildFeatures?.compose = true
        extensions.findByType<ApplicationExtension>()?.buildFeatures?.compose = true
        tasks.withType<KotlinCompile>().configureEach {
            compilerOptions.freeCompilerArgs.addAll(
                "-opt-in=androidx.compose.foundation.ExperimentalFoundationApi",
                "-opt-in=androidx.compose.foundation.layout.ExperimentalLayoutApi",
                "-opt-in=androidx.compose.material3.ExperimentalMaterial3Api",
                "-opt-in=androidx.compose.animation.ExperimentalSharedTransitionApi",
            )
        }
        dependencies {
            add("implementation", platform(library("compose-bom")))
            add("implementation", library("compose-ui"))
            add("implementation", library("compose-foundation"))
            add("implementation", library("compose-material3"))
            add("implementation", library("compose-ui-tooling-preview"))
            add("implementation", library("androidx-lifecycle-runtime-compose"))
            add("debugImplementation", library("compose-ui-tooling"))
        }
    }
}
