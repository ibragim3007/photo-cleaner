pluginManagement {
    includeBuild("build-logic")
    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google.*")
                includeGroupByRegex("androidx.*")
            }
        }
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode = RepositoriesMode.FAIL_ON_PROJECT_REPOS
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "CleanMe"
enableFeaturePreview("TYPESAFE_PROJECT_ACCESSORS")

include(":app")

include(":core:model")
include(":core:common")
include(":core:resources")
include(":core:designsystem")
include(":core:analytics")
include(":core:premium")
include(":core:media")
include(":core:analysis")
include(":core:compress")
include(":core:vault")
include(":core:data")
include(":core:jobs")
include(":core:ui")

include(":feature:onboarding")
include(":feature:home")
include(":feature:album")
include(":feature:swipe")
include(":feature:similar")
include(":feature:junk")
include(":feature:compress")
include(":feature:vault")
include(":feature:tournament")
include(":feature:paywall")
include(":feature:settings")
