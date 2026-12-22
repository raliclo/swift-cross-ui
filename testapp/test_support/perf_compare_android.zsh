#!/usr/bin/env zsh
# Measures two builds of the same apps on one Android device, interleaved, for
# perf-compare.yml (testapp/plan/plan-android-jni.md, section 4).
#
#   zsh testapp/test_support/perf_compare_android.zsh OUT.csv2 ROUNDS BASE_DIR HEAD_DIR APP...
#
# BASE_DIR and HEAD_DIR are what perf_compare_build.zsh wrote: <app>.apk for each
# app, `sha` and `kotlin-lines`. Each round measures every app on both builds,
# base first in odd rounds and head first in even ones, so neither build always
# runs second. Per app, build and round:
#   install -> cold start (am start -W TotalTime; logcat `Displayed`; the app's own
#   `scui-perf` first-frame line, AndroidBackendShim/perf.c, when the build has it)
#   -> settle -> dumpsys meminfo PSS -> gfxinfo reset -> a scripted scroll (six
#   swipes) -> dumpsys gfxinfo framestats: frame time p50/p90/p99 from
#   FrameCompleted - IntendedVsync of the frames with Flags 0, jank % from the
#   summary -> JNI calls per frame when the build logs `scui-jni-count` (built with
#   SCUI_JNI_COUNT=1) -> uninstall.
# P132 also gets one launch per setting in P132_BENCH_SETTINGS with `-bench SPEC`,
# and the last `P132 BENCH` line after P132_BENCH_SECONDS.
# Exact values, once per build (round 0): APK bytes, Kotlin lines.
# Every sample is one record of OUT.csv2, written through csv2 (csv2_rows.zsh):
#   ref,sha,app,round,order,metric,value,unit
# A metric that could not be read is left out and said in the log, never written
# as 0. Exits 0 unless the device is missing or OUT cannot be written.
#
# 為 perf-compare.yml 在同一台 Android 裝置上交錯量測同一組 app 的兩個建置(plan-android-jni.md 第 4 節)。
# BASE_DIR 與 HEAD_DIR 是 perf_compare_build.zsh 的輸出：每支 app 的 <app>.apk、`sha` 與 `kotlin-lines`。每一輪
# 在兩個建置上量測每支 app,奇數輪 base 先、偶數輪 head 先，所以沒有哪個建置永遠排第二。每支 app、每個建置、
# 每一輪：安裝 -> 冷啟動(am start -W 的 TotalTime;logcat `Displayed`;建置中有的話，app 自己的 `scui-perf`
# 第一幀行，見 AndroidBackendShim/perf.c)-> 靜置 -> dumpsys meminfo PSS -> 重設 gfxinfo -> 腳本捲動(六次滑動)
# -> dumpsys gfxinfo framestats:Flags 為 0 的幀以 FrameCompleted - IntendedVsync 算 p50/p90/p99,jank % 取摘要
# -> 建置有記 `scui-jni-count`(以 SCUI_JNI_COUNT=1 建置)時算每幀 JNI 呼叫數 -> 解除安裝。P132 另外對
# P132_BENCH_SETTINGS 的每個設定以 `-bench SPEC` 啟動一次，取 P132_BENCH_SECONDS 秒後最後一行 `P132 BENCH`。
# 精確值，每個建置一次(第 0 輪):APK 位元組數、Kotlin 行數。每個樣本是 OUT.csv2 的一筆紀錄，經 csv2 寫入。
# 讀不到的指標不寫入、在 log 中說明，絕不寫成 0。

set -uo pipefail

script_path="${0:A}"
testapp="${script_path:h:h}"
source "$testapp/test_support/csv2_rows.zsh"

if [ "$#" -lt 5 ]; then
    sed -n '2,26p' "$script_path" | sed 's/^# \{0,1\}//'
    exit 64
fi
out="$1" rounds="$2" base_dir="$3" head_dir="$4"
shift 4
apps=("$@")
bench_settings=(${=P132_BENCH_SETTINGS:-plain:100:anim:420x760 hole:100:anim:420x760})
bench_seconds="${P132_BENCH_SECONDS:-12}"

