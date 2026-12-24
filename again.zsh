adb logcat -d | grep -aoE "P150 (held|PASS|FAIL).*" | sort -u
zsh boot-fix.zsh
adb logcat -c
adb shell am start -W -n dev.swiftcrossui.testapp.p150/dev.swiftcrossui.testapp.MainActivity --es scui_args "'--debug -p150 hold'"
sleep 25
adb logcat -d | grep -aoE "P150 .*" | sort -u
adb logcat -d | grep -aE "contactspicker|intentresolver" | grep START | cut -c1-260
exit 0
