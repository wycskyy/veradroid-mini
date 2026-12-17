#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# KUAL action: Install or update VeraDroid Mini (online or offline).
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
DOC=/mnt/us/documents
BS_URL=${MINI_BOOTSTRAP_URL:-https://veradroid.wenjin.jp/static/bootstrap-mini.sh}
BS_MIRROR=${MINI_BOOTSTRAP_MIRROR:-https://dl.wenjin.jp/static/bootstrap-mini.sh}

lipc-set-prop com.lab126.powerd preventScreenSaver 1 2>/dev/null || true
trap 'lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null || true' EXIT

mkdir -p "$VD/logs" "$VD/tmp" 2>/dev/null || true
B="$VD/tmp/bootstrap-mini.sh"
if command -v eips >/dev/null 2>&1; then
    eips -c >/dev/null 2>&1 || true
    eips 1 4 "Downloading VeraDroid Mini installer..." >/dev/null 2>&1 || true
fi

# 先下载官网最新的安装器；下载不了才用 Kindle 里留着的（留着的可能是很久以前的旧版：2026-12-13 群反馈“每次都从旧版本重装”）
_ok=0
for _u in "$BS_MIRROR" "$BS_URL"; do
    for _tls in "" "-k"; do
        if curl -fsSL $_tls --speed-time 25 --speed-limit 2048 --retry 1 --connect-timeout 15 --max-time 120 "$_u" -o "$B.part" && [ -s "$B.part" ] && sh -n "$B.part"; then
            _ok=1
            break 2
        fi
    done
done

if [ "$_ok" = 1 ]; then
    mv -f "$B.part" "$B"
    chmod 755 "$B"
    exec sh "$B"
fi

rm -f "$B.part"
for _l in "$DOC/VeraDroid-Mini-Install.sh" "$DOC/bootstrap-mini.sh" "/mnt/base-us/documents/bootstrap-mini.sh"; do
    if [ -f "$_l" ]; then
        command -v eips >/dev/null 2>&1 && eips 1 6 "No network: using the installer already on the Kindle" >/dev/null 2>&1
        exec sh "$_l"
    fi
done
if command -v eips >/dev/null 2>&1; then
    eips -c >/dev/null 2>&1 || true
    eips 1 4 "Failed to download bootstrap-mini.sh. Check Wi-Fi or use offline package." >/dev/null 2>&1 || true
fi
sleep 8
exit 1
