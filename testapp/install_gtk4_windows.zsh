#!/usr/bin/env zsh
# Installs an MSVC-built GTK 4 on Windows so GtkBackend can be built there.
#
#   zsh testapp/install_gtk4_windows.zsh
#   zsh testapp/install_gtk4_windows.zsh --prefix C:/gtk4 --version 2026.10.0
#   zsh testapp/install_gtk4_windows.zsh --show-changes   # audit the .pc edits
#   zsh testapp/install_gtk4_windows.zsh --help
#
# 在 Windows 上安裝以 MSVC 建置的 GTK 4，使 GtkBackend 得以在該平台建置。
#
# The ABI is the whole point. Swift on Windows targets the MSVC ABI, and MSYS2's
# GTK 4 is built with MinGW, whose import libraries do not link cleanly into
# MSVC binaries. gvsbuild publishes GTK 4 built with MSVC, which is why the
# bundle comes from there rather than from a package manager.
#
# A second reason, measured 2026-08-29, and the one that would otherwise be
# discovered by breaking something. gvsbuild builds GTK with `-Dvulkan=disabled`,
# so `GSK_RENDERER=help` reports `vulkan - Disabled during GTK build`. MSYS2's
# package of the SAME GTK 4.22.4 does enable it, which makes switching look like
# an upgrade. It is not: MSYS2's build has no `dcomp` entry in `GDK_DEBUG` at
# all, and Direct Composition is what `-GPU 2` turns on and the only way GTK
# realizes a hardware renderer on Windows -- the error is literally
# "Vulkan requires Direct Composition", the same demand it makes of OpenGL.
# So MSYS2 would trade a renderer we cannot reach for a switch we need. Verified
# by running MSYS2's own gtk4-demo.exe, not by reading its build recipe.
#
# 第二個理由，2026-08-29 實測，也是「不寫下來就會有人靠弄壞它來發現」的那一個。gvsbuild
# 以 `-Dvulkan=disabled` 建置 GTK，因此 `GSK_RENDERER=help` 回報
# `vulkan - Disabled during GTK build`。MSYS2 對**同一個** GTK 4.22.4 的套件則有啟用，
# 使得換過去看起來像升級。並不是：MSYS2 的建置在 `GDK_DEBUG` 中根本沒有 `dcomp` 這一項，
# 而 Direct Composition 正是 `-GPU 2` 所開啟的東西，也是 GTK 在 Windows 上實現硬體繪製器
# 的唯一途徑——錯誤訊息就是「Vulkan requires Direct Composition」，與它對 OpenGL 的要求
# 完全相同。因此換到 MSYS2 等於用「一個我們構不到的繪製器」換掉「一個我們需要的開關」。
# 此結論是實際執行 MSYS2 自帶的 gtk4-demo.exe 得出，而非閱讀其 build 配方。
#
# Source and licensing: https://github.com/wingtk/gvsbuild, recorded in
# Acknowledgements/gvsbuild/README.md. Nothing is vendored into this repository;
# the bundle is fetched at install time and lives outside the source tree.
# 來源與授權：https://github.com/wingtk/gvsbuild ，記錄於
# Acknowledgements/gvsbuild/README.md。本 repository 不內含任何相關檔案；套件於安裝時
# 取得，且存放於原始碼樹之外。
# 重點在 ABI。Swift on Windows 以 MSVC ABI 為目標，而 MSYS2 的 GTK 4 是 MinGW 建置，
# 其 import library 無法乾淨地連結進 MSVC 二進位檔。gvsbuild 提供的是 MSVC 建置的
# GTK 4，這就是本腳本從該處取得套件、而非使用套件管理員的原因。
#
# Why this matters here: building the WinUI backend pulls in WinAppSDK, which
# dominates both compile time and binary size. Measured on 2026-08-20, building
# P0 on Windows with and without the WinUI products:
#
#            with WinUI    GTK only
#   build        788s        115s
#   binary      342 MB       73 MB
#
# Two earlier claims in this comment were wrong and are corrected rather than
# deleted, because both were cited to justify work:
#
#   "P6 takes 95-103s on Windows against WinUIBackend and 13-22s in WSL against
#   GtkBackend" confounded operating system, backend, and whether the build was
#   incremental, so it supported no conclusion about any of them. Like for like,
#   the incremental gap is about 2.7x.
#
#   "DefaultBackend already prefers GtkBackend over WinUIBackend, so no source
#   change is needed to switch" is false. Package.swift hard-codes one backend
#   per platform and there is no preference order. Installing GTK 4 changes
#   nothing on its own; `compile.zsh -gtk4` does the switching, by exporting
#   SCUI_DEFAULT_BACKEND and by dropping the WinUI products from the generated
#   manifest. Believing this sentence cost two complete Windows builds.
#
# 為何在此專案重要：建置 WinUI backend 會帶入 WinAppSDK，而它同時主導了編譯時間與執行檔
# 大小。2026-08-20 實測，在含與不含 WinUI product 的情況下建置 P0：
#
#              含 WinUI    僅 GTK
#   建置          788 秒     115 秒
#   執行檔       342 MB      73 MB
#
# 本註解先前有兩項錯誤陳述，此處選擇更正而非刪除，因為兩者都曾被引用來支持相關工作：
#
#   「P6 在 Windows 上以 WinUIBackend 需 95-103 秒，在 WSL 上以 GtkBackend 僅需 13-22 秒」
#   同時混淆了作業系統、backend，以及該次是否為增量建置，因此無法支持關於其中任一項的結論。
#   在條件對等的比較下，增量建置的差距約為 2.7 倍。
#
#   「DefaultBackend 本來就把 GtkBackend 排在 WinUIBackend 之前，因此無需改動原始碼即可
#   切換」是錯的。Package.swift 依平台寫死單一 backend，並不存在任何優先順序。單獨安裝
#   GTK 4 不會改變任何事；真正完成切換的是 `compile.zsh -gtk4`——它會 export
#   SCUI_DEFAULT_BACKEND，並從產生的 manifest 中移除 WinUI 的 product。誤信這句話的代價
#   是兩次完整的 Windows 建置。

