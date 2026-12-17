#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# KUAL entry wrapper for VeraDroid Mini Unified Manager
# 选用哪一份管理器：插件自带的优先，它不认识这次的参数时才用装在 Kindle 上的（见下）。
PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH; export PATH
case "$0" in */*) SELF_DIR=${0%/*} ;; *) SELF_DIR=. ;; esac
# 不是 root（KUAL 用框架用户跑）：先找一个真能给 root 的 su（su -c 'id -u' 得 0），再 exec 过去，退出码原样带回。
# 以前是 `su -c ... && exit 0`，管理器自己失败（比如更新失败返回 1）也被当成“这个 su 不行”，换下一个 su 再跑一遍，最后还画“需要 root”盖掉真正的错误。
if [ "$(id -u 2>/dev/null)" != 0 ]; then
    if [ -z "${VD_MGR_SU:-}" ]; then
        SELF=$0; case "$SELF" in /*) ;; *) SELF="$(pwd)/$SELF" ;; esac
        q=; for a in "$@"; do q="$q '$(printf '%s' "$a" | sed "s/'/'\\\\''/g")'"; done
        for su in /var/local/mkk/su /var/local/kmc/bin/su /var/local/kmc/kindlehf/bin/su /usr/bin/su /bin/su; do
            [ -x "$su" ] || continue
            [ "$("$su" -c 'id -u' </dev/null 2>/dev/null)" = 0 ] || continue   # 能跑但不给 root 的 su 跳过
            exec "$su" -c "VD_MGR_SU=1 sh '$SELF'$q" </dev/null
        done
    fi
    eips 1 2 "VeraDroid Mini manager: root needed (is the jailbreak active?)" >/dev/null 2>&1; sleep 6; exit 1
fi
supports() { # 管理器文件 参数
    [ -r "$1" ] || return 1
    [ -z "${2:-}" ] && return 0
    grep -q -e "$2)" -e "$2|" "$1" 2>/dev/null
}
# 插件自带的那份优先：没有哪个安装器会更新 veradroid/manager/ 里的副本，那里的只可能是更旧的（1.0.0 点一下就彻底卸载、在线更新卡死）。
# 自带的不认识这个参数（插件比装着的旧）才用装在 Kindle 上的。
for m in "$SELF_DIR/../veradroid-mini-manager.sh" "$SELF_DIR/veradroid-mini-manager-core.sh" "$SELF_DIR/../../../veradroid-mini-manager.sh" \
         /mnt/base-us/veradroid-mini/manager/veradroid-mini-manager.sh /mnt/us/veradroid-mini/manager/veradroid-mini-manager.sh; do
    supports "$m" "${1:-}" && exec /bin/sh "$m" "$@"
done
for m in "$SELF_DIR/../veradroid-mini-manager.sh" /mnt/base-us/veradroid-mini/manager/veradroid-mini-manager.sh; do
    [ -r "$m" ] && exec /bin/sh "$m" "$@"
done
echo "veradroid-mini-manager.sh not found" >&2
eips 1 2 "VeraDroid Mini manager: script missing, reinstall the KUAL plugin" >/dev/null 2>&1
exit 1
