#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# KUAL action: Run VeraDroid Mini diagnostics & repair (and upload logs if online).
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
SYS=/mnt/base-us/system/veradroid-mini
SHM=/dev/shm/veradroid-mini
DOC=/mnt/us/documents
REPAIR_URL=${MINI_REPAIR_URL:-https://veradroid.wenjin.jp/static/VeraDroid-Mini-Repair.sh}

_tmp="/tmp/veradroid-mini-repair.sh"
if command -v curl >/dev/null 2>&1; then
    for _tls in "" "-k"; do
        if curl -fsSL $_tls --speed-time 20 --speed-limit 1024 --connect-timeout 10 --max-time 60 "$REPAIR_URL" -o "$_tmp.part" && [ -s "$_tmp.part" ] && sh -n "$_tmp.part"; then
            mv -f "$_tmp.part" "$_tmp"
            chmod 755 "$_tmp"
            exec sh "$_tmp"
        fi
    done
    rm -f "$_tmp.part"
fi

# 下载不到再用 Kindle 里留着的：先用随程序装的那份（版本和装着的 Mini 一致），书库里的可能是很久以前拷进去的
for _cand in "$VD/entries/VeraDroid-Mini-Repair.sh" "$DOC/VeraDroid-Mini-Repair.sh" "/mnt/base-us/documents/VeraDroid-Mini-Repair.sh"; do
    if [ -f "$_cand" ]; then
        exec sh "$_cand"
    fi
done

# Offline inline fallback repair
[ -f "$VD/boot/stop.sh" ] && sh "$VD/boot/stop.sh" >/dev/null 2>&1 || true
rm -rf "$SHM" /tmp/veradroid-mini-stop.pid 2>/dev/null || true
swapoff "$SYS/vdswap.img" 2>/dev/null || true
grep -q " $SYS " /proc/mounts 2>/dev/null && { umount "$SYS" 2>/dev/null || umount -l "$SYS" 2>/dev/null || true; }
mkdir -p "$VD/state" 2>/dev/null || true
echo 0 > "$VD/state/boot-fail-count" 2>/dev/null || true
touch "$VD/state/boot-kindle-once" 2>/dev/null || true
if command -v eips >/dev/null 2>&1; then
    eips -c >/dev/null 2>&1 || true
    eips 1 4 "VeraDroid Mini inline repair done (offline)." >/dev/null 2>&1 || true
fi
sleep 5
exit 0
