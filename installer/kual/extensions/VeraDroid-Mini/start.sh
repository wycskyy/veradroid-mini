#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# KUAL action: Launch VeraDroid Mini.
trap '' PIPE
PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH
export PATH

# 有的越狱 KUAL 用框架用户（不是 root）跑菜单命令：找一个真能给 root 的 su（su -c 'id -u' 得 0），exec 过去只跑一次，退出码原样带回
# （同完整版 KUAL 插件；以前用 /tmp 里的标记文件判断“重跑起来没有”，root 建的标记普通用户删不掉会留下）。VD_MINI_SU 防止来回套。
if [ "$(id -u 2>/dev/null)" != 0 ]; then
    if [ -z "${VD_MINI_SU:-}" ]; then
        _self=$0; case "$_self" in /*) ;; *) _self="$(pwd)/$_self" ;; esac
        for _su in /var/local/mkk/su /var/local/kmc/bin/su /var/local/kmc/kindlehf/bin/su /usr/bin/su /bin/su; do
            [ -x "$_su" ] || continue
            [ "$("$_su" -c 'id -u' </dev/null 2>/dev/null)" = 0 ] || continue
            exec "$_su" -c "VD_MINI_SU=1 sh '$_self'" </dev/null
        done
    fi
    if command -v eips >/dev/null 2>&1; then
        eips -c >/dev/null 2>&1 || true
        eips 1 4 "VeraDroid Mini needs root: KUAL runs it as a normal user." >/dev/null 2>&1 || true
        eips 1 6 "Re-run the jailbreak hotfix, or use the library entries." >/dev/null 2>&1 || true
    fi
    sleep 6
    exit 1
fi

VD=/mnt/base-us/veradroid-mini
[ -f "$VD/boot/veradroid.sh" ] || VD=/mnt/us/veradroid-mini
if [ ! -f "$VD/boot/veradroid.sh" ]; then
    if command -v eips >/dev/null 2>&1; then
        eips -c >/dev/null 2>&1 || true
        eips 1 4 "VeraDroid Mini is not installed yet. Tap Install first." >/dev/null 2>&1 || true
    fi
    sleep 5
    exit 1
fi

export VD
if command -v setsid >/dev/null 2>&1; then
    setsid sh "$VD/boot/veradroid.sh" </dev/null >/dev/null 2>&1 &
else
    nohup sh "$VD/boot/veradroid.sh" </dev/null >/dev/null 2>&1 &
fi
sleep 1
exit 0
