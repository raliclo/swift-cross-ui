#!/usr/bin/env zsh
# The job-summary table of perf-compare.yml, from perf_compare_android.zsh's CSV.
#
#   zsh testapp/test_support/perf_compare_summary.zsh perf-compare.csv2 [BASE_NAME HEAD_NAME]
#
# Prints Markdown. Per app and metric: samples, base median, head median, the
# bootstrap 95% interval of (head median - base median) (4000 resamples of each
# side with replacement, fixed seed) and the exact two-sided Wilcoxon rank-sum p
# value (midranks for ties), so the same CSV gives the same table.
# About 45 rows are tested per run, so at 95% about 2 would be flagged by chance
# alone; the first develop-vs-Android-JNI baseline (49910635821) flagged 1 such row.
# A change is therefore reported only when its Holm-Bonferroni adjusted p is below
# 0.05 across every tested row of the run (family-wise error 5%). The p is exact,
# not bootstrapped: at 10 samples a side a bootstrap p of medians bottoms out near
# 0.003, which times 46 rows never passes (measured on 49923640278 with +60% injected
# into P2 displayed_ms: Holm p 0.13); the rank-sum p goes down to 1e-5.
# Fewer than 5 samples on a side: no interval and not tested -- a 3-round run
# (49910643102) reported P132 frame p99 +47% between builds that differ only by
# measurement hooks; with 3 values a resampled median takes too few values to bound
# anything. Round-0 values (APK bytes, Kotlin lines) are exact: their change is
# printed as is and takes no part in the correction.
# The CSV is read through csv2's JSON output, never split on commas.
#
# perf-compare.yml 的 job summary 表格，來源是 perf_compare_android.zsh 的 CSV。輸出 Markdown。每支 app 每個指標：
# 樣本數、base 中位數、head 中位數、(head 中位數 - base 中位數) 的 bootstrap 95% 區間(兩邊各有放回抽樣 4000 次，
# 固定種子)與精確的雙尾 Wilcoxon 秩和 p 值(同分取平均秩),所以同一份 CSV 得到同一張表。
# 每次 run 約檢定 45 列，在 95% 下光靠機率就會有約 2 列被標出;第一次 develop 對 Android-JNI 的基準
# (49910635821)就標出 1 列。因此只有在該 run 所有受檢列上做 Holm-Bonferroni 校正後 p 仍低於 0.05 時才回報變化
# (整體誤判率 5%)。p 是精確值而非 bootstrap:每邊 10 個樣本時，中位數的 bootstrap p 最低約 0.003,乘上 46 列永遠過不了
# (在 49923640278 的 P2 displayed_ms 注入 +60% 實測:Holm p 0.13);秩和 p 可低到 1e-5。
# 任一邊少於 5 個樣本時不算區間、也不受檢——一次 3 輪的 run(49910643102)在只差量測掛鉤的兩個建置之間回報
# P132 幀 p99 +47%;只有 3 個值時，重抽樣的中位數能取的值太少，界定不了任何東西。第 0 輪的值(APK 位元組數、
# Kotlin 行數)是精確值，變化照實列出，不參與校正。CSV 經 csv2 的 JSON 輸出讀取，絕不以逗號切割。

set -uo pipefail
csv="${1:?usage: perf_compare_summary.zsh perf-compare.csv2 [BASE_NAME HEAD_NAME]}"
base_name="${2:-base}" head_name="${3:-head}"
csv2 -r --json -i "$csv" | python3 -c '
import json, math, random, statistics, sys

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

ALPHA = 0.05
RESAMPLES = 4000
rng = random.Random(20261217)
def interval(a, b, n=RESAMPLES):
    diffs = []
    for _ in range(n):
        ra = [a[rng.randrange(len(a))] for _ in a]
        rb = [b[rng.randrange(len(b))] for _ in b]
        diffs.append(statistics.median(rb) - statistics.median(ra))
    diffs.sort()
    return diffs[int(0.025 * n)], diffs[int(0.975 * n) - 1]

