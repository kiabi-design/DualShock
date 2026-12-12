pluginManagement {
    repositories {
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "Control4Free"
include(":app")

// On GitHub Actions, report why a build failed as workflow annotations.
if (System.getenv("GITHUB_ACTIONS") == "true") {
    gradle.buildFinished {
        val failure = failure
        if (failure != null) {
            var t: Throwable? = failure
            var n = 0
            while (t != null && n < 6) {
                val msg = (t.message ?: t.javaClass.name).replace("\n", " | ").take(500)
                println("::error::" + msg)
                t = t.cause
                n++
            }
        }
    }
}
