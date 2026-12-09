# SPDX-License-Identifier: GPL-3.0-or-later
# 大招 2：超低内存机型（< 400 MB RAM，如 KPW2 / KT2 256 MB）在运行 VeraDroid Mini 时
# 临时停止/暂停非必要亚马逊商店/同步后台守护进程，腾出宝贵物理内存与 CPU，退出时无损恢复。
# 严禁触碰：powerd、wifid、wifim、lipc、dbus、udevd、sshd、dropbear、cmd、kb、kual、upstart、lab126_gui、appmgrd、X、vdkaf。
# 注意：fastmetrics 绝不可 SIGSTOP（会导致 powerd 同步 LIPC 卡死 64s），仅允许通过 upstart 干净 stop/start。

HOST_AMAZON_UPSTART_SVCS="stored phd tmd todo dcm whisperd fastmetrics contentpackd scanner"
HOST_AMAZON_SIGSTOP_PROCS="phd dcm whisperd contentpackd"

host_amazon_should_pause() {
    case "${HOST_AMAZON_PAUSE:-auto}" in
        0|off|false) return 1 ;;
        1|on|true)   return 0 ;;
    esac
    _hap_mt=$(awk '/^MemTotal:/{print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)
    case "$_hap_mt" in ''|*[!0-9]*) return 1 ;; esac
    [ "$_hap_mt" -gt 0 ] && [ "$_hap_mt" -lt 409600 ]
}

host_amazon_is_protected() {
    case "$1" in
        powerd|wifid|wifim|lipc*|dbus*|udevd|sshd|dropbear|cmd|kb|kual|upstart|init|lab126_gui|appmgrd|X|Xorg|vdkaf)
            return 0 ;;
    esac
    return 1
}

host_amazon_pause() {
    host_amazon_should_pause || return 0
    [ -n "${W:-}" ] || W=/dev/shm/veradroid-mini
    mkdir -p "$W" 2>/dev/null || true
    _hap_rec="$W/amazon_paused"
    # Idempotent: if already paused in this run, do not overwrite the recorded state
    [ -s "$_hap_rec" ] && return 0
    : > "$_hap_rec.tmp" 2>/dev/null || return 0
    _hap_n=0

    # 1. Cleanly stop running Upstart jobs (safe for fastmetrics, stored, tmd, todo, scanner, etc.)
    if command -v status >/dev/null 2>&1 && command -v stop >/dev/null 2>&1; then
        for _svc in $HOST_AMAZON_UPSTART_SVCS; do
            host_amazon_is_protected "$_svc" && continue
            [ -f "/etc/upstart/${_svc}.conf" ] || [ -f "/etc/init/${_svc}.conf" ] || continue
            case "$(status "$_svc" 2>/dev/null || true)" in
                *start/running*)
                    if stop "$_svc" >/dev/null 2>&1; then
                        echo "svc:$_svc" >> "$_hap_rec.tmp"
                        _hap_n=$((_hap_n + 1))
                    fi ;;
            esac
        done
    fi

    # 2. SIGSTOP remaining non-LIPC-blocking store/sync daemons (NEVER fastmetrics or protected daemons)
    for _proc in $HOST_AMAZON_SIGSTOP_PROCS; do
        host_amazon_is_protected "$_proc" && continue
        for _pid in $(pidof "$_proc" 2>/dev/null || true); do
            [ -n "$_pid" ] && [ "$_pid" != "$$" ] || continue
            _comm=$(cat "/proc/$_pid/comm" 2>/dev/null || true)
            host_amazon_is_protected "$_comm" && continue
            if kill -STOP "$_pid" 2>/dev/null; then
                echo "pid:${_pid}:${_proc}" >> "$_hap_rec.tmp"
                _hap_n=$((_hap_n + 1))
            fi
        done
    done

    if [ "$_hap_n" -gt 0 ]; then
        mv -f "$_hap_rec.tmp" "$_hap_rec" 2>/dev/null || true
        type t >/dev/null 2>&1 && t "host_trim: paused $_hap_n non-essential Amazon daemon(s)" || true
    else
        rm -f "$_hap_rec.tmp" 2>/dev/null || true
    fi
    return 0
}

host_amazon_resume() {
    [ -n "${W:-}" ] || W=/dev/shm/veradroid-mini
    _hap_rec="$W/amazon_paused"
    [ -f "$_hap_rec" ] || return 0
    _hap_r=0
    while IFS= read -r _ent || [ -n "$_ent" ]; do
        case "$_ent" in
            svc:*)
                _svc=${_ent#svc:}
                [ -n "$_svc" ] && command -v start >/dev/null 2>&1 && start "$_svc" >/dev/null 2>&1 && _hap_r=$((_hap_r + 1)) || true ;;
            pid:*)
                _rest=${_ent#pid:}
                _pid=${_rest%%:*}
                _want=${_rest#*:}
                if [ -n "$_pid" ] && kill -0 "$_pid" 2>/dev/null; then
                    _cur=$(cat "/proc/$_pid/comm" 2>/dev/null || true)
                    if [ -z "$_cur" ] || [ "$_cur" = "$_want" ]; then
                        kill -CONT "$_pid" 2>/dev/null && _hap_r=$((_hap_r + 1)) || true
                    fi
                fi ;;
        esac
    done < "$_hap_rec"
    rm -f "$_hap_rec" 2>/dev/null || true
    [ "$_hap_r" -gt 0 ] && type t >/dev/null 2>&1 && t "host_trim: resumed $_hap_r Amazon daemon(s)" || true
    return 0
}
