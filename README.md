# Patrol on TestMu AI real devices (Android + iOS)

A small Flutter app ("Proverbial") with [Patrol](https://patrol.leancode.co) tests,
and two scripts that build the app, upload it and run the tests on TestMu AI
(formerly LambdaTest) real devices through the REST API.

- Android runs through the **Espresso** API.
- iOS runs through the **XCUITest** API.

Tested with Patrol 4.12.0, patrol_cli 4.10.0 and Flutter 3.50.2.

## What's supported

| | Android | iOS |
|---|---|---|
| Run Patrol tests on real devices (API) | ✅ | ✅ needs `emit_test_manifest: true` |
| One result per Dart test | ✅ | ✅ each test runs as its own session |
| Run a subset of tests | ✅ `--target` at build time | ✅ `--target` at build time |
| Several devices in one build | ✅ list them in `LT_ANDROID_DEVICES` | ✅ list them in `LT_IOS_DEVICES` |
| Video and device logs | ✅ | ✅ |
| Network logs / throttling | ✅ `LT_NETWORK` | ✅ `LT_NETWORK`, `LT_NETWORK_PROFILE` |
| File upload into the gallery (`uploadMedia`) | ✅ | not verified yet |
| Installing extra apps in the same session (`otherApps`) | ❌ not available for Espresso / XCUITest | ❌ |

## How it works

Patrol builds two binaries per platform: your **app** and a **test runner**.
TestMu AI runs them the same way it runs native Espresso and XCUITest tests.

```
                 patrol build                 upload (uploadFramework)            start build
Dart tests  ─────────────────────►  app + test runner  ─────────────────►  lt://APP...  ─────────────►  real devices
patrol_test/                        (APK or IPA)          manual-api.lambdatest.com       mobile-api.lambdatest.com
                                                                                          /framework/v1/{espresso|xcui}/build
```

**Android:**
- The test APK uses `LambdaTestPatrolJUnitRunner`, which ships with Patrol. It
  lets the test talk to the app on TestMu AI devices, and also works locally.
- `MainActivityTest` is one JUnit class that runs every Dart test. Each Dart
  test still shows up as its own result row (`runDartTest[<file> <test name>]`).

**iOS:**
- With `emit_test_manifest: true`, `patrol build ios` generates
  `PatrolGeneratedTests.inc`, which turns each Dart test into a normal XCTest
  method (`PatrolGeneratedTests_<file>/test_<name>`).
- The script copies this file inside `RunnerUITests.xctest`. TestMu AI reads it
  and runs every Dart test as its own session.
- **Without this file the whole suite runs as one session**, which can time
  out with no results. Keep `emit_test_manifest: true`.

## Prerequisites

- Flutter, plus Patrol CLI: `dart pub global activate patrol_cli`
- `jq`, `curl`, `zip`
- **Android:** Android SDK (build-tools are used to slim the APK)
- **iOS:** a Mac with Xcode, CocoaPods and an Apple development signing setup
  (TestMu AI re-signs the IPAs, but Xcode must be able to build for a real device)
- TestMu AI username and access key: https://accounts.lambdatest.com/security

```bash
cp .env.example .env      # fill in LT_USERNAME / LT_ACCESS_KEY
flutter pub get
```

## Run on Android

```bash
./scripts/lt_android.sh                                   # all tests
./scripts/lt_android.sh --target patrol_test/home_test.dart
LT_ANDROID_DEVICES='["Galaxy S24.*","Pixel 8.*"]' ./scripts/lt_android.sh
```

The script:
1. Runs `patrol build android --debug --no-emit-test-manifest` (see notes below).
2. Keeps only the `arm64-v8a` libraries and re-signs the app APK. This makes
   the upload smaller (about 157 MB → 89 MB).
3. Uploads both APKs with `type=espresso-android`.
4. Starts the build with `POST /framework/v1/espresso/build` and prints the build ID.

**File upload test (`patrol_test/file_upload_test.dart`)**

Upload an image once, then pass its media ID:

```bash
curl -u "$LT_USERNAME:$LT_ACCESS_KEY" -X POST \
  https://mobile-mgm.lambdatest.com/mfs/v1.0/media/upload \
  -F media_file=@test_assets/lt_upload_sample.png -F type=image           # -> lt://MEDIA...

LT_UPLOAD_MEDIA='["lt://MEDIA..."]' ./scripts/lt_android.sh --target patrol_test/file_upload_test.dart
```

The image lands in the device gallery before the test starts. The test then
picks it through the Android Photo Picker.

## Run on iOS

```bash
./scripts/lt_ios.sh                                       # all tests
./scripts/lt_ios.sh --target patrol_test/home_test.dart
LT_IOS_DEVICES='["iPhone 15.*","iPhone 16.*"]' ./scripts/lt_ios.sh
```

The script:
1. Runs `patrol build ios --release`. Building fails early if
   `PatrolGeneratedTests.inc` is missing.
2. Packages `lt/app.ipa` (Runner.app) and `lt/tests.ipa`
   (RunnerUITests-Runner.app, with the `.inc` inside `RunnerUITests.xctest`).
3. Uploads both IPAs with `type=xcuit-ios`.
4. Starts the build with `POST /framework/v1/xcui/build`, setting
   `only-testing` to the generated classes, and prints the build ID.

## API calls (if you'd rather not use the scripts)

```bash
# Upload (repeat for the test APK / IPA)
curl -u "$LT_USERNAME:$LT_ACCESS_KEY" -X POST \
  https://manual-api.lambdatest.com/app/uploadFramework \
  -F appFile=@app.apk -F type=espresso-android            # iOS: type=xcuit-ios

# Android
curl -u "$LT_USERNAME:$LT_ACCESS_KEY" -H "Content-Type: application/json" -X POST \
  https://mobile-api.lambdatest.com/framework/v1/espresso/build -d '{
    "app": "lt://APP...", "testSuite": "lt://APP...",
    "device": ["Galaxy S21 5G-12"], "build": "Patrol Android",
    "video": true, "deviceLog": true }'

# iOS
curl -u "$LT_USERNAME:$LT_ACCESS_KEY" -H "Content-Type: application/json" -X POST \
  https://mobile-api.lambdatest.com/framework/v1/xcui/build -d '{
    "app": "lt://APP...", "testSuite": "lt://APP...",
    "device": ["iPhone 16 Pro-18"], "build": "Patrol iOS",
    "only-testing": ["PatrolGeneratedTests_home_test", "PatrolGeneratedTests_navigation_test"],
    "video": true, "devicelog": true }'
```

Results: https://appautomation.lambdatest.com/build

## Adding this to your own app

1. Add `patrol` as a dev dependency and set up the `patrol:` block in
   `pubspec.yaml` (`app_name`, `test_directory`, `emit_test_manifest: true`,
   `android.package_name`, `ios.bundle_id`).
2. **Android:**
   - Set `testInstrumentationRunner = "pl.leancode.patrol.LambdaTestPatrolJUnitRunner"`
     in `android/app/build.gradle.kts`.
   - Add `MainActivityTest.java` under `android/app/src/androidTest/` (copy it
     from this repo and change the package).
3. **iOS:**
   - Add a `RunnerUITests` UI-testing target. `scripts/ios_add_runneruitests_target.rb`
     does it, or follow Patrol's iOS setup docs.
   - In the Podfile, add `target 'RunnerUITests' do inherit! :complete end`.
   - Use the `RunnerUITests.m` from this repo: `PATROL_INTEGRATION_TEST_IOS_RUNNER_STATIC_BASE`
     + `#include "PatrolGeneratedTests.inc"`.
4. Copy `scripts/lt_android.sh` and `scripts/lt_ios.sh`.

## Notes and gotchas

**Android:**
- Build **debug**. `patrol build android --release` currently fails
  (`package pl.leancode.patrol does not exist`).
- Build with `--no-emit-test-manifest`. With the manifest on, the tests can run twice.

**iOS:**
- `ios/RunnerUITests/PatrolGeneratedTests.inc` is generated by `patrol build ios`.
  Run a Patrol build once before opening the project in Xcode.

**Both:**
- Right after an upload, the start-build API can reply "please wait a few
  seconds". Both scripts retry automatically.

## Project layout

```
lib/main.dart                       sample app (every widget has a Key)
patrol_test/                        Patrol tests
android/app/src/androidTest/...     MainActivityTest (Patrol JUnit host)
ios/RunnerUITests/RunnerUITests.m   Patrol XCTest host (build-time discovery)
scripts/lt_android.sh               build + upload + run on Android
scripts/lt_ios.sh                   build + upload + run on iOS
.github/workflows/lambdatest.yml    same scripts in GitHub Actions
```

## Links

- Patrol + TestMu AI: https://patrol.leancode.co/documentation/integrations/testmu-ai
- Espresso on TestMu AI: https://www.testmuai.com/support/docs/getting-started-with-espresso-testing/
- XCUITest on TestMu AI: https://www.testmuai.com/support/docs/getting-started-with-xcuitest/