android_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
adb="$(command -v adb || print -r -- "$android_root/platform-tools/adb")"
serial="${ANDROID_SERIAL:-$("$adb" devices | awk '/^emulator-[0-9]+[[:space:]]+device$/{print $1; exit}')}"
[ -n "$serial" ] || { print -u2 "no device in adb devices"; exit 69; }
export ANDROID_SERIAL="$serial"
a() { timeout 120 "$adb" -s "$serial" "$@"; }

csv2_new "$out" "ref,sha,app,round,order,metric,value,unit" \
    "參照,提交,應用程式,輪次,順序,指標,值,單位" || exit 73

typeset -A sha_of dir_of
dir_of=(base "$base_dir" head "$head_dir")
sha_of=(base "$(<"$base_dir/sha")" head "$(<"$head_dir/sha")")

# One sample; an empty or non-numeric value is logged and dropped.
# 一個樣本；空值或非數值記進 log 後丟棄。
sample() {
    local ref="$1" app="$2" round="$3" order="$4" metric="$5" value="$6" unit="$7"
    if [[ "$value" != (-|)<->(.<->|) ]]; then
        print "    $ref $app round $round: $metric not read${value:+ ($value)}"
        return 0
    fi
    csv2_append "$out" "$ref" "${sha_of[$ref]}" "$app" "$round" "$order" "$metric" "$value" "$unit" >/dev/null
}

# Exact values first. / 先寫精確值。
for ref in base head; do
    sample "$ref" all 0 0 kotlin_lines "$(<"${dir_of[$ref]}/kotlin-lines")" lines
    for app in $apps; do
        apk="${dir_of[$ref]}/$app.apk"
        sample "$ref" "$app" 0 0 apk_bytes "$([ -f "$apk" ] && stat -c %s "$apk" 2>/dev/null || stat -f %z "$apk" 2>/dev/null)" bytes
    done
done

# The last value of KEY=NUMBER in a logcat tag's lines. / logcat 某標籤各行中最後一個 KEY=數字。
last_logged() {
    local tag="$1" key="$2"
    a logcat -d -s "$tag:I" 2>/dev/null | grep -ao "$key=[0-9]*" | tail -1 | sed "s/^$key=//"
}

gfx_parse() {
    python3 -c '
import math, sys
text = sys.stdin.read()
frames = jank = None
durations = []
worst = (0, {})
header = None
for line in text.splitlines():
    s = line.strip()
    if s.startswith("Total frames rendered:"):
        frames = int(s.split(":")[1].split()[0])
    elif s.startswith("Janky frames:") and "(" in s:
        jank = float(s.split("(")[1].split("%")[0])
    elif s.startswith("Flags,"):
        header = s.rstrip(",").split(",")
    elif header and s and s[0].isdigit() and "," in s:
        row = s.rstrip(",").split(",")
        if len(row) < len(header):
            continue
        rec = dict(zip(header, row))
        try:
            if int(rec["Flags"]) != 0:
                continue
            d = int(rec["FrameCompleted"]) - int(rec["IntendedVsync"])
        except (KeyError, ValueError):
            continue
        if d > 0:
            durations.append(d / 1e6)
            if d > worst[0]:
                worst = (d, rec)
def pct(p):
    if not durations:
        return ""
    v = sorted(durations)
    k = max(0, min(len(v) - 1, math.ceil(p / 100 * len(v)) - 1))
    return "%.3f" % v[k]
print("frames=%s jank_pct=%s p50=%s p90=%s p99=%s sampled=%d" % (
    "" if frames is None else frames, "" if jank is None else "%.2f" % jank,
    pct(50), pct(90), pct(99), len(durations)))
# The slowest frame, phase by phase, in ms from its vsync: which side it waited on.
# 最慢的一幀，各階段距其 vsync 的毫秒數：看它在等哪一邊。
if worst[1]:
    start = int(worst[1]["IntendedVsync"])
    keys = ["HandleInputStart", "AnimationStart", "PerformTraversalsStart", "DrawStart", "SyncStart", "IssueDrawCommandsStart", "SwapBuffers", "FrameCompleted"]
    print("worst " + " ".join("%s=%.0f" % (k, (int(worst[1][k]) - start) / 1e6) for k in keys if k in worst[1]))
'
}

