# Android setup and verification — 15 October 2026

Workspace: G:\src\project\smart_khata_app. Target shop phone: Vivo V20; its installed Android version and physical-device behavior remain to be checked.

## Completed setup

- Flutter 3.44.4 stable, Dart 3.12.2, Android Studio JDK 21.
- Android Build-Tools 36.0.0 installed through scripts/complete-android-sdk.ps1. The earlier approval-service usage-limit failure is resolved.
- Android SDK Platform 35 installed by Gradle for a plugin dependency; Platform 36 was already present.
- The official Build-Tools archive (58,699,878 bytes) was verified against SHA-1 F16CCFFD34DE8790DEDE813A6C7D8E2C11A27B50 from Google's https://dl.google.com/android/repository/repository2-3.xml manifest.
- Archive: https://dl.google.com/android/repository/build-tools_r36_windows.zip. Local archive and extraction are ignored under tmp/android. The temporary android-16 staging copy in the SDK was removed after installation.
- The existing Android emulator boots with software rendering and Vulkan disabled. This local workaround is not an application requirement.

## Build in progress

The debug APK is compiling. Dart/SQLite native builds and Android plugin compilation have proceeded without application errors. The current gate is downloading Flutter's x64 debug emulator engine (119,176,330 bytes) from the official Flutter artifact repository. Do not treat an uncompleted build as verified.

The first build used a process-only IPv4 JVM diagnostic and a 2 GB Gradle heap via GRADLE_OPTS. No permanent JVM/network setting was changed. A live-file read showed that Windows directory entries could report zero-byte downloads while the open files were actively growing; use actual file handles to measure progress.

## Commands

```powershell
flutter build apk --debug
flutter test integration_test/foundation_test.dart -d emulator-5554 --dart-define=CAPTURE_PREVIEWS=true
```

Preserve the normal app APK separately before the integration test overwrites build outputs with its test entry point.

The integration test uses a unique app-private database through the real Drift Flutter opener. It records cash 40,000 and 20 mice at unit cost 500, verifies opening capital 50,000, closes/reopens the database and checks cash, stock, history and displayed quantities. Optional screenshots are stored inside the test application's documents directory for visual review. Android execution is still pending.

Emulator startup:

```powershell
& "$env:LOCALAPPDATA\Android\sdk\emulator\emulator.exe" -avd Medium_Phone_API_36.1 -no-window -no-audio -no-snapshot -gpu swiftshader_indirect -feature -Vulkan
```

Emulator verification does not replace the final Vivo V20 review, forced-termination tests, or backup/restore validation in later phases.

Connected target confirmed through ADB: Vivo V20 (V2025), Android 13 / API 33, arm64-v8a. The task-started emulator was stopped to free host memory; the physical phone is now the intended device-test target.

## Completed phone verification

The ordinary app APK built successfully and is installed on the Vivo V20. The standalone opening setup / database-reopen test passed, with evidence in docs/verification/phase1-vivo-v20.json and docs/previews. The normal app was restored afterward without clearing data.

The Vivo masks VM-service URLs in logcat. Standard flutter test therefore stalled at URL discovery. For this device build the integration_test/foundation_test.dart entry point with STANDALONE_DEVICE_TEST=true and CAPTURE_PREVIEWS=true, preserve it as output/android/smart-khata-phase1-device-test.apk, then run scripts/run-phase1-device-test.ps1 -DeviceId <adb-device-id>. This uses a fresh isolated database, reads a timestamp-validated local JSON result, and restores the preserved ordinary preview in finally. A test failure is reported as a failure rather than silently accepted.
