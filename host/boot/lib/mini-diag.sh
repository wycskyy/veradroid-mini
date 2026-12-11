# SPDX-License-Identifier: GPL-3.0-or-later
# One-click diagnostic log collector & uploader for VeraDroid Mini.
# Triggered via `diag` command from MiniPanelActivity (cmd.sh).
# Writes result to $X/ctl/diag.res as:
#   OK:<uploaded-id>
#   ERR:<short-reason>

MINI_DIAG_URL="https://veradroid.wenjin.jp/api/diag/upload"

# 诊断上传只发匿名 ID：保留前 6 位（机型代码，用来认机型），其余换成加盐哈希。以前直接发完整序列号（2026-12-07 审计）
vd_diag_anon_id() {
    _va_r=$1
    case "$_va_r" in ''|unknown|mini-unknown) printf '%s\n' "$_va_r"; return 0 ;; esac
    [ "${#_va_r}" -le 8 ] && { printf '%s\n' "$_va_r"; return 0; }
    _va_h=$(printf 'veradroid-diag:%s' "$_va_r" | sha256sum 2>/dev/null | cut -c1-10)
    [ -n "$_va_h" ] || _va_h=$(printf 'veradroid-diag:%s' "$_va_r" | md5sum 2>/dev/null | cut -c1-10)
    [ -n "$_va_h" ] || _va_h=x
    printf '%s%s\n' "$(printf '%s' "$_va_r" | cut -c1-6)" "$_va_h"
}
mini_diag_write_res() {
    [ -n "${X:-}" ] && [ -d "$X/ctl" ] || return 0
    _md_tmp="$X/ctl/diag.res.tmp.$$"
    printf '%s\n' "$1" > "$_md_tmp" 2>/dev/null \
        && chmod 644 "$_md_tmp" 2>/dev/null \
        && mv -f "$_md_tmp" "$X/ctl/diag.res" 2>/dev/null \
        || rm -f "$_md_tmp" 2>/dev/null
}

