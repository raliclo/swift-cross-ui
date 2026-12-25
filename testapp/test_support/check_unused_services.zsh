#!/usr/bin/env zsh
# An app that uses none of location, authentication, motion, photos and contacts must not reference their Apple classes. Apple's
# QA1937 asks for a purpose string where an app holds CLLocationManager's authorization calls, "including
# in all of your third party libraries", so a reference here costs every SwiftCrossUI app one. That is
# why the features are the modules SwiftCrossUILocation, -Authentication, -Motion, -Photos and -Contacts.
#
#   zsh testapp/test_support/check_unused_services.zsh BINARY|APP... [--uses CLASS BINARY|APP]...
#
# Each BINARY, or the executable in APP, is read with `nm -u`, every architecture of it. It fails when
# one of the classes below is undefined in it, which is how a reference to a framework's class looks.
# `--uses CLASS` is the control: that app does use CLASS, and the check fails if it cannot see it, as
# it would in a stripped or a wrong file. For example, after compile.zsh has built the three:
#   zsh testapp/test_support/check_unused_services.zsh testapp/output/P2 testapp/output/P2-ios.app \
#       --uses CLLocationManager testapp/output/P147 --uses LAContext testapp/output/P148
#
# 沒有用到位置、驗證、動作感測、照片與聯絡人的 app 不可以引用它們的 Apple 類別。Apple 的 QA1937 要求含有 CLLocationManager 授權呼叫的 app 提供用途說明，「包括所有
# 第三方函式庫」,所以這裡的一個引用會讓每個 SwiftCrossUI app 多付一份代價。這就是這些功能各自成為 SwiftCrossUILocation、-Authentication、
# -Motion、-Photos 與 -Contacts 模組的原因。對每個 BINARY(或 APP 裡的執行檔)的每種架構以 `nm -u` 讀取；下列類別只要有一個是未定義符號就失敗，
# 對框架類別的引用就是這個樣子。`--uses CLASS` 是對照組：那個 app 確實使用 CLASS,檢查看不到它就失敗，例如檔案已被剝除符號或拿錯了檔案。
set -u
if (( $# == 0 )) || [[ "$1" == "--help" || "$1" == "-h" ]]; then
    sed -n '2,16p' "${0:A}" | sed 's/^# \{0,1\}//'
    exit $(( $# == 0 ? 64 : 0 ))
fi
classes=(CLLocationManager CLLocation LAContext CMMotionManager PHPickerViewController PHPickerConfiguration CNContactStore CNContact CNContactPicker CNContactPickerViewController AVCaptureSession UIImagePickerController)
failures=0 checked=0

executable() { # BINARY or APP -> the file nm can read
    if [[ -d "$1" ]]; then
        local plist="$1/Info.plist" folder="$1"
        [[ -f "$1/Contents/Info.plist" ]] && plist="$1/Contents/Info.plist" folder="$1/Contents/MacOS"
        print -r -- "$folder/$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$plist" 2>/dev/null)"
    else
        print -r -- "$1"
    fi
}
undefined() { nm -arch "$2" -u "$1" 2>/dev/null | sed 's/^ *//'; }

while (( $# > 0 )); do
    used=""
    if [[ "$1" == "--uses" ]]; then
        (( $# >= 3 )) || { print -u2 "--uses needs a class and an app"; exit 64; }
        used="$2"; shift 2
    fi
    file="$(executable "$1")"; shift
    archs=(${=$(lipo -archs "$file" 2>/dev/null)})
    if (( ${#archs} == 0 )); then
        print "::error::$file is not a Mach-O file"; failures=$((failures + 1)); continue
    fi
    for arch in $archs; do
        checked=$((checked + 1))
        symbols="$(undefined "$file" "$arch")"
        found=()
        for class in $classes; do
            grep -qx "_OBJC_CLASS_\$_$class" <<< "$symbols" && found+=($class)
        done
        if [[ -n "$used" ]]; then
            if (( ${found[(Ie)$used]} )); then
                print "ok: $file ($arch) uses $used, and the check sees it"
            else
                print "::error::$file ($arch) uses $used, but nm -u does not show it: this check is blind"
                failures=$((failures + 1))
            fi
        elif (( ${#found} > 0 )); then
            print "::error::$file ($arch) uses none of these services, but references: $found"
            failures=$((failures + 1))
        else
            print "ok: $file ($arch) references none of: $classes"
        fi
    done
done
print "$checked architectures checked, $failures failed"
exit $(( failures > 0 ))
