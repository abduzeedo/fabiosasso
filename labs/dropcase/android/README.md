# Dropcase for Android

Open this folder in Android Studio. Install Android SDK 37 and NDK
27.2.12479018 in SDK Manager. The minimum supported device is Android 11
(API 30) with Vulkan 1.0 and a 64-bit ARM or x86 processor.

With JAVA_HOME set to Android Studio's JDK and ANDROID_HOME set to the SDK,
run the following commands from this directory.

```sh
./gradlew :app:testDebugUnitTest :app:assembleDebug
./gradlew :app:installDebug
```

The local debug APK is in `app/build/outputs/apk/debug/app-debug.apk`.
The Android build uses Kotlin, the Android framework, SoundPool and the NDK.
Gradle compiles the C++17 renderer with ndk-build and the GLSL shaders with
glslc. All game resources are bundled for offline use.

## Code and assets

- Round.kt handles deals, the dictionary, the six-column board, optimal word
  selection, scoring and gravity. Play.kt advances time in seconds and emits
  poses and audio cues. Compare with ios/Sources/Rules.swift and Play.swift.
- Scene.kt converts poses to the same point-based layout as iOS. Each draw
  record has 16 floats of Vulkan push constants plus the mesh index offset
  and count. Keep these fields aligned with Renderer.cpp and both shaders.
- Vulkan.kt submits frames to a dedicated worker. The Android TextureView
  composites transparent Vulkan output above the native controls and board.
  Board.kt paints the registration marks, guide, match lines and sparks.
- Gradle reads the shared meshes, materials and word lists from
  ../ios/Resources and the cues and definitions from ../assets. Regenerate
  artwork with `node ../ios/Tools/export-gloss.mjs` after changing the
  shared poster geometry. The exporter requires Python 3 with Pillow.
- The native app has its own preference store. Existing WebView data is
  not imported.

## Device checks

Start a round and switch styles from Pause. Play the first three unflipped letters
in columns three, four and five. They should clear for 5,100 points including
the empty-board bonus. Check the score impact, flip a piece and drop it.
Switch styles again from Pause, background the app and resume it. Verify the placed
letter is still there. Search for LUST under Pause → Dictionary.

Use a physical Vulkan phone for frame pacing, thermal, sound and haptic
checks. The emulator may use a software Vulkan driver.

## Release checks

Run `./gradlew :app:testDebugUnitTest :app:lintRelease :app:bundleRelease` before signing. The unsigned local bundle is at `app/build/outputs/bundle/release/app-release.aab`. The Play Games option is shown only when both Gradle properties in `../supabase/README.md` are configured. Guests can use Rankings without Play Games.

Verify the shared offline policy at Rankings → Privacy and Words → Sources → Privacy. Both use `../ios/Resources/dropcase-privacy.txt`. Check the alias shown after posting with a test profile. Confirm Delete scores returns a successful response with `X-Dropcase-Deleted: 1` and removes only that profile’s entries. Use an isolated test identity.

On a foldable, close and reopen with a letter placed, then check Pause and Resume. On a tablet, rotate during a round and check the active column, score and Next preview. On a short split-screen window, check menu scrolling, Help, the on-screen keyboard and drop gestures.
