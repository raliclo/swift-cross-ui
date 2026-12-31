#!/usr/bin/env python3
"""Which test apps a CI run covers, and how they are split over parallel jobs.

    python3 -I testapp/test_support/ci_plan.py --apps all [--only linux] [--base REV]

Every testapp/Pn.swift with an action file for a platform belongs to a group of ten by number:
P1-P10, P11-P20, ... P0 is in P1-P10, and P15-DARK, P17-DOE and P6-v2 go with their number. A group
is one step in .github/workflows/ci.yml, named after it. The groups of a platform are spread over
several jobs that run at the same time, each of about TARGET minutes.

--apps, the workflow's `apps` input:
  all               every app
  changed           the apps whose own files differ from --base; when anything they share differs
                    (Sources, scripts, the workflow), the smoke set as well
  smoke             the smoke set: SMOKE below and every app from P120 on
  P1-P10 P141 P57   ranges and single apps, separated by spaces or commas
--only: all, or one platform's job. --base: what `changed` compares with (the merge base is used).

Prints one `<platform>=<JSON list>` line per platform, for $GITHUB_OUTPUT; an empty list skips the job.
`core=true` when the core tests are due: anything shared changed, or --apps all or smoke. The plan itself
goes to stderr. Reads files and git only.

這次 CI 涵蓋哪些測試 app,以及如何分到平行的工作。每支有該平台動作檔的 testapp/Pn.swift 依編號每十支一組:
P1-P10、P11-P20……P0 併入 P1-P10,P15-DARK、P17-DOE、P6-v2 跟著自己的編號。一組就是 ci.yml 裡以它命名的一個步驟；
一個平台的各組分到數個同時執行的工作，每個約 TARGET 分鐘。--apps:all 全部；changed 只跑自己的檔案有變動的 app,若共用的部分
(Sources、腳本、workflow)有變動則再加上 smoke 組;smoke 為下方 SMOKE 加上 P120 起的每一支；也可以給範圍與單支 app。
輸出每個平台一行 JSON,空清單代表略過該工作。計畫寫到 stderr。只讀檔案與 git。
"""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

TESTAPP = Path(__file__).resolve().parents[1]
ROOT = TESTAPP.parent

# platform: (action folder, seconds to build an app, seconds to replay a file, minutes of setup), measured in
# run 51194155833 (2026-12-23). Android builds inside its sweep. / 各平台的動作檔目錄、每支 app 建置秒數、
# 每份檔案重放秒數、準備分鐘數，量自 run 51194155833。Android 在 sweep 裡建置。
PLATFORMS = {
    "macos": ("mac", 50, 29, 14),
    "macos-gtk": ("mac", 53, 29, 9),
    "ios": ("ios", 45, 95, 10),
    "android": ("android", 0, 240, 8),
    "linux": ("wsl", 23, 13, 9),
    "windows": ("win", 53, 15, 16),
    "windows-gtk": ("win", 82, 15, 8),
}
TARGET = 80  # minutes a job / 每個工作的分鐘數
# The emulator lives inside one step of the android job, so that job takes one group.
# emulator 只活在 android 工作的一個步驟裡，所以該工作一次一組。
ONE_GROUP = {"android"}

# What every push ran until 2026-12-23, before P120. / 2026-12-23 之前每次推送都跑的(P120 之前)。
SMOKE = {2, 8, 12, 30, 39, 48, 70, 91, 101, 114, 116, 119}
SMOKE_ANDROID = {10, 11, 16, 19, 23, 29, 31, 41, 43, 47, 49, 50, 53, 55, 65, 67, 71, 72, 74, 76, 77,
                 86, 90, 95, 103, 108, 112}


def number(app):
    return int(re.match(r"P(\d+)", app)[1])


def group(app):
    first = (max(number(app), 1) - 1) // 10 * 10 + 1
    return f"P{first}-P{first + 9}"


def all_apps():
    names = [f.stem for f in TESTAPP.glob("P*.swift") if re.match(r"P\d+(-|$)", f.stem)]
    return sorted(names, key=lambda a: (number(a), a))


def app_of(stem, apps):
    """The longest prefix that names an app, as the sweeps find it."""
    found = [a for a in apps if stem == a or stem.startswith(a + "-")]
    return max(found, key=len) if found else None


def files_by_app(folder, platform, apps):
    """The action files the platform's sweep runs, by app; the same rules as the sweep scripts."""
    stems = {f.stem for f in (TESTAPP / "actions" / folder).glob("P*.actions")}
    gtk = platform.endswith("-gtk")
    result = {}
    for stem in stems:
        app = app_of(stem, apps)
        if app is None:
            continue
        if platform == "ios" and stem.endswith("-ipad"):
            continue
        if folder in ("mac", "win"):
            if stem.endswith("-gtk4") and not gtk:
                continue
            if gtk and stem + "-gtk4" in stems:
                continue
        result[app] = result.get(app, 0) + 1
    if platform in ("macos-gtk", "windows-gtk"):
        # compile.zsh -gtk4 skips these. / compile.zsh -gtk4 會略過它們。
        winui = re.compile(r"^import (UWP|WinUI|WinUIBackend|WindowsFoundation)$", re.M)
        result = {a: n for a, n in result.items()
                  if not winui.search((TESTAPP / f"{a}.swift").read_text(encoding="utf-8"))}
    return result


