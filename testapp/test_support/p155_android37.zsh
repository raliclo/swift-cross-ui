#!/usr/bin/env zsh
# P155 on API 37, where Android has Continue On (p155_android.zsh, up to three tries: the image without a GPU still restarts
# now and then). / 在有 Continue On 的 API 37 上執行 P155(p155_android.zsh,最多三次：沒有 GPU 的映像仍偶爾會重啟)。
here="${0:A:h}"
for try in 1 2 3; do
    print "######## try $try"
    zsh "$here/android37_steady.zsh" && zsh "$here/p155_android.zsh" && exit 0
done
exit 1
