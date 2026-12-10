#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Whole-image auto updater for VeraDroid Mini. Disabled by default (AUTO_UPDATE=0).
# Set AUTO_UPDATE=1 in /mnt/base-us/veradroid-mini/boot/mini-config.conf to opt in.
VD=/mnt/base-us/veradroid-mini
AUTO_UPDATE=0
if [ -f "$VD/boot/mini-config.conf" ]; then
    _au=$(sed -n 's/^[[:space:]]*AUTO_UPDATE=\([^#[:space:]]*\).*/\1/p' "$VD/boot/mini-config.conf" 2>/dev/null | tail -n 1 | tr -d '\r')
    [ -n "$_au" ] && AUTO_UPDATE=$_au
fi
[ "$AUTO_UPDATE" = "1" ] || exit 0
BASE=https://veradroid.wenjin.jp
load_network_conf() {
    [ -f "$1" ] || return 0
    while IFS= read -r _line || [ -n "$_line" ]; do
        _line=$(printf '%s' "$_line" | tr -d '\r')
        case "$_line" in ''|'#'*) continue ;; *=*) ;; *) continue ;; esac
        _k=${_line%%=*}; _v=${_line#*=}
        _k=${_k#export }
        while :; do case "$_k" in ' '*|'	'*) _k=${_k#?} ;; *) break ;; esac; done
        while :; do case "$_k" in *' '|*'	') _k=${_k%?} ;; *) break ;; esac; done
        case "$_k" in VD_PROXY|VD_IP|VD_DNS|VD_DIRECT|VD_MIRROR|BASE) ;; *) continue ;; esac
        while :; do case "$_v" in ' '*|'	'*) _v=${_v#?} ;; *) break ;; esac; done
        while :; do case "$_v" in *' '|*'	') _v=${_v%?} ;; *) break ;; esac; done
        case "$_v" in \"*\") _v=${_v#\"}; _v=${_v%\"} ;; \'*\') _v=${_v#\'}; _v=${_v%\'} ;; esac
        case "$_v" in *[\;\|\&\$\`\(\)\<\>\\\"\'\ \	]*) continue ;; esac
        case "$_k" in
            VD_PROXY)  VD_PROXY=$_v ;;
            VD_IP)     VD_IP=$_v ;;
            VD_DNS)    VD_DNS=$_v ;;
            VD_DIRECT) VD_DIRECT=$_v ;;
            VD_MIRROR) VD_MIRROR=$_v ;;
            BASE)      case "$_v" in http://*|https://*) BASE=$_v ;; esac ;;
        esac
    done < "$1"
}
load_network_conf "$VD/network.conf"
CURL_OPTS=
[ -n "${VD_PROXY:-}" ] && CURL_OPTS="$CURL_OPTS -x $VD_PROXY"
[ -n "${VD_IP:-}" ] && CURL_OPTS="$CURL_OPTS --resolve veradroid.wenjin.jp:443:$VD_IP --resolve veradroid.wenjin.jp:80:$VD_IP"
[ -n "${VD_DNS:-}" ] && CURL_OPTS="$CURL_OPTS --dns-servers $VD_DNS"
curl_do() { curl $CURL_OPTS "$@"; }
# 直链优先（站长 2026-11-19）：元数据和安装器先从直链拿（dl.wenjin.jp：同一台服务器，不经过 Cloudflare），拿不到 / 不像样再走主站。
# dl.wenjin.jp 现在只放行下载路径，这两样回 404，于是退回主站（多一次很快的请求）；放行以后自动走直链。network.conf 里 VD_DIRECT= 关掉
case "$BASE" in https://veradroid.wenjin.jp) DIRECT=${VD_DIRECT-https://dl.wenjin.jp} ;; *) DIRECT=${VD_DIRECT-} ;; esac
# 镜像列表（/api/mirrors）+ 选源 + 失败切换 + 续传：和 bootstrap.sh 同一份代码（下面这一块，tests/dl-resilience-test.sh 逐个比对）。
# VD_DIRECT= 关掉 = 不用镜像、只走主站；VD_DIRECT 写别的地址 = 把它排在服务器给的镜像前面。
TMP=/dev/shm/veradroid-mini-au.$$
vlog() { echo "$(date) auto update: $*" >> "$LOG" 2>/dev/null; }
vp_now() { date +%s; }
# BEGIN vd_mirrors
# ---- 镜像列表 + 选源 + 失败切换 + 续传（入口脚本 / 自动更新用的精简版；docs/download-speed.md）----
# 这一块在 VeraDroid-Update.sh 和各机型的 auto-update.sh 里一字不差，vd_host … vd_pick 这几个函数又和 bootstrap.sh / bootstrap-legacy.sh 里的一字不差
# （tests/dl-resilience-test.sh 逐个比对）：向服务器要镜像列表（/api/mirrors，5 秒超时，要不到用内置默认）、直链优先选源、坏镜像本次不再选。
# 要用到：curl_do、vlog（写日志）、vp_now、$TMP（临时目录，装 dl.bad / dl.pick）、$BASE、$VDM_WHAT（日志里写的文件名）。
VD_SEGS=1; VD_MIN_BPS=${VD_MIN_BPS:-51200}; case "$VD_MIN_BPS" in ''|*[!0-9]*) VD_MIN_BPS=51200 ;; esac
VD_DEF_MIRRORS='"https://dl.wenjin.jp"'; VD_MIRRORS=
vd_host() { v_h=${1#*://}; v_h=${v_h%%/*}; v_h=${v_h##*@}; printf '%s' "${v_h%%:*}"; }
vd_bad() { vd_isbad "$1" || echo "$1" >> "$TMP/dl.bad" 2>/dev/null; rm -f "$TMP/dl.pick"; return 0; }
vd_isbad() { grep -Fxq "$1" "$TMP/dl.bad" 2>/dev/null; }
vd_mirrors_load() { # 元数据 json
    l_j=$(curl_do -fsSL --connect-timeout 3 --max-time 5 "${BASE%/}/api/mirrors?t=$(vp_now)" 2>/dev/null) || l_j=
    if printf '%s' "$l_j" | grep -q '"mirrors"'; then vlog "mirrors: list from the server"; vd_mirrors_from "$l_j"
    else vlog "mirrors: no list from the server, using the metadata / built-in default"; vd_mirrors_from "$1"; fi
}
vd_mirrors_from() { # 元数据 json → VD_MIRRORS（空格分开）
    m_pat='https'; case "$BASE" in http://*) m_pat='https\{0,1\}' ;; esac
    VD_MIRRORS=$( { [ -z "${VD_MIRROR:-}" ] || printf '"%s",' "$VD_MIRROR"
        if printf '%s' "$1" | grep -q '"mirrors"'; then printf '%s' "$1" | tr -d '\n' | sed -n 's/.*"mirrors": *\[\([^]]*\)\].*/\1/p'
        else printf '%s' "$VD_DEF_MIRRORS"; fi; } | tr ',' '\n' \
        | sed -n "s/^[ ]*\"\\($m_pat:\\/\\/[^\" ]*\\)\"[ ]*\$/\\1/p" | head -n 6 | tr '\n' ' ')
    [ -z "$VD_MIRRORS" ] || vlog "mirrors: $VD_MIRRORS"
    return 0
}
vd_cands() { # 主站地址 → 候选地址（每行一个：镜像按顺序在前，主站最后）
    c_k=${1#*://}; c_k=${c_k#*/}; c_k=${c_k%%\?*}; c_n=${c_k##*/}
    for c_m in $VD_MIRRORS; do
        case "$c_m" in *'{name}'*) printf '%s\n' "$c_m" | sed "s|{name}|$c_n|" ;; *) printf '%s\n' "${c_m%/}/$c_k" ;; esac
    done
    printf '%s\n' "$1"
}
vd_pick() {
    p_o=$1; p_best=; p_bs=-1; p_seg=1; p_why=
    for p_u in $(vd_cands "$p_o"); do
        vd_isbad "$(vd_host "$p_u")" && { vlog "probe: $(vd_host "$p_u") skipped (failed earlier in this install)"; continue; }
        p_rc=0; p_w=$(curl_do -sL -o /dev/null -r 0-262143 --connect-timeout 8 --max-time 12 -w '%{http_code} %{size_download} %{time_total}' "$p_u" 2>/dev/null) || { p_rc=$?; p_w="000 0 0"; }
        set -- $p_w
        # 206 = 支持 Range；镜像必须支持（不然多半是错误页 / 跳转页），主站 200 也行（不分段）
        case "$1" in 206) ;; 200) [ "$p_u" = "$p_o" ] || { vlog "probe: $(vd_host "$p_u") -> HTTP 200 (no Range) curl=$p_rc"; continue; } ;; *) vlog "probe: $p_u -> HTTP $1 curl=$p_rc"; continue ;; esac
        p_sp=$(awk -v b="$2" -v t="$3" 'BEGIN { if (t > 0) printf "%d", b / t; else print 0 }')
        vlog "probe: $p_u -> HTTP $1, $2 bytes, $p_sp B/s"
        # 直链优先：镜像够快（或整个小文件都拿到了）就用它，后面的（主站）不测
        if [ "$p_u" != "$p_o" ] && [ "$1" = 206 ] && { [ "$p_sp" -ge "$VD_MIN_BPS" ] || [ "$2" -lt 262144 ]; } 2>/dev/null; then
            p_best=$p_u; p_bs=$p_sp; p_seg=$VD_SEGS; p_why="mirror first"; break
        fi
        if [ "$p_sp" -gt "$p_bs" ] 2>/dev/null; then p_best=$p_u; p_bs=$p_sp; p_seg=1; [ "$1" = 206 ] && p_seg=$VD_SEGS; p_why=fastest; fi
    done
    [ -n "$p_best" ] || { p_best=$p_o; p_seg=0; p_why="nothing answered"; rm -f "$TMP/dl.bad"; }   # 候选都试过了：清掉失败记录，下一轮重新来过   # 都测不通：分段数未知（0），交给真正的下载去报错
    vlog "source: $p_best ($p_why, $p_bs B/s, $p_seg segments)"
    # 记下选了哪个源（第几个候选），小文件（增量更新的部件）在 10 分钟内直接用它，不再一个个测
    p_i=0; for p_u in $(vd_cands "$p_o"); do p_i=$((p_i + 1)); [ "$p_u" = "$p_best" ] && break; done
    echo "$(vp_now) $p_i" > "$TMP/dl.pick" 2>/dev/null || true
    echo "$p_best $p_seg"
}
vdm_sh_ok() { sh -n "$1" 2>/dev/null; }
# vdm_get 主站地址 输出文件 [检查函数]：选源（vd_pick）后按“选中的 → 其余镜像 → 主站”的顺序下，每个源最多 2 次、接着已下好的部分续传（-C -）；
# 完整、非空、检查通过才算成功；某个源失败就记一行 dlfail（域名 / curl 退出码 / 用时，没有路径和用户信息）并换下一个。全部失败时不留半截文件。
vdm_get() {
    g_u=$1; g_o=$2; g_ck=${3:-}; g_first=$(vd_pick "$g_u" | cut -d' ' -f1)
    for g_c in $( { echo "$g_first"; vd_cands "$g_u"; } | awk '!s[$0]++'); do
        g_a=0
        while [ $g_a -lt 2 ]; do
            g_a=$((g_a + 1)); g_t0=$(date +%s); g_rc=0
            curl_do -fsSL --connect-timeout 10 --max-time 120 --speed-limit 1024 --speed-time 30 -C - -o "$g_o" "$g_c" 2>/dev/null || g_rc=$?
            if [ "$g_rc" = 0 ] && [ -s "$g_o" ] && { [ -z "$g_ck" ] || "$g_ck" "$g_o"; }; then
                [ "$g_c" = "$g_u" ] || vlog "$VDM_WHAT from the mirror $(vd_host "$g_c")"; return 0
            fi
            [ "$g_rc" != 0 ] || g_rc=22   # curl 说成功了但内容不对（不完整 / 不是脚本）：算失败，丢掉重来
            vlog "dlfail mirror=$(vd_host "$g_c") curl=$g_rc elapsed=$(( $(date +%s) - g_t0 ))s ($VDM_WHAT)"
            case "$g_rc" in 18|28|100|102|56|7|35|52|55) ;; *) rm -f "$g_o"; break ;; esac   # 断线 / 超时 / 连不上：留着已下的部分接着下；其余的从头来
            sleep 2
        done
        vd_bad "$(vd_host "$g_c")"
    done
    rm -f "$g_o"; return 1
}
# END vd_mirrors
vdm_start() { # 每轮检查开头调一次：清掉上一轮的“坏镜像”记录，向服务器要最新的镜像列表（5 秒超时，失败用内置默认）
    rm -rf "$TMP"; mkdir -p "$TMP" 2>/dev/null || { TMP=/tmp/veradroid-mini-au.$$; mkdir -p "$TMP"; }
    if [ -z "$DIRECT" ]; then VD_MIRRORS=; return 0; fi
    vd_mirrors_load ""
    case "$DIRECT" in https://dl.wenjin.jp|https://dl.wenjin.jp/) ;; *) VD_MIRRORS="${DIRECT%/} $VD_MIRRORS" ;; esac
}
au_meta() { # 主站地址 -> 元数据（stdout）：镜像按顺序先试（要像元数据：有 "version" 和 "url"；dl.wenjin.jp 现在只放行下载路径，回 404 就换下一个），主站最后、原样返回
    for am_c in $(vd_cands "$1"); do
        if [ "$am_c" = "$1" ]; then curl_do -fsSL --max-time 20 "$am_c"; return $?; fi
        am_j=$(curl_do -fsSL --connect-timeout 6 --max-time 20 "$am_c" 2>/dev/null) \
            && printf '%s' "$am_j" | grep -q '"version"' && printf '%s' "$am_j" | grep -q '"url"' && { printf '%s' "$am_j"; return 0; }
    done
    return 1
}
au_script() { # 主站地址 输出文件：完整下载、非空、语法检查通过才算（vdm_get：选源、换镜像、续传；日志记下失败的镜像）
    VDM_WHAT=installer; rm -f "$2"; vdm_get "$1" "$2" vdm_sh_ok
}
LOG=/mnt/base-us/veradroid-mini/logs/autoupdate.log
PID=/dev/shm/veradroid-mini/autoupdate.pid
LOCK=/mnt/base-us/veradroid-mini/state/autoupdate.lock
mkdir -p /mnt/base-us/veradroid-mini/logs /mnt/base-us/veradroid-mini/state 2>/dev/null
[ -f "$VD/autoupdate" ] && [ "$(cat "$VD/autoupdate")" = "0" ] && exit 0
au_is() { case "$(tr '\000' ' ' < /proc/$1/cmdline 2>/dev/null)" in "sh "*"/auto-update.sh "*) return 0 ;; esac; return 1; }
au_others() {
    for d in /proc/[0-9]*; do
        p=${d#/proc/}; [ "$p" = "$$" ] && continue
        au_is "$p" && [ "$(awk '{print $4}' $d/stat 2>/dev/null)" != "$$" ] && return 0
    done
    return 1
}
au_others && exit 0
if [ -d "$LOCK" ]; then
    old=$(cat "$LOCK/pid" 2>/dev/null)
    if [ -z "$old" ]; then
        lt=$(stat -c %Y "$LOCK" 2>/dev/null)
        case "$lt" in ''|*[!0-9]*) exit 0 ;; esac
        [ $(( $(date +%s) - lt )) -lt 10 ] && exit 0
    elif kill -0 "$old" 2>/dev/null && au_is "$old"; then
        exit 0
    fi
    rm -rf "$LOCK"
fi
mkdir "$LOCK" 2>/dev/null || exit 0
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK" "$TMP" 2>/dev/null' EXIT
au_mine() { [ "$(cat "$LOCK/pid" 2>/dev/null)" = "$$" ] || { trap - EXIT; exit 0; }; }
echo $$ > "$PID"
# au_kmod_mine：这台机器现在加载的那一套模块，"<uname -r>/<套件>=<编号>"（和 pack-legacy.sh 写的 kmod.sets 同一格式、同一算法：
# 套件目录里全部文件按路径排序后内容的 sha256 前 12 位；选套件同 boot/lib/kmod.sh 的 kmod_dir）。认不出时什么都不输出。
au_kmod_mine() {
    akd=$VD/kmod/$(uname -r); [ -d "$akd" ] || return 0
    command -v sha256sum >/dev/null 2>&1 || return 0
    aks=
    if ls "$akd"/*.ko >/dev/null 2>&1; then aks=$akd
    else
        akv=$(uname -v)
        for akx in "$akd"/*/; do
            [ -f "${akx}uname-v" ] || continue
            while IFS= read -r akl || [ -n "$akl" ]; do [ "$akl" = "$akv" ] && aks=${akx%/}; done < "${akx}uname-v"
            [ -n "$aks" ] && break
        done
    fi
    [ -n "$aks" ] || return 0
    # 0.8.14 起包里有 kmod/kmod.files（套件由哪些文件组成，tools/build/kmod-ids.sh）：只算列出的文件，套件目录里多出来的文件不改变编号。
    # 没有这个文件（0.8.13 装的）就算目录里的全部文件，和 0.8.13 一样（打包时保证两种算法结果相同）。
    if [ -f "$VD/kmod/kmod.files" ]; then
        echo "${aks#$VD/kmod/}=$(cd "$VD" && awk -v p="${aks#$VD/}/" 'index($0, p) == 1 && index(substr($0, length(p) + 1), "/") == 0' kmod/kmod.files | LC_ALL=C sort | xargs cat | sha256sum | cut -c1-12)"
    else
        echo "${aks#$VD/kmod/}=$(find "$aks" -type f | LC_ALL=C sort | xargs cat | sha256sum | cut -c1-12)"
    fi
}
# 点分版本号比较：$1 比 $2 新时返回 0（0.25 > 0.24，0.21.41 > 0.21.9）
ver_gt() {
    [ "$1" = "$2" ] && return 1
    printf '%s\n%s\n' "$1" "$2" | awk -F. '
        NR == 1 { n1 = split($0, a, ".") } NR == 2 { n2 = split($0, b, ".") }
        END { n = n1 > n2 ? n1 : n2
              for (i = 1; i <= n; i++) { x = a[i] + 0; y = b[i] + 0; if (x > y) exit 0; if (x < y) exit 1 }
              exit 1 }'
}
# 当前装的版本：bootstrap 写 $VD/version 和 system/veradroid/version（很早以前写 /mnt/base-us/veradroid-version）
cur_version() {
    cat "$VD/version" 2>/dev/null || cat /mnt/base-us/system/veradroid-mini/version 2>/dev/null || cat /mnt/base-us/veradroid-mini-version 2>/dev/null || echo 0   # root-legacy
}
au_channel() {
    _ac=$(cat "$VD/channel" 2>/dev/null | tr -d '\r\n')
    if [ -z "$_ac" ] && [ -f /mnt/base-us/system/veradroid-mini/settings.conf ]; then
        _ac=$(sed -n 's/^UPDATE_CHANNEL=//p' /mnt/base-us/system/veradroid-mini/settings.conf 2>/dev/null | tail -1 | tr -d '\r\n')
    fi
    case "$_ac" in beta) echo beta ;; *) echo stable ;; esac
}
sleep 120
while :; do
    au_mine
    vdm_start
    [ -f "$VD/autoupdate" ] && [ "$(cat "$VD/autoupdate")" = "0" ] && exit 0
    cur=$(cur_version)
    # Old installs may not have a version file at all. Treat them as 0 so
    # auto-update can still bring them forward instead of silently skipping.
    [ -n "$cur" ] || cur=0
    ch=$(au_channel)
    # VeraDroid Mini only ever queries bootstrap-mini.json (NEVER full VeraDroid endpoints).
    if [ "$ch" = beta ]; then
        export VD_CHANNEL=beta
        meta="$BASE/static/bootstrap-mini-beta.json?t=$(date +%s)"
    else
        unset VD_CHANNEL 2>/dev/null || VD_CHANNEL=
        meta="$BASE/static/bootstrap-mini.json?t=$(date +%s)"
    fi
    json=$(au_meta "$meta" 2>/dev/null) || { sleep 3600; continue; }
    # 版本号有 "version":"x" 和 "version": "x" 两种写法
    new=$(printf '%s' "$json" | sed -n 's/.*"version": *"\([^"]*\)".*/\1/p')
    # 安装时记录的实验机型：更新时沿用，否则 bootstrap 会拒绝（要求 VD_EXPERIMENTAL=1）
    # loop 镜像机型停机时系统盘已卸载，回退读镜像外的 $VD/model；4.9.* 内核一律置 VD_EXPERIMENTAL=1
    m=$(cat /mnt/base-us/system/veradroid-mini/model 2>/dev/null || cat "$VD/model" 2>/dev/null)
    case "$m" in ''|pw6|cs) ;; *) export VD_MODEL="$m" VD_EXPERIMENTAL=1 ;; esac
    case "$(uname -r)" in 3.*|4.1.*|4.9.*) export VD_EXPERIMENTAL=1 ;; esac
    [ -n "$new" ] || { sleep 3600; continue; }
    # 只往新版本更新：本地版本更新（比如用离线包装了新版）时绝不降级（KT6 模拟器实测 0.25 被拉回 0.24）
    # 只在模拟器上验证过的机型（$VD/tested = emulator-only）：内核模块（binder / uinput / zram）换了的更新绝不在后台悄悄装，
    # 要用户自己再点一次“VeraDroid 安装（实验机型）”（会再看到警告并确认）。模块没变（kmod 编号相同）的更新照常自动装。
    # 0.8.13 起：元数据里有每个套件的编号（"kmodsets"，tools/build/pack-legacy.sh）时只看这台机器加载的那一套变没变（au_kmod_mine）；
    # 没有，或认不出这台机器用哪一套时，照旧比整体编号（"kmod" 和 $VD/kmod.id，0.8.12 及以前的更新程序只会比这个）。
    au_emuonly=0
    [ "$(cat "$VD/tested" 2>/dev/null)" = emulator-only ] && au_emuonly=1
    case "$(uname -r)" in 3.*|4.1.*) au_emuonly=1 ;; esac
    if [ "$au_emuonly" = 1 ]; then
        nk=$(printf '%s' "$json" | sed -n 's/.*"kmod": *"\([^"]*\)".*/\1/p')
        ks=$(printf '%s' "$json" | sed -n 's/.*"kmodsets": *"\([^"]*\)".*/\1/p'); mine=; kok=
        [ -n "$ks" ] && mine=$(au_kmod_mine)
        if [ -n "$mine" ]; then case " $ks " in *" $mine "*) kok=1 ;; esac
        else [ -n "$nk" ] && [ "$nk" = "$(cat "$VD/kmod.id" 2>/dev/null)" ] && kok=1; fi
        if [ -z "$kok" ]; then
            ver_gt "$new" "$cur" && echo "$(date) auto update $cur -> $new skipped: emulator-only model and the kernel modules changed (kmod ${nk:-?}${mine:+, set on this device $mine}); tap the installer to update" >> "$LOG"
            sleep 21600; continue
        fi
        export VD_EMUONLY_OK=1
    fi
    if ! ver_gt "$new" "$cur"; then
        sleep 21600
        continue
    fi
    # 只提醒（设置 → 自动更新 → 只提醒）：记下有新版本，桌面下次回到前台时弹出更新内容，让用户自己选“更新 / 以后再说”
    if [ "$(cat "$VD/autoupdate" 2>/dev/null)" = notify ]; then
        if [ "$(sed -n 's/^version=//p' "$VD/update.available" 2>/dev/null)" != "$new" ]; then
            printf 'version=%s\ncurrent=%s\ntime=%s\n' "$new" "$cur" "$(date +%s)" > "$VD/update.available.tmp" && chmod 644 "$VD/update.available.tmp" && mv -f "$VD/update.available.tmp" "$VD/update.available"
            echo "$(date) auto update: $cur -> $new available (notify only)" >> "$LOG"
        fi
        sleep 21600
        continue
    fi
    # 不打断正在用的人：Android 在前台运行（没冻结）时，过半小时再看。冻结（回到 Kindle）或没在运行时才更新。
    P=$(cat /dev/shm/veradroid-mini/pid 2>/dev/null)
    if [ -n "$P" ] && kill -0 "$P" 2>/dev/null && [ ! -f /dev/shm/veradroid-mini/frozen ]; then
        sleep 1800
        continue
    fi
    echo "$(date) auto update $cur -> $new" >> "$LOG"
    # BH081-1：走到这里时用户在用 Kindle（Android 冻结或没开）。更新完不要把 Android 弹到前台盖住正在读的书：
    # VD_NO_START=1 让 bootstrap 装完不启动；冻结的旧 Android 已被 bootstrap 停掉，下次点“VeraDroid 启动”冷启动新版。
    # 日志只留最近 256 KB（下载进度行很多）。
    [ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 262144 ] && { tail -c 131072 "$LOG" > "$LOG.tmp" && mv -f "$LOG.tmp" "$LOG"; }
    # BH081-7：不要 `curl | sh`——下载中途断网/超时，sh 会执行半截脚本。先完整下载到文件，curl 成功且语法检查通过才执行。
    BS=/mnt/base-us/veradroid-mini/state/autoupdate-bootstrap.sh
    rm -f "$BS.part"
    if au_script "$BASE/static/bootstrap-mini.sh" "$BS.part"; then
        mv -f "$BS.part" "$BS"
        # VD_AUTOUPDATE=1：下载期间用户又打开了 Android 时，安装器等用户离开再替换，不把正在用的 Android 关掉；
        # 等太久（2 小时）它以 75 退出，什么都没动，过半小时再来
        VD_AUTOUPDATE=1 VD_NO_START=1 sh "$BS" < /dev/null >> "$LOG" 2>&1
        rc=$?
        if [ $rc = 75 ]; then echo "$(date) auto update deferred: android in use" >> "$LOG"; sleep 1800; continue; fi
    else
        echo "$(date) auto update: bootstrap download incomplete/invalid, retry in 1h" >> "$LOG"
        rm -f "$BS.part"; sleep 3600; continue
    fi
    after=$(cur_version)
    if [ "$after" != "$new" ]; then
        echo "$(date) auto update stopped: version state $after != $new" >> "$LOG"
        exit 1
    fi
    # Clean stale OTA / Android temp staging files so repeated updates never bloat /data
    rm -f /mnt/base-us/veradroid-mini/state/ota-*.tar.gz 2>/dev/null || true
    [ -d /mnt/base-us/veradroid-mini/tmp ] && rm -rf /mnt/base-us/veradroid-mini/tmp/* 2>/dev/null || true
    if [ -d /mnt/veradroid-mini/data ]; then
        # 只删 30 分钟以前的：Android 起来以后跑，正在装的应用（PackageManager 的 vmdl*.tmp、宿主放的 *.apk）不能删，
        # 以前一律删，开机后几分钟内装的应用会 "Failed rename" 装不上（KT3 模拟器 2026-12-10：微信读书 dexopt 到一半目录没了）
        find /mnt/veradroid-mini/data/app -maxdepth 1 -name "vmdl*.tmp" -mmin +30 -exec rm -rf {} \; 2>/dev/null || true
        find /mnt/veradroid-mini/data/local/tmp -maxdepth 1 \( -name "*.apk" -o -name "*.tar.gz" \) -mmin +30 -exec rm -f {} \; 2>/dev/null || true
    fi
    sleep 21600
done