set -euo pipefail

# A patch file was considered for the .pc rewriting and rejected on measurement.
# Because the CR removal touches every line of every file, a unified diff of the
# change is 8397 lines and 382 KB across all 302 files -- almost entirely line
# endings, and pinned to one gvsbuild release. Nobody reviews that, and a
# version bump silently invalidates it. The transformation below is two rules
# that hold for any release, and `--show-changes` gives the same auditability
# without shipping the noise.
# 曾考慮以 patch 檔處理 .pc 的改寫，實測後放棄。由於移除 CR 會動到每個檔案的每一行，
# 該變更的 unified diff 在 302 個檔案上共 8397 行、382 KB，其中絕大部分是行尾差異，
# 且鎖定於單一 gvsbuild 發行版。這種內容沒有人會審，而版本一旦更新即靜默失效。下方的
# 轉換只有兩條規則、適用於任何發行版，而 `--show-changes` 能提供同等的可稽核性，
# 且不必附帶那些雜訊。

script_path="${0:a}"
prefix="C:/gtk4"
version="2026.10.0"
show_changes=0

usage() {
    sed -n '2,8p' "$script_path" | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --prefix)
            [ "$#" -ge 2 ] || { printf -- '--prefix needs a path\n' >&2; exit 64; }
            prefix="$2"; shift 2 ;;
        --version)
            [ "$#" -ge 2 ] || { printf -- '--version needs a value\n' >&2; exit 64; }
            version="$2"; shift 2 ;;
        --show-changes) show_changes=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 64 ;;
    esac
done

archive="GTK4_Gvsbuild_${version}_x64.zip"
url="https://github.com/wingtk/gvsbuild/releases/download/${version}/${archive}"

