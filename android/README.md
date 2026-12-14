# Control4Free for Android

Android port of the iPhone/iPad app in [`../ios`](../ios): the same screens, the same on-screen
DualShock 4, the same protocol ([`docs/protocol.md`](../docs/protocol.md)). Kotlin, Jetpack Compose
for the menus, a hand-drawn multi-touch `View` for the gamepad, Google WebRTC for the data channels.

## Install

Download `Control4Free.apk` from the **android** workflow artifacts and install it
(allow "install unknown apps" for your browser / file manager). The APK is signed with the debug key,
which is fine for sideloading. Needs Android 8.0+.

## Build

```sh
cd android
gradle assembleRelease      # or open the folder in Android Studio
```

JDK 17 and the Android SDK (platform 35) are required. Output: `app/build/outputs/apk/release/app-release.apk`.

## What maps to what

| iOS | Android |
|---|---|
| `Client.swift` (WebRTC, URLSession) | `Client.kt` (stream-webrtc-android, OkHttp) |
| `Discovery.swift` | `Discovery.kt` (scans the phone's /24, parallel OkHttp) |
| `InputManager.swift` (GameController, CoreMotion) | `InputManager.kt` (`InputDevice` / `KeyEvent` / `MotionEvent`, `SensorManager`, pointer capture for the mouse) |
| `ControllerView.swift`, `ElementView.swift` | `ControllerView.kt` (one `View`, Canvas drawing) |
| `Haptics.swift` | `Haptics.kt` (`Vibrator`) |
| `*ViewController.swift` | `ui/*Screen.kt` (Compose) |
| QR scan (AVFoundation) | CameraX + ML Kit |

## Android specifics

* **Wi-Fi without internet.** Android sends app traffic over mobile data when the Wi-Fi has no internet, so a PS4 on
  such a network would be unreachable. `NetworkBinder` binds the process to the Wi-Fi network.
* **Mouse.** Relative mouse movement needs pointer capture; the pad takes it automatically while a mouse is attached.
* **Gamepad gyro** works through `InputDevice.getSensorManager()` (Android 12+, DualShock 4 / DualSense).
* **Gyro axes** of the phone use the gravity / gyroscope sensors converted to the CoreMotion convention, so the
  steering code is the iOS code unchanged.
* **Android 17+** may ask for the "local network" permission; if connections fail there, allow it in app settings.
* `Theme.settingsSideMargin` (`ui/Theme.kt`) controls the side margin of the settings cards (0 = edge to edge, like iOS).
