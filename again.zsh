# The API 37 image still restarts now and then: each part on its own, up to four tries.
mkdir -p testapp/output
failed=0
for part in "P149 choose" "P149 wrong"; do
    for try in {1..2}; do
        print "######## $part, try $try"
        zsh boot-fix.zsh || continue
        PICKER_ONLY=${part#* } zsh testapp/test_support/p149_p150_android.zsh ${part% *} && { print "######## $part passed on try $try"; continue 2; }
    done
    failed=1
done
exit $failed