# An explicit drive-letter path, never /tmp. Each POSIX-ish toolset on this
# machine maps `/` to its own installation root -- zsh to
# C:/Users/<user>/scoop/apps/zsh/<version>/ and Git to
# C:/Users/<user>/scoop/apps/git/<version>/ -- so `/tmp` names two different
# real directories depending on which binary reads it. Measured: curl wrote the
# 286 MB archive into zsh's tree and unzip then reported it could not find the
# file, after a completed download. A drive letter is unambiguous to every tool.
# 使用明確的磁碟機路徑，絕不用 /tmp。本機每一套類 POSIX 工具鏈都把 `/` 對應到自己的
# 安裝根目錄——zsh 對應 C:/Users/<user>/scoop/apps/zsh/<版本>/，Git 對應
# C:/Users/<user>/scoop/apps/git/<版本>/——因此 `/tmp` 依讀取它的執行檔不同而指向兩個
# 不同的實體目錄。實測：curl 把 286 MB 的檔案寫進 zsh 的目錄樹，而 unzip 在下載已完成
# 的情況下回報找不到檔案。磁碟機路徑對每個工具都沒有歧義。
work="${GTK4_DOWNLOAD_DIR:-C:/gtk4-download}"

printf '==> GTK 4 %s -> %s\n' "$version" "$prefix"

# An install of another release is moved aside, not reused and not deleted.
# "Already installed" used to mean any gtk4.pc at all, so --version 2026.10.0
# over 2026.8.0 printed it and changed nothing (found 2026-10-29). The release
# is recorded in .gvsbuild-release; an install from before that file existed is
# named by gtk4.pc's Version. Close every GTK app first: Windows refuses to
# move a directory whose DLLs are loaded.
# 其他發行版的安裝會被移到一旁，既不沿用也不刪除。「already installed」原本只看有沒有 gtk4.pc,所以在
# 2026.8.0 上指定 --version 2026.10.0 只印出這句、什麼都沒改(2026-10-29 發現)。發行版記錄在 .gvsbuild-release;
# 該檔出現之前的安裝以 gtk4.pc 的 Version 命名。請先關閉所有 GTK app:DLL 仍被載入時 Windows 不允許移動目錄。
marker="$prefix/.gvsbuild-release"
if [ -f "$prefix/lib/pkgconfig/gtk4.pc" ]; then
    installed="$(cat "$marker" 2>/dev/null || true)"
    if [ "$installed" != "$version" ]; then
        tag="${installed:-gtk$(sed -n 's/^Version: *//p' "$prefix/lib/pkgconfig/gtk4.pc" | tr -d '\r')}"
        printf '==> %s holds %s, not %s: moving it to %s-%s\n' "$prefix" "$tag" "$version" "$prefix" "$tag"
        mv "$prefix" "$prefix-$tag"
    fi
fi

if [ -f "$prefix/lib/pkgconfig/gtk4.pc" ]; then
    printf '    already installed\n'
else
    mkdir -p "$work"
    if [ ! -s "$work/$archive" ]; then
        printf '==> Downloading (about 286 MB)\n'
        curl -fL --progress-bar -o "$work/$archive" "$url"
    fi

    printf '==> Extracting\n'
    mkdir -p "$prefix"
    # The bundle unpacks as bin/, lib/, include/ at the top level, so it goes
    # straight into the prefix.
    # 套件解壓後頂層即為 bin/、lib/、include/，因此直接解到 prefix。
    # Runner image 20261207 has no unzip in Git Bash (run 48695338832: "command not found:
    # unzip", 2026-12-11); Windows' own bsdtar reads a zip, so it is the fallback.
    # Runner 映像 20261207 的 Git Bash 沒有 unzip(run 48695338832,2026-12-11);Windows 內建的 bsdtar
    # 也能讀 zip,因此作為備援。
    if command -v unzip >/dev/null 2>&1; then
        unzip -q -o "$work/$archive" -d "$prefix"
    else
        /c/Windows/System32/tar.exe -xf "$(cygpath -w "$work/$archive")" -C "$(cygpath -w "$prefix")"
    fi
    printf '%s\n' "$version" > "$marker"
