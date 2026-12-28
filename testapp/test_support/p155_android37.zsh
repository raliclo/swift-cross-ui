#!/usr/bin/env zsh
# P155 on API 37, where Android has Continue On: p155_android.zsh once the emulator image stays up (android37_steady.zsh).
# 在有 Continue On 的 API 37 上執行 P155:等模擬器映像維持運作(android37_steady.zsh)後執行 p155_android.zsh。
here="${0:A:h}"
zsh "$here/android37_steady.zsh" && zsh "$here/p155_android.zsh"
