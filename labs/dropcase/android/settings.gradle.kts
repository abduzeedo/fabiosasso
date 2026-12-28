pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
    resolutionStrategy.eachPlugin {
        if (requested.id.id == "com.android.application") useModule("com.android.tools.build:gradle:${requested.version}")
    }
}
dependencyResolutionManagement { repositories { google(); mavenCentral() } }
rootProject.name = "Dropcase"
include(":app")
