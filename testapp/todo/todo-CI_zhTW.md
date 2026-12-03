# Android CI 現況與檢查

2026-12-04 依版本庫內設定更新；以下區分工作流程設定與實際執行結果。
依據：`.github/workflows/ci.yml`、`testapp/androidContainer/Bundler.android.toml`、
`testapp/compile.zsh` 與 `testapp/package_android.zsh`。

## 目前設定

| 項目 | 版本庫內設定 |
| --- | --- |
| Runner | Ubuntu 24.04、x86_64、KVM |
| Swift 與 Swift Android SDK | 同為 6.4.3 release |
| Swift Android target | x86_64-unknown-linux-android31 |
| Android NDK | 30.0.16248370 |
| JDK | Temurin 17 |
| App SDK level | minimum 31、target 35、compile 35 |
| CI emulator | API 34、google_apis、x86_64、Pixel 6 profile |
| 建置與打包 | compile.zsh + package_android.zsh，以 Gradle 打包已建好的 Swift product |
| Gradle | 8.13 wrapper；Kotlin 2.3.10；Android Gradle Plugin 8.13.0 |

Android job 會安裝 NDK 與配對的 Swift Android SDK、啟用 KVM、還原 Gradle 下載快取、
執行 JVM 回歸測試，再透過 `sweep_android.zsh` 建置、打包與重放測試 app。
模擬器使用軟體繪圖；sweep 失敗時仍會上傳診斷資料。快取鍵同時涵蓋 APK 與 JVM 測試專案的 Gradle 設定。

## 回歸檢查

- 代用存檔 JVM 測試直接編譯正式使用的 `StagedFileCopy.kt`，不需要 Android SDK 或模擬器。
  涵蓋相同長度與修改時間的連續存檔、外部修改後的明確存檔、開啟或寫入失敗後重試，以及固定大小分塊複製。
- 從專案根目錄執行：

  ```sh
  testapp/androidContainer/gradleProject/gradlew --project-dir testapp/androidUnitTests --no-daemon test
  ```

- 必要時將 `JAVA_HOME` 指向 JDK 17。2026-12-04 本機五項 JVM 測試全部通過。
  ContentResolver 的裝置整合仍由 P75 測試 app 驗證；JVM 通過不代表本次已執行模擬器。
- 新增的 CI 步驟需在推送後由遠端執行；單憑閱讀 workflow 不能宣稱遠端 job 已通過。

## 相依套件與 Examples

Android backend target 仍由 `SCUI_ANDROID` 選擇是否啟用。根套件的相依套件無條件宣告，
使根目錄的解析不隨 target 是否啟用而改變。已知的 `swift-java` fork 識別警告與舊 runner／工具鏈問題分開處理。

`Examples/` 是另一個套件，具有自己的 lockfile，不屬於此 workflow 的測試 app sweep。
該套件 resolve 後的 lockfile 差異應正常審查，不應自動丟棄。

## 已被取代的舊清單

舊文件中的 macos-15／Xcode 16.4 runner、開發快照 Android SDK、十一個 Swift Bundler examples、
ZIPFoundationModern 注入與 API 36 安裝檢查，描述的是先前工作流程，已不適用於目前 Android job。
目前 SDK level 由上方列出的測試 app 設定決定；此 job 不再建置 Swift Bundler 來打包這些 app。

本機工具安裝見 `testapp/install_tools_android.zsh`；JVM 測試說明見
`testapp/androidUnitTests/README.md`。