mini_diag_upload() {
    _md_stage=$(mktemp -d /tmp/mini-diag.XXXXXX 2>/dev/null) || {
        mini_diag_write_res "ERR:mktemp failed"
        return 1
    }
    _md_tgz="/tmp/mini-diag-$$.tgz"
    rm -f "$_md_tgz" 2>/dev/null || true

    # 1. Host logs
    for _md_lf in "$SYS/veradroid.log" "$VD/logs/veradroid.log"; do
        if [ -r "$_md_lf" ]; then
            tail -c 524288 "$_md_lf" > "$_md_stage/veradroid.log" 2>/dev/null || true
            break
        fi
    done
    for _md_ll in "$SYS/veradroid-last.log" "$VD/logs/veradroid-last.log" "$TDIR/veradroid-last.log"; do
        if [ -n "$_md_ll" ] && [ -r "$_md_ll" ]; then
            tail -c 307200 "$_md_ll" > "$_md_stage/veradroid-last.log" 2>/dev/null || true
            break
        fi
    done
    [ -r "$VD/logs/start.log" ] && tail -c 131072 "$VD/logs/start.log" > "$_md_stage/start.log" 2>/dev/null || true
    [ -r "$W/input.log" ] && tail -c 131072 "$W/input.log" > "$_md_stage/input.log" 2>/dev/null || true
    [ -r "$W/input.err" ] && tail -c 65536 "$W/input.err" > "$_md_stage/input.err" 2>/dev/null || true
    [ -r "$W/epd.log" ] && tail -c 262144 "$W/epd.log" > "$_md_stage/epd.log" 2>/dev/null || true
    [ -r "$VD/state/boot-fail.log" ] && tail -c 65536 "$VD/state/boot-fail.log" > "$_md_stage/boot-fail.log" 2>/dev/null || true
    for _md_bs in $(ls -t "$VD/state"/boot-stall-*.txt 2>/dev/null | head -n 3); do
        [ -r "$_md_bs" ] && tail -c 131072 "$_md_bs" > "$_md_stage/$(basename "$_md_bs")" 2>/dev/null || true
    done
    for _md_ls in "$VD/last-stop.log" "$VD/logs/last-stop.log" /tmp/veradroid-mini-stop.log; do
        if [ -r "$_md_ls" ]; then
            tail -c 65536 "$_md_ls" > "$_md_stage/last-stop.log" 2>/dev/null || true
            break
        fi
    done
    # 回到 Kindle 的过程：stop.sh 自己的日志（/tmp，重启就没了）和冷启动那几步（USB 存储里，长按重启后还在；#116）
    [ -r /tmp/veradroid-mini-stop.log ] && tail -c 131072 /tmp/veradroid-mini-stop.log > "$_md_stage/stop-run.log" 2>/dev/null || true
    [ -r "$VD/logs/kindle-return.log" ] && tail -c 32768 "$VD/logs/kindle-return.log" > "$_md_stage/kindle-return.log" 2>/dev/null || true
    # 进出屏保的详细记录（锁屏后解不开时看它：powerd 每次轮询到的状态、核对补做；#192）
    for _sl in sleep.log.1 sleep.log; do [ -r "$VD/logs/$_sl" ] && tail -c 32768 "$VD/logs/$_sl" > "$_md_stage/$_sl" 2>/dev/null || true; done
    [ -r /proc/last_kmsg ] && tail -c 262144 /proc/last_kmsg > "$_md_stage/last_kmsg.txt" 2>/dev/null || true
    if [ -d /sys/fs/pstore ]; then
        for _md_ps in /sys/fs/pstore/*; do
            [ -f "$_md_ps" ] && [ -r "$_md_ps" ] && [ -s "$_md_ps" ] || continue
            mkdir -p "$_md_stage/pstore" 2>/dev/null || true
            tail -c 131072 "$_md_ps" > "$_md_stage/pstore/$(basename "$_md_ps")" 2>/dev/null || true
        done
    fi

    # 2. Kernel & host system snapshot
    dmesg 2>&1 | tail -n 500 > "$_md_stage/dmesg.txt" 2>/dev/null || true
    {
        echo "=== free -m ==="
        free -m 2>&1 || true
        echo ""
        echo "=== /proc/swaps ==="
        cat /proc/swaps 2>&1 || true
        echo ""
        echo "=== /proc/meminfo ==="
        cat /proc/meminfo 2>&1 || true
    } > "$_md_stage/meminfo.txt" 2>/dev/null || true
    (ps -w 2>/dev/null || ps 2>/dev/null) > "$_md_stage/ps.txt" 2>/dev/null || true
    {
        echo "=== uname -a ==="
        uname -a 2>&1 || true
        echo "=== prettyversion ==="
        cat /etc/prettyversion.txt 2>&1 || true
        echo "=== model / submodel / version ==="
        printf 'model=%s submodel=%s version=%s\n' \
            "$(cat "$SYS/model" 2>/dev/null || echo unknown)" \
            "$(type model_sub >/dev/null 2>&1 && model_sub 2>/dev/null || echo unknown)" \
            "$(cat "$VD/build" 2>/dev/null || cat "$SYS/version" 2>/dev/null || cat "$VD/version" 2>/dev/null || echo 0.1.0)"
        # 实际装的版本和启动包里的辅助程序（2026-12-10：KT5 诊断看不出 bin/vdminipanel 为什么不在、是哪个版本）
        echo "=== build / bin ==="
        echo "build=$(cat "$VD/build" 2>/dev/null) ministub=$(ls -la "$SYS/apks/MiniStub.apk" 2>/dev/null | awk '{print $5}')"
        ls -la "$VD/bin" 2>&1 || true
        echo "=== df -h ==="
        df -h /mnt/base-us "$SYS" 2>&1 || true
        # 系统盘被谁占了（反馈“每次升级后剩余空间变小”时要看）：顶层、data 下、应用和 dalvik-cache 各取最大的几项，单位 KB
        echo "=== du \$SYS (KB) ==="
        if [ -d "$SYS/data" ]; then
            { du -sk "$SYS"/* "$SYS"/.[!.]* 2>/dev/null | sort -rn | head -12
              echo "--- data"; du -sk "$SYS"/data/* "$SYS"/data/.[!.]* 2>/dev/null | sort -rn | head -12
              echo "--- data/app + dalvik-cache"; du -sk "$SYS"/data/app/* "$SYS"/data/dalvik-cache/* 2>/dev/null | sort -rn | head -10
              echo "--- data/data"; du -sk "$SYS"/data/data/* 2>/dev/null | sort -rn | head -8
              echo "--- data/media/0"; du -sk "$SYS"/data/media/0/* "$SYS"/data/media/0/.[!.]* 2>/dev/null | sort -rn | head -8
            } 2>&1 | head -60
        fi
        echo "=== settings ==="
        [ -r "$X/settings" ] && cat "$X/settings" 2>/dev/null || true
    } > "$_md_stage/sysinfo.txt" 2>/dev/null || true

    # 2b. 崩溃 / 无响应记录：Mini 开机后为了省电把 logd 停了（afterboot.sh [energy]），诊断里的 logcat 一直是 "logcat read failure"，
    # 用户报“微信读书闪退 / 进不去”时什么证据都没有（2026-12-10 KPW3 / KPW4 / K7 多人）。system_server 把每次应用崩溃 / ANR 写进
    # /data/system/dropbox，原生崩溃写 tombstone，都不靠 logd：宿主直接从系统盘上拷最近的几份（Android 冻着也能拷）
    if [ -d "$SYS/data/system/dropbox" ]; then
        mkdir -p "$_md_stage/dropbox" 2>/dev/null
        for _md_f in $(ls -t "$SYS/data/system/dropbox" 2>/dev/null | grep -E '^((data_app|system_app)_(crash|anr|native_crash)|system_server_(crash|anr|watchdog|wtf)|SYSTEM_TOMBSTONE)@' | head -n 12); do
            cp "$SYS/data/system/dropbox/$_md_f" "$_md_stage/dropbox/" 2>/dev/null || true
        done
        ls -lt "$SYS/data/system/dropbox" 2>/dev/null | head -n 40 > "$_md_stage/dropbox/index.txt"
    fi
    [ -f "$SYS/data/anr/traces.txt" ] && tail -n 600 "$SYS/data/anr/traces.txt" > "$_md_stage/anr-traces.txt" 2>/dev/null
    if [ -d "$SYS/data/tombstones" ]; then
        mkdir -p "$_md_stage/tombstones" 2>/dev/null
        for _md_f in $(ls -t "$SYS/data/tombstones" 2>/dev/null | head -n 3); do
            head -c 65536 "$SYS/data/tombstones/$_md_f" > "$_md_stage/tombstones/$_md_f" 2>/dev/null || true
        done
    fi

    # 3. Android container snapshot (best-effort, bounded timeout)
    _md_pid=$(cat "$W/pid" 2>/dev/null || true)
    if [ -n "$_md_pid" ] && kill -0 "$_md_pid" 2>/dev/null && [ ! -f "$W/frozen" ] && [ ! -f "$W/saver_frozen" ]; then
        P=$_md_pid
        if type vd_in >/dev/null 2>&1 && type vd_timeout >/dev/null 2>&1; then
            vd_timeout 15 $(vd_in) /system/bin/logcat -d -t 400 > "$_md_stage/logcat.txt" 2>&1 || true
            vd_timeout 15 $(vd_in) /system/bin/dumpsys meminfo > "$_md_stage/dumpsys-meminfo.txt" 2>&1 || true
        fi
    fi

    # 4. Pack tarball
    if ! tar -czf "$_md_tgz" -C "$_md_stage" . 2>/dev/null || [ ! -s "$_md_tgz" ]; then
        rm -rf "$_md_stage" "$_md_tgz" 2>/dev/null || true
        mini_diag_write_res "ERR:pack failed"
        type t >/dev/null 2>&1 && t "mini-diag: tar pack failed"
        return 1
    fi
    rm -rf "$_md_stage" 2>/dev/null || true

    # 5. Metadata (strictly matches /api/diag/upload validation)
    _md_subm=""
    type model_sub >/dev/null 2>&1 && _md_subm=$(model_sub 2>/dev/null || true)
    [ -n "$_md_subm" ] || _md_subm=$(cat "$SYS/model" 2>/dev/null || cat "$VD/state/model" 2>/dev/null || echo unknown)
    _md_model=$(printf 'mini-%s' "$_md_subm" | tr -cd 'A-Za-z0-9_.-' | cut -c1-32)
    [ -n "$_md_model" ] || _md_model="mini-unknown"

    _md_ver=$(cat "$VD/build" 2>/dev/null || cat "$SYS/version" 2>/dev/null || cat "$VD/version" 2>/dev/null || echo "0.1.0")   # build（0.4.x）优先
    _md_ver=$(printf '%s' "$_md_ver" | tr -cd 'A-Za-z0-9_.-' | cut -c1-32)
    [ -n "$_md_ver" ] || _md_ver="0.1.0"

    _md_did=""
    [ -r "$SYS/device-id" ] && _md_did=$(cat "$SYS/device-id" 2>/dev/null | tr -cd 'A-Za-z0-9._-' | cut -c1-40)
    if [ -z "$_md_did" ] && [ -r /proc/usid ]; then
        _md_did=$(cut -c1-16 /proc/usid 2>/dev/null | tr -cd 'A-Za-z0-9._-')
    fi
    [ -n "$_md_did" ] || _md_did="mini-unknown"
    _md_did=$(vd_diag_anon_id "$_md_did")

    # Optional network.conf overrides
    _md_co=""
    _md_nc="/mnt/base-us/veradroid-mini/network.conf"
    if [ -f "$_md_nc" ] && [ ! -L "$_md_nc" ]; then
        while IFS= read -r _md_l || [ -n "$_md_l" ]; do
            _md_l=$(printf '%s' "$_md_l" | tr -d '\r')
            case "$_md_l" in
                VD_PROXY=*) _md_v=$(printf '%s' "${_md_l#VD_PROXY=}" | sed 's/^[" ]*//; s/[" ]*$//'); case "$_md_v" in ''|*[!A-Za-z0-9._:/@-]*) ;; *) _md_co="$_md_co -x $_md_v" ;; esac ;;
                VD_IP=*)    _md_v=$(printf '%s' "${_md_l#VD_IP=}"    | sed 's/^[" ]*//; s/[" ]*$//'); case "$_md_v" in ''|*[!0-9.]*) ;; *) _md_co="$_md_co --resolve veradroid.wenjin.jp:443:$_md_v --resolve veradroid.wenjin.jp:80:$_md_v" ;; esac ;;
                VD_DNS=*)   _md_v=$(printf '%s' "${_md_l#VD_DNS=}"   | sed 's/^[" ]*//; s/[" ]*$//'); case "$_md_v" in ''|*[!0-9.,]*) ;; *) _md_co="$_md_co --dns-servers $_md_v" ;; esac ;;
            esac
        done < "$_md_nc"
    fi

    _md_sz=$(stat -c %s "$_md_tgz" 2>/dev/null || wc -c < "$_md_tgz" 2>/dev/null | tr -d ' ')
    _md_rc=0; _md_resp=""; _md_file=""; _md_try=0; _md_insec=""
    while [ $_md_try -lt 2 ]; do
        _md_try=$((_md_try + 1))
        _md_rc=0
        _md_resp=$(curl $_md_co $_md_insec -sS --connect-timeout 15 --max-time 60 -H "Expect:" \
            -w '\nhttp=%{http_code}' \
            -F "file=@$_md_tgz" \
            -F "model=$_md_model" \
            -F "version=$_md_ver" \
            -F "device_id=$_md_did" \
            "$MINI_DIAG_URL" 2>&1) || _md_rc=$?
        _md_file=$(printf '%s' "$_md_resp" | sed -n 's/.*"file" *: *"\([A-Za-z0-9._-]\{1,80\}\)".*/\1/p' | head -n 1)
        [ -n "$_md_file" ] && break
        if { [ "$_md_rc" = 60 ] || [ "$_md_rc" = 77 ]; } && [ -z "$_md_insec" ]; then
            _md_insec="-k"
            continue
        fi
        [ $_md_try -lt 2 ] && sleep 2
    done
    rm -f "$_md_tgz" 2>/dev/null || true

    if [ -n "$_md_file" ]; then
        mini_diag_write_res "OK:$_md_file"
        type t >/dev/null 2>&1 && t "mini-diag: uploaded $_md_file (${_md_sz:-0}B, model=$_md_model${_md_insec:+, tls-fallback})"
        return 0
    fi

    _md_err=$(printf '%s' "$_md_resp" | tr '\r\n' ' ' | tr -cd 'A-Za-z0-9 .:=,_/()-' | cut -c1-100)
    [ -n "$_md_err" ] || _md_err="curl rc=$_md_rc"
    mini_diag_write_res "ERR:$_md_err"
    type t >/dev/null 2>&1 && t "mini-diag: upload failed (rc=$_md_rc, ${_md_sz:-0}B): $_md_err"
    return 1
}