# Exact two-sided Wilcoxon rank-sum test. Ranks are doubled midranks, so ties stay
# integers; ways[c][s] counts the subsets of c ranks whose doubled sum is s.
# 精確的雙尾 Wilcoxon 秩和檢定。秩用加倍的平均秩，同分時仍是整數;ways[c][s] 是 c 個秩加倍總和為 s 的子集數。
def rank_sum_p(a, b):
    values = sorted(a + b)
    rank2 = {}
    i = 0
    while i < len(values):
        j = i
        while j < len(values) and values[j] == values[i]:
            j += 1
        rank2[values[i]] = i + j + 1
        i = j
    ranks = [rank2[v] for v in a + b]
    n, k, total = len(ranks), len(b), sum(ranks)
    ways = [[0] * (total + 1) for _ in range(k + 1)]
    ways[0][0] = 1
    for r in ranks:
        for c in range(k, 0, -1):
            row, prev = ways[c], ways[c - 1]
            for s in range(total, r - 1, -1):
                if prev[s - r]:
                    row[s] += prev[s - r]
    mean = k * total / n
    deviation = abs(sum(rank2[v] for v in b) - mean)
    extreme = sum(w for s, w in enumerate(ways[k]) if w and abs(s - mean) >= deviation - 1e-9)
    return min(1.0, extreme / math.comb(n, k))

stats = {}
for key in order:
    s = samples[key]
    a, b = s["base"], s["head"]
    if not s["exact"] and len(a) >= 5 and len(b) >= 5:
        stats[key] = interval(a, b) + (rank_sum_p(a, b),)

# Holm-Bonferroni over every tested row: sort p ascending, scale the i-th (from 0) by
# (m - i), keep the running maximum so adjusted p never decreases, cap at 1.
# 對所有受檢列做 Holm-Bonferroni:p 由小到大排序，第 i 個(由 0 起)乘以 (m - i),取累計最大值使校正後 p 不遞減，上限 1。
tested = sorted(stats, key=lambda k: stats[k][2])
m = len(tested)
adjusted = {}
running = 0.0
for i, key in enumerate(tested):
    running = max(running, min(1.0, (m - i) * stats[key][2]))
    adjusted[key] = running

def pfmt(p):
    return "<0.0001" if p < 0.0001 else "{:.4f}".format(p)

print("### Android perf compare: {} ({}) vs {} ({})".format(
    base_name, shas.get("base", "?")[:10], head_name, shas.get("head", "?")[:10]))
print()
print("Same job, same emulator, rounds interleaved (odd rounds base first, even rounds head first). "
      "A change is reported only when its Holm-Bonferroni adjusted rank-sum p is below {} "
      "across the {} tested rows (family-wise error {:.0%}).".format(ALPHA, m, ALPHA))
print()
print("| app | metric | n base/head | base median | head median | change (head - base) | 95% interval | p | Holm p |")
print("|---|---|---|---|---|---|---|---|---|")
reported = 0
unadjusted = 0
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
        print("| {} | {} | {} | {} | {} | {} | exact | | |".format(app, name, n, num(ma), num(mb), change))
        continue
    if key not in stats:
        print("| {} | {} | {} | {} | {} | too few samples | n/a | | |".format(app, name, n, num(ma), num(mb)))
        continue
    lo, hi, p = stats[key]
    unadjusted += p < ALPHA
    if adjusted[key] < ALPHA:
        change = "**{}{}**".format(num(mb - ma), pct(mb - ma, ma))
        reported += 1
    elif p < ALPHA:
        change = "none after correction ({}{})".format(num(mb - ma), pct(mb - ma, ma))
    else:
        change = "none (interval includes 0)" if lo <= 0 <= hi else "none ({}{})".format(num(mb - ma), pct(mb - ma, ma))
    print("| {} | {} | {} | {} | {} | {} | [{}, {}] | {} | {} |".format(
        app, name, n, num(ma), num(mb), change, num(lo), num(hi), pfmt(p), pfmt(adjusted[key])))
print()
print("{} of {} rows report a change; {} tested rows had p < {} before correction.".format(
    reported, len(order), unadjusted, ALPHA))
' "$base_name" "$head_name"
