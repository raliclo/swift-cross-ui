#!/usr/bin/env bash
# pack.sh: packs the files an upload-swift-tar step names into one .tar.zst with
# swift_tar, for actions/upload-artifact to upload as-is (archive: false).
# Environment: NAME, PATHS (one glob per line, relative to WORKDIR), WORKDIR,
# IF_NO_FILES_FOUND (warn, error or ignore). Writes "file=" and "found=" to
# GITHUB_OUTPUT.
# pack.sh:把 upload-swift-tar 步驟列出的檔案以 swift_tar 打包成一個 .tar.zst,交給
# actions/upload-artifact 原樣上傳(archive: false)。
set -euo pipefail
# bash 3.2 too (macOS /bin/bash): no associative arrays, no globstar. / 也要能在 bash 3.2(macOS /bin/bash)執行。
shopt -s nullglob

out_dir="$RUNNER_TEMP/swift-tar-artifacts"
if [ "$RUNNER_OS" = Windows ]; then out_dir="$(cygpath -u "$RUNNER_TEMP")/swift-tar-artifacts"; fi
mkdir -p "$out_dir"
out="$out_dir/$NAME.tar.zst"

test -n "$WORKDIR" || { echo "::error::$NAME: working-directory is empty (a bare ~ in YAML is null)"; exit 1; }; cd "${WORKDIR/#\~/$HOME}"  # "~" is not expanded inside an input
seen=$'\n'
files=()
while IFS= read -r pattern; do
  pattern="${pattern#"${pattern%%[![:space:]]*}"}"
  pattern="${pattern%"${pattern##*[![:space:]]}"}"
  [ -n "$pattern" ] || continue
  # A pattern is a glob; only newlines separate patterns, so a space in a name is kept.
  # 每行是一個 glob;只以換行分隔，名稱中的空格會保留。
  IFS=$'\n'
  # shellcheck disable=SC2206
  matches=( $pattern )
  unset IFS
  for f in ${matches[@]+"${matches[@]}"}; do  # bash 3.2 with set -u: an empty array is unbound
    [ -e "$f" ] || continue
    case "$seen" in *$'\n'"$f"$'\n'*) ;; *) seen="$seen$f"$'\n'; files+=("$f") ;; esac
  done
done <<< "$PATHS"

if [ "${#files[@]}" -eq 0 ]; then
  case "$IF_NO_FILES_FOUND" in
    error) echo "::error::$NAME: no files match"; exit 1 ;;
    ignore) ;;
    *) echo "::warning::$NAME: no files match; nothing uploaded" ;;
  esac
  echo "found=false" >> "$GITHUB_OUTPUT"
  exit 0
fi

target="$out"
if [ "$RUNNER_OS" = Windows ]; then target="$(cygpath -w "$out")"; fi
swift_tar -c --zstd -f "$target" "${files[@]}"
# The archive is read back before upload: one that swift_tar cannot list is not uploaded.
# 上傳前先讀回：swift_tar 無法列出的封存不上傳。
count=$(swift_tar -t -f "$target" | grep -vc '/$' || true)
echo "$NAME.tar.zst: ${#files[@]} paths, $count files, $(wc -c < "$out" | tr -d ' ') bytes"
echo "found=true" >> "$GITHUB_OUTPUT"
echo "file=$target" >> "$GITHUB_OUTPUT"  # a Windows path on Windows, for upload-artifact
