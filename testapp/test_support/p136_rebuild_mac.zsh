#!/usr/bin/env zsh
# P136 across a rebuild, macOS: store with one build, read with a differently signed one.
#
#   zsh testapp/test_support/p136_rebuild_mac.zsh testapp/output/P136
#
# Copies the executable, runs it with `-p136 write`, re-signs the copy ad-hoc with the hardened
# runtime flag -- same identifier, new cdhash, which is what an ad-hoc rebuild is to the keychain --
# checks that the cdhash really changed, and runs `-p136 read-after-rebuild`. Exit 0 only when the
# second run logs "P136 REBUILD PASS". Each run has 20 s: a keychain prompt would block the app
# (measured 2026-12-19, before KeychainSecureStorageProvider turned prompts off), and that is a
# failure here, not a wait. The coordinator asked for this check on 2026-12-19.
#
# macOS 上跨越重建的 P136:用一個建置存入，用簽章不同的另一個讀取。複製執行檔、以 `-p136 write` 執行、把複本以帶 hardened
# runtime 旗標的 ad-hoc 簽章重新簽署(identifier 不變、cdhash 改變，在 keychain 眼中這就是一次 ad-hoc 重建)、確認 cdhash 真的變了，
# 再執行 `-p136 read-after-rebuild`。只有第二次記下「P136 REBUILD PASS」才以 0 結束。每次執行 20 秒：keychain 跳出詢問會卡住 app
# (2026-12-19 實測,KeychainSecureStorageProvider 關閉詢問之前),在這裡那算失敗而不是等待。
set -u
exe="${1:?usage: p136_rebuild_mac.zsh <P136 executable>}"
work="$(mktemp -d)"
events="$work/events"
mkdir -p "$events"
cp "$exe" "$work/P136"

# One run in a new process; prints its log. / 以新行程執行一次;印出它的 log。
run_p136() {
    local mode="$1" pid i
    : > "$events/p136-debug-events.log"
    SCUI_DEBUG_EVENTS_DIR="$events" "$work/P136" --debug -p136 "$mode" > "$work/$mode.out" 2>&1 &
    pid=$!
    for i in {1..40}; do
        grep -qE "P136 [A-Z]+ (PASS|FAIL)" "$events/p136-debug-events.log" 2>/dev/null && break
        sleep 0.5
    done
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    cat "$events/p136-debug-events.log"
}

run_p136 write | tee "$work/write.log"
if ! grep -q "P136 WRITE PASS" "$work/write.log"; then
    print -u2 "!! P136 write did not pass; nothing to read across a rebuild"
    exit 1
fi
before="$(codesign -dvvv "$work/P136" 2>&1 | grep "^CDHash=")"
codesign --force --sign - --options runtime "$work/P136"
after="$(codesign -dvvv "$work/P136" 2>&1 | grep "^CDHash=")"
print -r -- "==> re-signed: ${before:-no cdhash} -> ${after:-no cdhash}"
if [ -z "$after" ] || [ "$before" = "$after" ]; then
    print -u2 "!! re-signing did not change the cdhash; this would not be a rebuild"
    exit 1
fi
run_p136 read-after-rebuild | tee "$work/rebuild.log"
if grep -q "P136 REBUILD PASS" "$work/rebuild.log"; then
    print "==> P136 across a rebuild: PASS"
    exit 0
fi
print -u2 "!! P136 across a rebuild: no REBUILD PASS (a hang shows as no verdict at all)"
exit 1
