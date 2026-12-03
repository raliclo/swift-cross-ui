# Android CI status and checks

Updated 2026-12-04 from the tracked configuration, not from an assumed CI result.
Source of truth: `.github/workflows/ci.yml`, `testapp/androidContainer/Bundler.android.toml`,
`testapp/compile.zsh` and `testapp/package_android.zsh`.

## Current configuration

| Setting | Tracked value |
| --- | --- |
| Runner | Ubuntu 24.04, x86_64, KVM |
| Swift and Swift Android SDK | 6.4.3 release, matching versions |
| Swift Android target | x86_64-unknown-linux-android31 |
| Android NDK | 30.0.16248370 |
| JDK | Temurin 17 |
| App SDK levels | minimum 31, target 35, compile 35 |
| CI emulator | API 34, google_apis, x86_64, Pixel 6 profile |
| Build/package path | compile.zsh + package_android.zsh; existing Swift products are packaged with Gradle |
| Gradle | 8.13 wrapper; Kotlin 2.3.10; Android Gradle Plugin 8.13.0 |

The Android job installs its NDK and matching Swift Android SDK, enables KVM,
restores Gradle downloads, runs JVM regression tests, then builds/packages/replays
the apps with `sweep_android.zsh`. Its emulator uses software graphics. A failed
sweep still uploads diagnostics. The cache key covers both the APK project and
the JVM test project's Gradle configuration.

## Regression checks

- Staged-save JVM tests compile the production `StagedFileCopy.kt`, with no
  Android SDK or emulator. They cover equal-length saves at an identical
  modification time, explicit saves after an external edit, failed writes or
  missing output streams followed by retries, and bounded-chunk copying.
- Command from the repository root:

  ```sh
  testapp/androidContainer/gradleProject/gradlew --project-dir testapp/androidUnitTests --no-daemon test
  ```

- Set `JAVA_HOME` to JDK 17 when needed. Local results on 2026-12-04:
  all five JVM tests passed. Device ContentResolver integration remains covered
  by the P75 test app; these JVM results do not claim an emulator run.
- The new CI step must run after this change is pushed. Merely reading the
  workflow does not establish that the remote job passed.

## Dependency and example-package notes

Android backend targets remain opt-in through `SCUI_ANDROID`. Root package
dependencies are declared unconditionally, keeping root resolution independent
of whether those targets are enabled. The known `swift-java` fork-identity
warnings are separate from the old runner/toolchain concerns.

`Examples/` is a separate package with its own lockfile and is outside this
workflow's test-app sweep. Review any lockfile changes in that package normally;
do not discard them automatically after a resolve.

## Superseded checklist

The old macos-15/Xcode 16.4 runner, development-snapshot Android SDK, eleven
Swift Bundler examples, ZIPFoundationModern injection, and API 36 installation
checklist described an earlier workflow. They no longer describe this Android
job. Current SDK levels come from the tracked test-app configuration above;
the job no longer builds Swift Bundler to package these apps.

See `testapp/install_tools_android.zsh` for local tool installation and
`testapp/androidUnitTests/README.md` for JVM test instructions.
