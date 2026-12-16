#!/usr/bin/env zsh
# Builds one ref's APKs for perf-compare.yml, with that ref's own build scripts.
#
#   zsh testapp/test_support/perf_compare_build.zsh TREE OUT_DIR APP...
#
# TREE is a checkout of the ref (a git worktree); OUT_DIR receives <app>.apk per app,
# `sha` (TREE's HEAD) and `kotlin-lines` (every line of every .kt file under
# TREE/Sources/AndroidBackend/Kotlin, exact). Each app is built the way
# test_android.zsh builds it -- TREE/testapp/compile.zsh -android, then
# TREE/testapp/package_android.zsh -- in release, so a ref is measured with the
# scripts it shipped with. SCUI_DEBUG and SCUI_JNI_COUNT pass through from the
# environment. Exits 1 if any APK is missing: a comparison with one side absent
# measures nothing.
#
# 為 perf-compare.yml 以該 ref 自己的建置腳本建出它的 APK。TREE 是該 ref 的 checkout(git worktree);OUT_DIR 收到
# 每支 app 的 <app>.apk、`sha`(TREE 的 HEAD)與 `kotlin-lines`(TREE/Sources/AndroidBackend/Kotlin 下每個 .kt 檔的
# 總行數，精確值)。每支 app 的建法與 test_android.zsh 相同——先 TREE/testapp/compile.zsh -android,再
# TREE/testapp/package_android.zsh——release 組態，所以每個 ref 用它自己附帶的腳本量測。SCUI_DEBUG 與 SCUI_JNI_COUNT
# 由環境傳入。任何一個 APK 缺少就以 1 結束：少了一邊的比較什麼也沒量到。

set -uo pipefail
tree="${1:?usage: perf_compare_build.zsh TREE OUT_DIR APP...}"
out_dir="${2:?usage: perf_compare_build.zsh TREE OUT_DIR APP...}"
shift 2
tree="${tree:A}"
mkdir -p "$out_dir"
out_dir="${out_dir:A}"

git -C "$tree" rev-parse HEAD > "$out_dir/sha"
kotlin=("$tree"/Sources/AndroidBackend/Kotlin/**/*.kt(N))
if [ "${#kotlin}" -gt 0 ]; then
    cat "${kotlin[@]}" | wc -l | tr -d ' ' > "$out_dir/kotlin-lines"
else
    print 0 > "$out_dir/kotlin-lines"
fi
print "==> $(<"$out_dir/sha") in $tree: ${#kotlin} Kotlin files, $(<"$out_dir/kotlin-lines") lines"

missing=()
for app in "$@"; do
    print "==> Building $app"
    started=$SECONDS
    ( cd "$tree" && \
        ANDROID_SDK_ROOT="$ANDROID_HOME" ANDROID_NDK_ROOT="$ANDROID_NDK_HOME" \
        SWIFT_BIN="$(command -v swift)" BUILD_CONFIG=release SCUI_ANDROID=1 \
        zsh testapp/compile.zsh -android "$app" && \
        ANDROID_SDK_ROOT="$ANDROID_HOME" ANDROID_NDK_ROOT="$ANDROID_NDK_HOME" BUILD_CONFIG=release \
        zsh testapp/package_android.zsh "$app" "$out_dir/$app.apk" )
    if [ -f "$out_dir/$app.apk" ]; then
        print "==> $app: $(stat -c %s "$out_dir/$app.apk" 2>/dev/null || stat -f %z "$out_dir/$app.apk") bytes, $((SECONDS - started)) s"
    else
        print "==> $app: no APK after $((SECONDS - started)) s"
        missing+=("$app")
    fi
done
if [ "${#missing}" -gt 0 ]; then
    print -u2 "missing APKs: ${missing[*]}"
    exit 1
fi
exit 0
