plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.control4free.controller"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.control4free.controller"
        minSdk = 26
        targetSdk = 35
        // CI passes the run number as the build number (like the iOS workflow auto-increment).
        versionCode = (System.getenv("GITHUB_RUN_NUMBER") ?: "1").toInt()
        versionName = System.getenv("VERSION_NAME") ?: "2.0.0"
        // CI knows the repository (owner/name); the app looks for updates in its releases. Empty for local builds.
        buildConfigField("String", "UPDATE_REPO", "\"${System.getenv("GITHUB_REPOSITORY") ?: ""}\"")
        // WebRTC ships four ABIs (~15 MB each); phones are arm64 / armv7 only.
        ndk { abiFilters += listOf("arm64-v8a", "armeabi-v7a") }
    }

    // CI passes the permanent key from GitHub secrets; without it (local builds) the debug key is used.
    val keystorePath = System.getenv("KEYSTORE_FILE")
    signingConfigs {
        if (keystorePath != null) create("permanent") {
            storeFile = file(keystorePath)
            storeType = "PKCS12"
            storePassword = System.getenv("KEYSTORE_PASSWORD")
            keyAlias = "control4free"
            keyPassword = System.getenv("KEYSTORE_PASSWORD")
        }
    }

    buildTypes {
        release {
            isMinifyEnabled = false
            // The same key on every build lets a new APK install over the old one.
            signingConfig = signingConfigs.findByName("permanent") ?: signingConfigs.getByName("debug")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    lint {
        abortOnError = false
        checkReleaseBuilds = false
    }

    packaging {
        resources.excludes += "/META-INF/{AL2.0,LGPL2.1}"
        jniLibs.pickFirsts += listOf("**/libc++_shared.so")
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2024.10.01"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")
    implementation("androidx.activity:activity-compose:1.9.3")
    implementation("androidx.core:core-ktx:1.15.0")

    // HTTP to the PS4 (SDP offer, status probe, discovery)
    implementation("com.squareup.okhttp3:okhttp:4.12.0")

    // Google's WebRTC for Android (the same engine as on iOS): data channels only.
    implementation("io.getstream:stream-webrtc-android:1.3.8")

    // QR scanner
    implementation("androidx.camera:camera-camera2:1.3.4")
    implementation("androidx.camera:camera-lifecycle:1.3.4")
    implementation("androidx.camera:camera-view:1.3.4")
    implementation("com.google.mlkit:barcode-scanning:17.3.0")
}