# KEY=VALUE out of a line, by expansion rather than sed: KEY can hold a slash (ticks/s),
# which as a sed delimiter dropped every P132 ticks/s sample (run 49910643102).
# 以展開而非 sed 從一行取出 KEY=VALUE:KEY 可能含斜線(ticks/s),當成 sed 分隔符時每個 P132 ticks/s 樣本都被丟掉(run 49910643102)。
field() {
    [[ " $1" == *" $2="* ]] || return 0
    local rest="${1#*$2=}"
    print -r -- "${rest%% *}"
}

measure() {
    local ref="$1" app="$2" round="$3" order="$4"
    local apk="${dir_of[$ref]}/$app.apk" pkg="dev.swiftcrossui.testapp.${${app//-/}:l}"
    local start_out total displayed perf pss before_calls before_lookups after_calls after_lookups gfx frames
    print "==> round $round: $app on $ref (${sha_of[$ref]:0:8})"
    [ -f "$apk" ] || { print "    no APK at $apk"; return 0; }
    a uninstall "$pkg" >/dev/null 2>&1
    if ! a install "$apk" >/dev/null 2>&1; then
        print "    install failed"
        return 0
    fi
    a shell input keyevent KEYCODE_HOME >/dev/null 2>&1
    sleep 2
    a logcat -c >/dev/null 2>&1
    start_out="$(a shell am start -W -n "$pkg/dev.swiftcrossui.testapp.MainActivity" 2>&1 | tr -d '\r')"
    total="$(print -r -- "$start_out" | sed -n 's/^TotalTime: *//p' | head -1)"
    sample "$ref" "$app" "$round" "$order" am_start_total_ms "$total" ms
    # Every launch is left alone for the same time, then the app's own first-frame line is read if the
    # build has perf.c. Until 2026-12-22 a build with it was measured about 4 s after its launch and one
    # without it 18 s after, which run 50221475382 did to its two refs, so they were not comparable.
    # 每次啟動都靜置同樣久，之後若建置有 perf.c 再讀 app 自己的第一幀行。2026-12-22 之前，有它的建置在啟動約 4 秒後量測，沒有的
    # 在 18 秒後;run 50221475382 的兩個 ref 正是如此，因此無法互相比較。
    sleep "${PERF_SETTLE_SECONDS:-18}"
    displayed="$(a logcat -d 2>/dev/null | grep -a "Displayed $pkg/" | head -1 \
        | grep -oE '\+([0-9]+s)?[0-9]+ms' | sed -E 's/^\+//; s/^([0-9]+)s([0-9]+)ms$/\1 \2/; s/^([0-9]+)ms$/0 \1/' \
        | awk '{print $1 * 1000 + $2}')"
    sample "$ref" "$app" "$round" "$order" displayed_ms "$displayed" ms
    perf="$(a logcat -d -s scui-perf:I 2>/dev/null | grep -a 'first-frame ms=' | head -1)"
    if [ -n "$perf" ]; then
        sample "$ref" "$app" "$round" "$order" app_first_frame_ms "$(field "$perf" 'first-frame ms')" ms
        sample "$ref" "$app" "$round" "$order" app_entrypoint_return_ms "$(field "$perf" 'entrypoint-return ms')" ms
    fi
    pss="$(a shell dumpsys meminfo "$pkg" 2>/dev/null | tr -d '\r' | sed -nE 's/.*TOTAL PSS: *([0-9]+).*/\1/p' | head -1)"
    [ -n "$pss" ] || pss="$(a shell dumpsys meminfo "$pkg" 2>/dev/null | tr -d '\r' | sed -nE 's/^ *TOTAL +([0-9]+).*/\1/p' | head -1)"
    sample "$ref" "$app" "$round" "$order" pss_kb "$pss" KB
    sleep 1.2  # perf.c logs the JNI totals once a second / perf.c 每秒記一次 JNI 累計值
    before_calls="$(last_logged scui-jni-count calls)"
    before_lookups="$(last_logged scui-jni-count lookups)"
    a shell dumpsys gfxinfo "$pkg" reset >/dev/null 2>&1
    repeat 3; do
        a shell input swipe 540 1800 540 700 250 >/dev/null 2>&1
        sleep 0.4
    done
    repeat 3; do
        a shell input swipe 540 700 540 1800 250 >/dev/null 2>&1
        sleep 0.4
    done
    sleep 1.5
    gfx="$(a shell dumpsys gfxinfo "$pkg" framestats 2>/dev/null | tr -d '\r' | gfx_parse)"
    after_calls="$(last_logged scui-jni-count calls)"
    after_lookups="$(last_logged scui-jni-count lookups)"
    frames="$(field "$gfx" frames)"
    print "    gfx: $gfx"
    sample "$ref" "$app" "$round" "$order" scroll_frames "$frames" frames
    sample "$ref" "$app" "$round" "$order" jank_pct "$(field "$gfx" jank_pct)" %
    sample "$ref" "$app" "$round" "$order" frame_p50_ms "$(field "$gfx" p50)" ms
    sample "$ref" "$app" "$round" "$order" frame_p90_ms "$(field "$gfx" p90)" ms
    sample "$ref" "$app" "$round" "$order" frame_p99_ms "$(field "$gfx" p99)" ms
    if [ -n "$before_calls" ] && [ -n "$after_calls" ]; then
        sample "$ref" "$app" "$round" "$order" jni_calls_scroll "$((after_calls - before_calls))" calls
        sample "$ref" "$app" "$round" "$order" jni_lookups_scroll "$((after_lookups - before_lookups))" calls
        if [[ "$frames" == <-> ]] && [ "$frames" -gt 0 ]; then
            sample "$ref" "$app" "$round" "$order" jni_calls_per_frame \
                "$(awk -v c="$((after_calls - before_calls))" -v f="$frames" 'BEGIN{printf "%.2f", c / f}')" calls
        fi
    fi
    a shell am force-stop "$pkg" >/dev/null 2>&1

    if [ "$app" = P132 ]; then
        local spec line
        for spec in $bench_settings; do
            a logcat -c >/dev/null 2>&1
            a shell am start -W -n "$pkg/dev.swiftcrossui.testapp.MainActivity" \
                --es scui_args "'--debug -bench $spec'" >/dev/null 2>&1
            sleep "$bench_seconds"
            line="$(a logcat -d 2>/dev/null | grep -a 'P132 BENCH' | tail -1 | sed -E 's/^.*(P132 BENCH)/\1/' | tr -d '\r')"
            print "    bench $spec: ${line:-nothing logged in ${bench_seconds}s}"
            sample "$ref" "$app" "$round" "$order" "p132 $spec ticks/s" "$(field "$line" 'ticks/s')" "ticks/s"
            sample "$ref" "$app" "$round" "$order" "p132 $spec cpu%" "$(field "$line" 'cpu%')" %
            sample "$ref" "$app" "$round" "$order" "p132 $spec memMB" "$(field "$line" memMB)" MB
            a shell am force-stop "$pkg" >/dev/null 2>&1
        done
    fi
    a uninstall "$pkg" >/dev/null 2>&1
}

for round in {1..$rounds}; do
    if (( round % 2 )); then order=(base head); else order=(head base); fi
    for app in $apps; do
        measure "${order[1]}" "$app" "$round" 1
        measure "${order[2]}" "$app" "$round" 2
    done
done
print "==> $(csv2 -r --json -i "$out" | grep -c '"record":') samples in $out"
exit 0
