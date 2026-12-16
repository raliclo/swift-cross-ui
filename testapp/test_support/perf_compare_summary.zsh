#!/usr/bin/env zsh
# The job-summary table of perf-compare.yml, from perf_compare_android.zsh's CSV.
#
#   zsh testapp/test_support/perf_compare_summary.zsh perf-compare.csv2 [BASE_NAME HEAD_NAME]
#
# Prints Markdown. Per app and metric: samples, base median, head median, and a
# bootstrap 95% interval of (head median - base median): 4000 resamples of each
# side with replacement, fixed seed, so the same CSV gives the same table. The
# change is reported only when the interval excludes zero; otherwise the row says
# the interval includes zero. Fewer than 5 samples on a side: no interval -- a 3-round
# run (49910643102) reported P132 frame p99 +47% between builds that differ only by
# measurement hooks; with 3 values a resampled median takes too few values to bound anything. Round-0
# values (APK bytes, Kotlin lines) are exact: their change is printed as is.
# The CSV is read through csv2's JSON output, never split on commas.
#
# perf-compare.yml 的 job summary 表格，來源是 perf_compare_android.zsh 的 CSV。輸出 Markdown。每支 app 每個指標：
# 樣本數、base 中位數、head 中位數，以及 (head 中位數 - base 中位數) 的 bootstrap 95% 區間：兩邊各有放回抽樣
# 4000 次，固定種子，所以同一份 CSV 得到同一張表。只有區間不含 0 時才回報變化，否則該列寫明區間含 0。任一邊
# 少於 5 個樣本時不算區間——一次 3 輪的 run(49910643102)在只差量測掛鉤的兩個建置之間回報 P132 幀 p99 +47%;
# 只有 3 個值時，重抽樣的中位數能取的值太少，界定不了任何東西。第 0 輪的值(APK 位元組數、Kotlin 行數)是精確值，變化照實列出。CSV 經 csv2 的 JSON
# 輸出讀取，絕不以逗號切割。

set -uo pipefail
csv="${1:?usage: perf_compare_summary.zsh perf-compare.csv2 [BASE_NAME HEAD_NAME]}"
base_name="${2:-base}" head_name="${3:-head}"
csv2 -r --json -i "$csv" | python3 -c '
import json, random, statistics, sys

base_name, head_name = sys.argv[1], sys.argv[2]
samples = {}
order = []
shas = {}
for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    obj = json.loads(line)
    f = obj.get("fields")
    if not f:
        continue
    key = (f["app"], f["metric"])
    if key not in samples:
        samples[key] = {"base": [], "head": [], "unit": f["unit"], "exact": f["round"] == "0"}
        order.append(key)
    samples[key][f["ref"]].append(float(f["value"]))
    shas[f["ref"]] = f["sha"]

def num(x):
    if x is None:
        return "n/a"
    if abs(x) >= 1000 or x == int(x):
        return "{:,.0f}".format(x) if abs(x) >= 1000 else "{:g}".format(x)
    return "{:.2f}".format(x)

def pct(change, base):
    return "" if not base else " ({:+.1f}%)".format(change / base * 100)

rng = random.Random(20261217)
def interval(a, b, n=4000):
    diffs = []
    for _ in range(n):
        ra = [a[rng.randrange(len(a))] for _ in a]
        rb = [b[rng.randrange(len(b))] for _ in b]
        diffs.append(statistics.median(rb) - statistics.median(ra))
    diffs.sort()
    return diffs[int(0.025 * n)], diffs[int(0.975 * n) - 1]

print("### Android perf compare: {} ({}) vs {} ({})".format(
    base_name, shas.get("base", "?")[:10], head_name, shas.get("head", "?")[:10]))
print()
print("Same job, same emulator, rounds interleaved (odd rounds base first, even rounds head first). "
      "A change is reported only when the bootstrap 95% interval of the median difference excludes zero.")
print()
print("| app | metric | n base/head | base median | head median | change (head - base) | 95% interval |")
print("|---|---|---|---|---|---|---|")
reported = 0
for key in order:
    s = samples[key]
    a, b, unit = s["base"], s["head"], s["unit"]
    app, metric = key
    name = "{} ({})".format(metric, unit)
    ma = statistics.median(a) if a else None
    mb = statistics.median(b) if b else None
    n = "{}/{}".format(len(a), len(b))
    if s["exact"]:
        if ma is None or mb is None:
            change = "n/a"
        else:
            change = num(mb - ma) + pct(mb - ma, ma)
            reported += mb != ma
        print("| {} | {} | {} | {} | {} | {} | exact |".format(app, name, n, num(ma), num(mb), change))
        continue
    if len(a) < 5 or len(b) < 5:
        print("| {} | {} | {} | {} | {} | too few samples | n/a |".format(app, name, n, num(ma), num(mb)))
        continue
    lo, hi = interval(a, b)
    if lo > 0 or hi < 0:
        change = "**{}{}**".format(num(mb - ma), pct(mb - ma, ma))
        reported += 1
    else:
        change = "none (interval includes 0)"
    print("| {} | {} | {} | {} | {} | {} | [{}, {}] |".format(app, name, n, num(ma), num(mb), change, num(lo), num(hi)))
print()
print("{} of {} rows report a change.".format(reported, len(order)))
' "$base_name" "$head_name"