def smoke(platform):
    extra = SMOKE_ANDROID if platform == "android" else set()
    return lambda app: number(app) >= 120 or number(app) in SMOKE | extra


def changed(base, apps):
    """(apps whose own files differ from base, whether anything shared does)."""
    def git(*args):
        return subprocess.run(["git", "-C", str(ROOT), *args], check=True, text=True,
                              capture_output=True).stdout
    start = git("merge-base", base, "HEAD").strip()
    own, shared = set(), []
    for path in git("diff", "--name-only", start, "HEAD").split("\n"):
        if not path or path.endswith(".md") or path.startswith(("testapp/plan/", "knowledge/", "mistakes/")):
            continue
        name = path.rsplit("/", 1)[-1]
        app = None
        if path.startswith("testapp/"):
            script = re.match(r"(?:test_|ci_|check_)?[pP](\d+)[_.]", name)
            if script:
                app = f"P{script[1]}" if f"P{script[1]}" in apps else None
            if app is None:
                app = app_of(name.rsplit(".", 1)[0], apps)
        if app:
            own.add(app)
        else:
            shared.append(path)
    print(f"compared with {start[:8]}: apps {sorted(own, key=number) or 'none'}, "
          f"{len(shared)} shared files {shared[:5]}", file=sys.stderr)
    return own, bool(shared)


def parse(text, apps):
    wanted = set()
    for word in re.split(r"[\s,]+", text.strip()):
        bounds = re.fullmatch(r"P(\d+)-P(\d+)", word)
        if bounds:
            low, high = int(bounds[1]), int(bounds[2])
            # P1-P10 is the group of that name, which has P0. / P1-P10 就是那一組，P0 也在其中。
            low = 0 if low == 1 else low
            found = {a for a in apps if low <= number(a) <= high}
        else:
            found = {word} & set(apps)
        if not found:
            sys.exit(f"--apps: nothing matches {word!r}; use all, changed, smoke, P1-P10 or P57")
        wanted |= found
    return wanted


def split(files, build, replay, setup, one_group):
    """Whole groups in order, a new job when the next one would pass TARGET."""
    groups = {}
    for app in files:
        groups.setdefault(group(app), []).append(app)
    parts, spent = [], 0
    for name, members in groups.items():
        cost = sum(build + files[a] * replay for a in members) / 60
        if not parts or one_group or setup + spent + cost > TARGET:
            parts.append(([], []))
            spent = 0
        parts[-1][0].append(name)
        parts[-1][1].extend(members)
        spent += cost
        parts[-1] = (parts[-1][0], parts[-1][1], round(setup + spent))
    return parts


def main():
    parser = argparse.ArgumentParser(add_help=True)
    parser.add_argument("--apps", default="all")
    parser.add_argument("--only", default="all")
    parser.add_argument("--base", default="origin/develop")
    args = parser.parse_args()
    if args.only != "all" and args.only not in PLATFORMS:
        sys.exit(f"--only: {args.only!r} is not all or one of {', '.join(PLATFORMS)}")
    apps = all_apps()
    mode = args.apps.strip() or "all"
    own, shared = changed(args.base, apps) if mode == "changed" else (set(), False)
    picked = parse(mode, apps) if mode not in ("all", "changed", "smoke") else set()
    core = shared or mode in ("all", "smoke")
    print(f"core={str(core).lower()}")
    print(f"core tests: {core}", file=sys.stderr)
    jobs = 0
    for platform, (folder, build, replay, setup) in PLATFORMS.items():
        in_smoke = smoke(platform)
        files = files_by_app(folder, platform, apps)
        chosen = [a for a in apps if a in files and args.only in ("all", platform) and (
            mode == "all" or a in own or a in picked
            or (mode == "smoke" or shared) and in_smoke(a))]
        parts = split({a: files[a] for a in chosen}, build, replay, setup, platform in ONE_GROUP)
        entries = []
        for index, (names, members, minutes) in enumerate(parts, 1):
            title = f"{names[0].split('-')[0]}-{names[-1].split('-')[1]}"
            if len(names) > 1 and (number(names[-1]) - number(names[0])) // 10 + 1 != len(names):
                title = " ".join(names) if len(names) < 4 else f"{len(names)} groups in {title}"
            # Both lists end in their separator, so `contains(matrix.groups, 'P1-P10,')` is exact.
            # 兩個清單都以分隔符結尾，`contains(matrix.groups, 'P1-P10,')` 才會精確相符。
            entries.append({"part": index, "title": title, "groups": ",".join(names) + ",",
                            "apps": " " + " ".join(members) + " "})
            print(f"{platform:12} {index}/{len(parts)} {title:10} about {minutes} min: "
                  f"{len(members)} apps: {' '.join(members)}", file=sys.stderr)
        print(f"{platform}={json.dumps(entries)}")
        jobs += len(entries)
    # A run that tests nothing used to end green: `changed` on develop itself finds no change.
    # 什麼都沒測的一次執行以前會顯示成功：在 develop 本身上，`changed` 找不到任何變動。
    if not jobs:
        sys.exit(f"nothing to test for apps={mode!r} only={args.only!r}; use smoke, all or a list of apps")


main()
