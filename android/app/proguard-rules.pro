# WebRTC
-keep class org.webrtc.** { *; }
-dontwarn org.webrtc.**

# Ktor
-keep class io.ktor.** { *; }
-dontwarn io.ktor.**

# Koin
-keep class org.koin.** { *; }
-dontwarn org.koin.**

# kotlinx.serialization
-keep class kotlinx.serialization.** { *; }
-dontwarn kotlinx.serialization.**

# ML Kit
-keep class com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**

# ZXing
-keep class com.google.zxing.** { *; }
-dontwarn com.google.zxing.**

# CameraX
-keep class androidx.camera.** { *; }
-dontwarn androidx.camera.**


# Keep ViewModels
-keep class com.control4free.presentation.**ViewModel { *; }

# Keep model classes
-keep class com.control4free.domain.model.** { *; }

# Keep repository interfaces
-keep interface com.control4free.domain.repository.** { *; }