fi

if [ ! -f "$prefix/lib/pkgconfig/gtk4.pc" ]; then
    printf 'gtk4.pc not found under %s/lib/pkgconfig after extraction.\n' "$prefix" >&2
    printf 'The archive layout may have changed; inspect %s\n' "$prefix" >&2
    exit 1
fi

# The bundle is not relocatable as shipped. Every .pc file carries the prefix of
# the machine gvsbuild built on -- C:/gtk-build/gtk/x64/release -- so unless it
# is rewritten, pkg-config reports include and library paths that do not exist
# here and the build fails with `'gtk/gtk.h' file not found`. Measured on this
# release: 301 of 302 .pc files hardcode it.
#
# The prefix is rewritten to `${pcfiledir}/../..` rather than to an absolute
# path, and that detail is the whole reason this works. SwiftPM parses .pc files
# itself instead of shelling out to pkg-config.exe, and its parser splits
# keyword lines on the first colon -- so `prefix=C:/gtk4` is read as the keyword
# `prefix=C` with value `/gtk4`, the variable `prefix` is never defined, and it
# reports `Expected a value for variable 'prefix'`. A Windows drive letter in
# any variable value hits this. The relocatable form contains no colon, so it
# parses, and it resolves to wherever the bundle actually sits.
#
# The .pc files also arrive with CRLF endings, which go at the same time. `tr -d`
# is used rather than dos2unix because it removes CR and touches nothing else;
# dos2unix silently strips a UTF-8 BOM as well.
# 套件在出廠狀態下無法重新定位。每個 .pc 檔都帶著 gvsbuild 建置機器的 prefix——
# C:/gtk-build/gtk/x64/release——若不改寫，pkg-config 會回報此處不存在的 include 與
# library 路徑，建置便以 `'gtk/gtk.h' file not found` 失敗。本次發行版實測：302 個 .pc
# 檔中有 301 個硬編碼該路徑。
#
# 這些 .pc 檔同時使用 CRLF 行尾。SwiftPM 自行解析 .pc 而非呼叫 pkg-config.exe，其解析器
# 對此回報 `Expected a value for variable 'prefix'`，因此一併移除 CR。此處使用 `tr -d`
# 而非 dos2unix，因為前者只移除 CR、不動其他任何位元組；dos2unix 會連 UTF-8 BOM 一起
# 靜默刪除。
printf '\n==> Making .pc files relocatable\n'
built_prefix="C:/gtk-build/gtk/x64/release"
rewritten=0

# Two separate concerns, deliberately not mixed.
#
# The line endings go first, with one `tr` across every file. They have to be
# first rather than last, even though doing them last would keep the patch
# closer to the shipped bytes: MSYS tools read in text mode and drop CR whether
# asked to or not. Measured -- a `sed -i` that only touched the prefix line took
# gtk4.pc from 14 CR bytes to 0. So nothing downstream can preserve CRLF, and
# normalising up front is the only order that leaves the patch applying to
# content that actually matches.
#
# The path substitutions then come from a checked-in patch rather than more
# in-line substitution, so the change is reviewable as a diff. Keeping CR out of
# it is what makes that worthwhile: with line endings in the same step the diff
# was 8397 lines, because every line of every file differed. Separated, it is
# 2745, of which roughly 600 are real changes and the rest is 302 files' worth
# of headers.
# 兩件事刻意分開處理。
#
# 行尾先處理，以單一 `tr` 掃過所有檔案。必須放在最前而非最後——儘管放最後能讓 patch
# 更貼近套件出廠的位元組：MSYS 工具以文字模式讀檔，無論是否要求都會丟棄 CR。實測：一個
# 只改 prefix 那一行的 `sed -i`，就讓 gtk4.pc 的 CR 從 14 個變成 0 個。因此下游沒有任何
# 環節能保留 CRLF，先行正規化是唯一能讓 patch 套用在「內容真的相符」之上的順序。
#
# 路徑替換則改由簽入的 patch 提供，而非繼續用行內替換，使該變更能以 diff 形式被審閱。
# 把 CR 排除在外正是這麼做的價值所在：若與行尾同一步處理，diff 會是 8397 行，因為每個
# 檔案的每一行都不同；分開之後是 2745 行，其中約 600 行是實際變更，其餘為 302 個檔案的
# 標頭。
patch_file="${script_path:h}/patches/gtk4-pkgconfig-relocate.patch"

