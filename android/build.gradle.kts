import org.gradle.api.logging.StandardOutputListener

// Top-level build file. Plugin versions are declared once here and applied in :app.
plugins {
    id("com.android.application") version "8.5.0" apply false
    id("org.jetbrains.kotlin.android") version "2.0.0" apply false
    id("org.jetbrains.kotlin.plugin.compose") version "2.0.0" apply false
}

// On GitHub Actions, surface Kotlin compiler errors as workflow annotations so they are
// visible on the run summary without opening the raw log.
if (System.getenv("GITHUB_ACTIONS") == "true") {
    allprojects {
        tasks.configureEach {
            if (name.startsWith("compile") && name.contains("Kotlin")) {
                logging.addStandardErrorListener(StandardOutputListener { text ->
                    text.toString().lineSequence()
                        .filter { it.startsWith("e: ") }
                        .forEach { println("::error::" + it.take(400)) }
                })
            }
        }
    }
}
