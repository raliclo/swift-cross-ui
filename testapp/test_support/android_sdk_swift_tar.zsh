#!/usr/bin/env zsh
# android_sdk_swift_tar.zsh SDK_ROOT PACKAGE...
#
# Installs Android SDK packages the way sdkmanager does, except that swift_tar
# opens the archive (the user, 2026-12-19: swift_tar is the one tool CI uses to
# decompress). For each package path ("emulator", "platforms;android-36",
# "system-images;android-36;google_apis;x86_64", ...):
#
#   1. android_sdk_archive.xsl picks, from Google's repository index, the newest
#      revision on the stable channel for this host -- the one
#      `sdkmanager --install PATH --channel=0` would pick.
#   2. The zip is downloaded and checked against the index's size and sha1.
#   3. swift_tar extracts it; its one top-level directory becomes SDK_ROOT/PATH
#      (";" becomes "/"), as sdkmanager places it.
#   4. android_sdk_package.xsl writes the package.xml sdkmanager writes, so a later
#      `sdkmanager --install` (android-emulator-runner runs one) finds the package
#      installed and downloads nothing. The CI step after this proves that.
#
# A package already installed at that revision is left alone. One installed at
# another revision is moved aside into the work directory, not deleted.
#
# Why: android-emulator-runner's own `sdkmanager --install emulator` failed CI run
# 50429758211 with "Error on ZipFile unknown archive" before the emulator started.
#
# 以 sdkmanager 的方式安裝 Android SDK 套件，只是封存檔改由 swift_tar 打開(使用者,2026-12-19:
# swift_tar 是 CI 解壓唯一使用的工具)。每個套件：從 Google 的套件清單選出本機平台穩定頻道的最新版
# (即 `sdkmanager --install PATH --channel=0` 會選的版本)、下載並以清單上的大小與 sha1 核對、
# 由 swift_tar 解開並把唯一的頂層目錄放到 SDK_ROOT/PATH、再寫入 sdkmanager 會寫的 package.xml,
# 讓之後的 `sdkmanager --install` 認為已安裝而不再下載。已是該版本者不動；其他版本移到工作目錄，不刪除。

emulate -L zsh
setopt err_exit pipe_fail no_unset

sdk=${1:?usage: android_sdk_swift_tar.zsh SDK_ROOT PACKAGE...}
shift
(( $# > 0 )) || { print -u2 "android_sdk_swift_tar: no package given"; exit 2; }
here=${0:A:h}
archive_xsl=$here/android_sdk_archive.xsl
package_xsl=$here/android_sdk_package.xsl
base=https://dl.google.com/android/repository

for tool in swift_tar xsltproc curl; do
    command -v $tool >/dev/null || { print -u2 "android_sdk_swift_tar: $tool not found"; exit 1; }
done

case $(uname -s) in
    Linux) os=linux ;;
    Darwin) os=macosx ;;
    *) os=windows ;;
esac
case $(uname -m) in
    x86_64|amd64) arch=x64 ;;
    arm64|aarch64) arch=aarch64 ;;
    *) print -u2 "android_sdk_swift_tar: unknown machine $(uname -m)"; exit 1 ;;
esac

work=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/android-sdk-swift-tar.XXXXXX")

sha1_of() {
    if command -v sha1sum >/dev/null; then
        local out=(${(z)"$(sha1sum "$1")"})
    else
        local out=(${(z)"$(shasum -a 1 "$1")"})
    fi
    print -r -- $out[1]
}

for pkg in "$@"; do
    # system-images;android-36;google_apis;x86_64 is listed in sys-img/google_apis/.
    parts=("${(@s:;:)pkg}")
    if [[ $parts[1] == system-images ]]; then
        index_url=$base/sys-img/$parts[3]/sys-img2-3.xml
    else
        index_url=$base/repository2-3.xml
    fi
    index=$work/index-${index_url//[^A-Za-z0-9]/_}
    [[ -s $index ]] || curl -fsSL --retry 5 --retry-all-errors -o "$index" "$index_url"

    line=$(xsltproc --stringparam path "$pkg" --stringparam os $os --stringparam arch $arch \
        "$archive_xsl" "$index")
    fields=(${=line})
    (( ${#fields} == 4 )) || { print -u2 "android_sdk_swift_tar: $pkg: no archive for $os/$arch in $index_url"; exit 1; }
    url=$fields[1] sha1=$fields[2] size=$fields[3] rev=$fields[4]
    [[ $url == http* ]] || url=${index_url%/*}/$url

    dest=$sdk/${pkg//;//}
    if [[ -f $dest/package.xml ]]; then
        have=$(xsltproc --stringparam mode revision "$archive_xsl" "$dest/package.xml" 2>/dev/null || true)
        if [[ $have == $rev ]]; then
            print -r -- "$pkg $rev: already installed"
            continue
        fi
        print -r -- "$pkg: installed ${have:-unknown}, replacing with $rev"
    fi

    zip=$work/${pkg//[^A-Za-z0-9.]/_}.zip
    print -r -- "$pkg $rev: $url ($size bytes)"
    curl -fsSL --retry 5 --retry-all-errors -o "$zip" "$url"
    got=$(wc -c < "$zip"); got=${got//[[:space:]]/}
    [[ $got == $size ]] || { print -u2 "android_sdk_swift_tar: $pkg: $got bytes, the index says $size"; exit 1; }
    [[ $(sha1_of "$zip") == $sha1 ]] || { print -u2 "android_sdk_swift_tar: $pkg: sha1 does not match the index"; exit 1; }

    out=$work/x-${pkg//[^A-Za-z0-9.]/_}
    mkdir -p "$out"
    swift_tar -x -f "$zip" -C "$out"
    # The archive is no longer needed; emptied rather than removed. System images are ~2 GB.
    # 封存檔已不再需要；清空而不刪除。system image 約 2 GB。
    : > "$zip"
    top=("$out"/*(ND))
    (( ${#top} == 1 )) && [[ -d $top[1] ]] || { print -u2 "android_sdk_swift_tar: $pkg: expected one top-level directory, found ${#top}"; exit 1; }

    if [[ -e $dest ]]; then
        mv "$dest" "$work/old-${pkg//[^A-Za-z0-9.]/_}"
    fi
    mkdir -p "${dest:h}"
    mv "$top[1]" "$dest"
    xsltproc --stringparam path "$pkg" --stringparam os $os --stringparam arch $arch \
        "$package_xsl" "$index" > "$dest/package.xml"
    print -r -- "$pkg $rev: installed in $dest"
done
