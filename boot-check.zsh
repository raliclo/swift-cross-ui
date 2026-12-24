for i in {1..16}; do
    sleep 15
    print "$((i * 15)) s: pm $(adb shell pm path android 2>&1 | tr -d '\r' | head -1) pid $(adb shell pidof system_server | tr -d '\r')"
done
adb shell cmd package query-activities --brief -a android.provider.action.PICK_CONTACTS 2>&1 | head -8
print "== crash buffer"; adb logcat -d -b crash | head -70
print "== why"; adb logcat -d | grep -E "FATAL|Watchdog|WATCHDOG|SIGABRT|Zygote.*exit|FATAL EXCEPTION|system_server.*crash" | head -30
adb shell ls -t /data/anr /data/tombstones 2>&1 | head
true
