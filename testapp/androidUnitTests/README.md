# AndroidBackend JVM regression tests / JVM 回歸測試

These tests compile the production staged-save copy from
`Sources/AndroidBackend/Kotlin/StagedFileCopy.kt`. They use JDK 17 and the
existing Gradle wrapper; no Android SDK, emulator or Swift cross-compilation is needed.

測試直接編譯正式使用的代用存檔複製實作；只需 JDK 17 與既有 Gradle wrapper，不需要 Android SDK、
模擬器或 Swift 交叉編譯。

Run from the repository root / 從專案根目錄執行：

```sh
testapp/androidContainer/gradleProject/gradlew --project-dir testapp/androidUnitTests --no-daemon test
```

Set `JAVA_HOME` to JDK 17 if the shell does not already use it. On this Mac:
若 shell 尚未選用 JDK 17，設定 `JAVA_HOME`。此 Mac 的位置：

```sh
export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
```

The Android CI job runs these tests before its emulator sweep. Reports are in
`testapp/androidUnitTests/build/reports/tests/test/index.html`.

Coverage: equal-length saves with an identical modification timestamp; explicit
saves after an external document edit; retries after output/open failures; and
streaming large files in bounded chunks.

涵蓋相同長度與修改時間的連續存檔、外部修改後的明確存檔、開啟或寫入失敗後重試，以及固定大小分塊複製。
Android ContentResolver integration continues to be exercised by the P75 device app;
the JVM tests pin the byte-copy and deduplication logic.
Android ContentResolver 的整合仍由 P75 裝置測試 app 驗證；JVM 測試固定複製位元組與去重行為。