printf '    normalising line endings\n'
for pc in "$prefix"/lib/pkgconfig/*.pc; do
    tr -d '\r' < "$pc" > "$pc.tmp" && mv "$pc.tmp" "$pc"
done

if [ "$show_changes" -eq 1 ]; then
    printf '    the patch changes these lines:\n'
    grep -E '^[+-](prefix=|.*gtk-build)' "$patch_file" | head -12 | sed 's/^/      /'
    printf '      ... (%s lines total)\n' "$(wc -l < "$patch_file")"
fi
# Already relocated -> nothing to do. Without this, a SECOND run broke an
# installed prefix, measured 2026-09-17: `patch --forward` saw every hunk as
# already applied, wrote 302 `.rej` files into lib/pkgconfig, and the check
# below then found the build prefix inside those rejects and exited 1 -- on a
# prefix that was fine. So re-running the installer, which is how a new step
# (the WebView2 SDK) reaches an existing machine, failed before reaching it.
# 已重定位 -> 不需處理。少了這段,**第二次**執行會把已安裝的 prefix 判成壞的,2026-09-17 實測:
# `patch --forward` 認為每個 hunk 都已套用,把 302 個 `.rej` 寫進 lib/pkgconfig,下方的檢查接著在
# 這些 reject 檔裡找到建置 prefix 而以 1 結束——而 prefix 本身完好。於是「重跑安裝腳本」這個讓新步驟
# (WebView2 SDK)抵達既有機器的唯一方式,在抵達之前就失敗了。
if ! grep -rq --include='*.pc' "$built_prefix" "$prefix/lib/pkgconfig/" 2>/dev/null; then
    printf '    already relocated\n'
elif [ -f "$patch_file" ] \
    && (cd "$prefix/lib/pkgconfig" && patch -p1 --forward --silent --reject-file=- < "$patch_file") 2>/dev/null; then
    rewritten="$(grep -c '^diff ' "$patch_file")"
    printf '    patch applied to %s files\n' "$rewritten"
else
    # The patch is generated from one gvsbuild release, so a different one will
    # not match. Falling back keeps the installer working across versions; the
    # two rules are the same ones the patch encodes. `${prefix}` is substituted
    # rather than the real path for the parser reason above: it has no colon.
    # 該 patch 由單一 gvsbuild 發行版產生，換一個版本便無法相符。此處退回以規則處理，
    # 使安裝程式跨版本仍可運作；這兩條規則與 patch 所編碼的完全相同。此處代入
    # `${prefix}` 而非真實路徑，理由同上：它不含冒號。
    printf '    patch did not apply; falling back to substitution\n' >&2
    printf '    (expected when the gvsbuild version differs from the patch)\n' >&2
    for pc in "$prefix"/lib/pkgconfig/*.pc; do
        sed -e 's|^prefix=.*|prefix=${pcfiledir}/../..|' \
            -e "s|$built_prefix|\${prefix}|g" "$pc" > "$pc.tmp"
        mv "$pc.tmp" "$pc"
        rewritten=$((rewritten + 1))
    done
    printf '    %s files rewritten\n' "$rewritten"
fi

if grep -rq --include='*.pc' "$built_prefix" "$prefix/lib/pkgconfig/" 2>/dev/null; then
    printf 'Some .pc files still reference %s after rewriting.\n' "$built_prefix" >&2
    grep -rl --include='*.pc' "$built_prefix" "$prefix/lib/pkgconfig/" 2>/dev/null | head -3 >&2
    exit 1
fi

# Checked with the bundle's own pkg-config, which is the reference for whether
# the rewrite produced something valid at all. SwiftPM's parser is stricter, but
# a file this one rejects is broken for everyone.
# 以套件自帶的 pkg-config 檢查，它是「改寫後是否仍然有效」的基準。SwiftPM 的解析器更
# 嚴格，但連這一支都拒絕的檔案，對任何工具都是壞的。
if [ -x "$prefix/bin/pkg-config.exe" ]; then
    reported="$(PKG_CONFIG_PATH="$prefix/lib/pkgconfig" "$prefix/bin/pkg-config.exe" --modversion gtk4 2>&1)"
    printf '    pkg-config reports gtk4 %s\n' "$reported"
fi

printf '\n==> Installed\n'
printf '    gtk4.pc : %s/lib/pkgconfig/gtk4.pc\n' "$prefix"

# WebView2 SDK, for GtkBackend's web view on Windows (P38). WebKitGTK has no
# Windows port, so the GTK build hosts WebView2 instead -- see
# Sources/GtkCHelpers/gtk_webview2.c. Two files are taken from the official
# NuGet package, nothing else:
#   include/webview2/WebView2.h  compile time; compile.zsh adds it only if present
#   bin/WebView2Loader.dll       run time, loaded with LoadLibraryW, beside GTK's DLLs
# Neither is linked, so a machine without them still builds GtkBackend and the
# web view says in its own frame what is missing. The Edge WebView2 RUNTIME is
# separate and ships with Windows 11.
# Pinned: 1.0.3179.45 is the version the implementation was measured against.
#
# WebView2 SDK,供 GtkBackend 在 Windows 上的 web view 使用(P38)。WebKitGTK 沒有 Windows 版本,
# 所以 GTK 建置改為掛載 WebView2——見 Sources/GtkCHelpers/gtk_webview2.c。只從官方 NuGet 套件取兩個
# 檔案:標頭(編譯期,存在時 compile.zsh 才會加入)與 loader DLL(執行期以 LoadLibraryW 載入,
# 放在 GTK 的 DLL 旁)。兩者都不連結,所以沒有它們的機器仍建得出 GtkBackend,web view 會在自己的
# 框裡說出缺了什麼。Edge WebView2 **runtime** 是另一回事,Windows 11 內建。
# 固定版本:1.0.3179.45 是本實作量測時所用的版本。
webview2_version="1.0.3179.45"
webview2_package="microsoft.web.webview2.${webview2_version}.nupkg"
webview2_url="https://www.nuget.org/api/v2/package/Microsoft.Web.WebView2/${webview2_version}"

printf '\n==> WebView2 SDK %s -> %s\n' "$webview2_version" "$prefix"
if [ -f "$prefix/include/webview2/WebView2.h" ] && [ -f "$prefix/bin/WebView2Loader.dll" ]; then
    printf '    already installed\n'
else
    mkdir -p "$work"
    if [ ! -s "$work/$webview2_package" ]; then
        curl -fL --progress-bar -o "$work/$webview2_package" "$webview2_url"
    fi
    # A .nupkg is a zip. Extract only the two paths used, into a scratch
    # directory, then copy -- the package's own layout stays out of the prefix.
    # .nupkg 就是 zip。只解出用到的兩個路徑到暫存目錄再複製——套件自己的目錄結構不進 prefix。
    rm -rf "$work/webview2"
    # The same fallback as the GTK archive above: runner image 20261207 has no unzip (run 49663318597,
    # "command not found: unzip" here, 2026-12-15, after the GTK archive had extracted through tar.exe).
    # 與上面 GTK 封包相同的備援：runner 映像 20261207 沒有 unzip(run 49663318597,2026-12-15,GTK 封包已經由 tar.exe
    # 解開之後，這裡回報「command not found: unzip」)。
    webview2_members=('build/native/include/WebView2.h' 'runtimes/win-x64/native/WebView2Loader.dll')
    if command -v unzip >/dev/null 2>&1; then
        unzip -q -o "$work/$webview2_package" "${webview2_members[@]}" -d "$work/webview2"
    else
        mkdir -p "$work/webview2"
        /c/Windows/System32/tar.exe -xf "$(cygpath -w "$work/$webview2_package")" -C "$(cygpath -w "$work/webview2")" \
            "${webview2_members[@]}"
    fi
    mkdir -p "$prefix/include/webview2" "$prefix/bin"
    cp "$work/webview2/build/native/include/WebView2.h" "$prefix/include/webview2/"
    cp "$work/webview2/runtimes/win-x64/native/WebView2Loader.dll" "$prefix/bin/"
fi
if [ ! -f "$prefix/include/webview2/WebView2.h" ] || [ ! -f "$prefix/bin/WebView2Loader.dll" ]; then
    printf 'WebView2 SDK files missing under %s after extraction.\n' "$prefix" >&2
    exit 1
fi
printf '    WebView2.h        : %s/include/webview2/WebView2.h\n' "$prefix"
printf '    WebView2Loader.dll: %s/bin/WebView2Loader.dll\n' "$prefix"

# Font cache, built now rather than by the first GTK app. GtkBackend makes Pango
# use fontconfig on Windows (PANGOCAIRO_BACKEND=fc, for colour emoji), and
# fontconfig scans every system font the first time it runs for a user, into
# %LOCALAPPDATA%\fontconfig\cache. Measured 2026-10-29, 497 fonts: 0.73 s with
# no cache, 0.09 s with one. A new fontconfig version keeps a separate cache
# (cache-11 for 4.22.4's, cache-12 for 4.24.1's), so an upgrade pays it again.
# Cheap when the cache is current, so it runs every time; a failure only costs
# that first launch, so it warns instead of stopping the install.
# 字型快取，在這裡先建好，而不是讓第一個 GTK app 去建。GtkBackend 在 Windows 上讓 Pango 改用 fontconfig
# (PANGOCAIRO_BACKEND=fc,為了彩色 emoji),而 fontconfig 每個使用者第一次執行時會掃描所有系統字型，寫進
# %LOCALAPPDATA%\fontconfig\cache。2026-10-29 實測,497 個字型：沒有快取 0.73 秒，有快取 0.09 秒。新版
# fontconfig 用另一份快取(4.22.4 是 cache-11,4.24.1 是 cache-12),所以升級後會再付一次。快取已是最新時
# 幾乎不花時間，所以每次都跑；失敗只是讓第一次啟動慢一點，所以只警告、不中止安裝。
printf '\n==> Font cache (fontconfig)\n'
if [ -x "$prefix/bin/fc-cache.exe" ] && PATH="$prefix/bin:$PATH" "$prefix/bin/fc-cache.exe"; then
    printf '    %s fonts cached\n' "$(PATH="$prefix/bin:$PATH" "$prefix/bin/fc-list.exe" 2>/dev/null | wc -l | tr -d ' ')"
else
    printf '    fc-cache did not run; the first GTK app will build the cache instead\n' >&2
fi

# pkg-config has to be told where to look, and the DLLs have to be on PATH at
# run time. These are printed rather than written to a profile, because which
# shell and which profile is the caller's business.
# 必須告訴 pkg-config 到何處尋找，且執行期 DLL 必須位於 PATH。此處只列印而不寫入任何
# profile，因為要用哪個 shell、哪個 profile 是呼叫端的決定。
printf '\n==> Add these to your environment before building:\n'
printf "    export PKG_CONFIG_PATH='%s/lib/pkgconfig'\n" "$prefix"
printf "    export PATH=\"%s/bin:\$PATH\"\n" "$prefix"
# 2026-11-04: the PATH half is now also written, at the user's request: running
# a -gtk4 exe from a new shell died before main with
#   api-ms-win-crt-locale-l1-1-0.dll: cannot open shared object file
# (see testapp/run.zsh). "$prefix/bin" is appended to the user PATH in
# HKCU\Environment, once, so every new shell finds GTK's DLLs. reg add, not
# setx: setx truncates at 1024 characters, and this machine's user PATH was
# 1228. Appended, not prepended, so GTK's copies of zlib, libpng and the UCRT do
# not shadow other programs' DLLs. The export lines below still apply to the
# shell that is already open. PKG_CONFIG_PATH is still only printed.
# 2026-11-04:應使用者要求，PATH 這一半現在也會寫入：在新開的 shell 直接執行 -gtk4 的 exe，會在 main 之前以
#   api-ms-win-crt-locale-l1-1-0.dll: cannot open shared object file
# 結束(見 testapp/run.zsh)。"$prefix/bin" 會附加到 HKCU\Environment 的使用者 PATH(只加一次),讓每個新 shell
# 都找得到 GTK 的 DLL。用 reg add 而非 setx:setx 在 1024 字元截斷，而本機的使用者 PATH 有 1228 字元。附加在後而非
# 放在最前，以免 GTK 自帶的 zlib、libpng 與 UCRT 蓋過其他程式的 DLL。下方的 export 仍適用於已經開著的 shell。
# PKG_CONFIG_PATH 仍只列印。
printf '\n==> User PATH (%s)\n' 'HKCU\Environment'
bs=$'\x5c'; gtk_bin_win="${prefix//\//$bs}${bs}bin"
user_path_line=$(MSYS2_ARG_CONV_EXCL='*' reg query 'HKCU\Environment' /v Path 2>/dev/null | grep -a 'REG_EXPAND_SZ\|REG_SZ')
user_path="${user_path_line#*REG_*SZ    }"
[ -n "$user_path_line" ] || user_path=""
case ";${user_path:l};" in
    *";${gtk_bin_win:l};"*|*";${gtk_bin_win:l}${bs};"*)
        printf '    %s is already on the user PATH\n' "$gtk_bin_win" ;;
    *)
        new_user_path="${user_path%;}${user_path:+;}$gtk_bin_win"
        if MSYS2_ARG_CONV_EXCL='*' reg add 'HKCU\Environment' /v Path /t REG_EXPAND_SZ /d "$new_user_path" /f >/dev/null; then
            printf '    appended %s; open a new terminal to pick it up\n' "$gtk_bin_win"
        else
            printf '    could not write the user PATH; add %s by hand\n' "$gtk_bin_win" >&2
        fi ;;
esac

# SwiftPM does not apply a systemLibrary's pkgConfig cflags on Windows. Measured:
# the clang invocation for GtkCHelpers carried only its own include directory and
# nothing from gtk4.pc, so the build failed with `'gtk/gtk.h' file not found`
# even with PKG_CONFIG_PATH set and pkg-config reporting the right flags. Passing
# the same -I flags through -Xcc builds it. That is why the command below is not
# a plain `swift build`.
# SwiftPM 在 Windows 上不會套用 systemLibrary 的 pkgConfig cflags。實測：GtkCHelpers 的
# clang 呼叫只帶了自己的 include 目錄，gtk4.pc 的內容一項也沒有，因此即使已設定
# PKG_CONFIG_PATH 且 pkg-config 回報正確的 flags，建置仍以 `'gtk/gtk.h' file not found`
# 失敗。將同一批 -I 經由 -Xcc 傳入即可建置成功。這就是下方指令並非單純
# `swift build` 的原因。
printf '\n==> Build with the include flags passed explicitly:\n'
printf '    cflags=()\n'
printf "    for f in \$(%s/bin/pkg-config.exe --cflags gtk4); do\n" "$prefix"
printf '        case "$f" in -I*) cflags+=(-Xcc "$f") ;; esac\n'
printf '    done\n'
printf '    swift build --target GtkBackend "${cflags[@]}"\n'
printf '\n    SwiftPM does not apply pkgConfig cflags on Windows, so a plain\n'
printf '    `swift build` fails with '"'"'gtk/gtk.h'"'"' file not found.\n'
