# SPDX-License-Identifier: GPL-3.0-or-later
# Opt-in pure-C / FBInk native quick control panel & status bar (Wave 3).
# Default OFF (NATIVE_PANEL=0): zero impact unless explicitly enabled in
# mini-config.conf or $SYS/settings.conf AND $VD/bin/vdminipanel is installed.

native_panel_enabled() {
    _np_v=
    [ -r "$X/native-panel" ] && read -r _np_v < "$X/native-panel" 2>/dev/null
    [ -n "$_np_v" ] || { [ -r "$SYS/native-panel" ] && read -r _np_v < "$SYS/native-panel" 2>/dev/null; }
    [ -n "$_np_v" ] || _np_v=${NATIVE_PANEL:-${MINI_NATIVE_PANEL:-0}}
    [ "$_np_v" = 1 ] || return 1
    [ -x "$VD/bin/vdminipanel" ]
}

native_statusbar_enabled() {
    [ "${NATIVE_STATUSBAR:-0}" = 1 ] || return 1
    [ -x "$VD/bin/vdminipanel" ]
}

native_panel_touch() {
    # ALWAYS query live /proc/bus/input/devices for virtual veradroid-touch FIRST
    # (so thaw / watchdog restarts never reuse a stale $KFB_TOUCH or collide with
    # veradroid-input's EVIOCGRAB on the physical touchscreen).
    _np_dev=$(awk '/^N: Name="veradroid-touch"/{m=1;next} /^$/{m=0} m && /^H: Handlers=/{for(i=1;i<=NF;i++) if($i~/^event[0-9]+$/){print "/dev/input/"$i; exit}}' /proc/bus/input/devices 2>/dev/null)
    if [ -n "$_np_dev" ] && [ -c "$_np_dev" ]; then
        printf '%s\n' "$_np_dev"
        return 0
    fi
    if [ -n "${KFB_TOUCH:-}" ] && [ -c "$KFB_TOUCH" ]; then
        printf '%s\n' "$KFB_TOUCH"
        return 0
    fi
    if type input_find >/dev/null 2>&1; then
        _np_dev=$(input_find 'fts_ts|ft[0-9]|focal|touch|pt_mt|cyttsp|zforce|goodix|elan|synaptics|atmel|cypress|himax|novatek|ilitek|ili2|chipone|st16|melfas|zinitix|sec_touchscreen|touchscreen')
        [ -n "$_np_dev" ] && [ -c "$_np_dev" ] && { printf '%s\n' "$_np_dev"; return 0; }
    fi
    return 1
}

native_panel_open() {
    native_panel_enabled || return 1
    # Avoid overlapping panel instances if the user pulls down twice quickly.
    if [ -f "$W/minipanel.pid" ]; then
        _np_pid=$(cat "$W/minipanel.pid" 2>/dev/null)
        if [ -n "$_np_pid" ] && kill -0 "$_np_pid" 2>/dev/null; then
            return 0
        fi
        rm -f "$W/minipanel.pid"
    fi
    _np_touch=$(native_panel_touch) || _np_touch=""
    if [ -z "$_np_touch" ]; then
        type t >/dev/null 2>&1 && t "nativepanel: no touch device found, falling back to MiniPanelActivity"
        type android_panel_open >/dev/null 2>&1 && android_panel_open
        return 0
    fi
    _np_to=${NATIVE_PANEL_TIMEOUT:-15}
    (
        _np_had_sleep=0
        [ -f "$X/ctl/sleep" ] && _np_had_sleep=1
        touch "$X/ctl/sleep" 2>/dev/null
        _np_rc=0
        # 有暖光（能读到 currentAmberLevel）的机型多一排“暖光 - / 暖光 +”（QQ 群：极速面板只能调亮度、不能调冷暖）
        _np_warm=; native_panel_has_warm && _np_warm=--warm
        _np_msg=$("$VD/bin/vdminipanel" panel --touch "$_np_touch" --require-grab --cmd-fifo "$X/ctl/cmd" --timeout "$_np_to" $_np_warm 2>&1) || _np_rc=$?
        # 面板开着时按了电源键：屏保那边已经接管 ctl/sleep，不能删（否则显示桥把 Android 画到屏保上；2026-12-07 审计）
        if [ "$_np_had_sleep" = 0 ] && [ "$(cat "$W/sleep.cur" 2>/dev/null)" != saver ] && [ ! -f "$W/saver_frozen" ] && [ ! -f "$W/saver_nofreeze" ]; then
            rm -f "$X/ctl/sleep" 2>/dev/null
        fi
        rm -f "$W/minipanel.pid"
        [ -n "$_np_msg" ] && type t >/dev/null 2>&1 && t "nativepanel: $_np_msg (rc=$_np_rc)"
        if [ "$_np_rc" != 0 ]; then
            # Grab or fb open failed: fall back immediately to Android panel so user is never trapped!
            type android_panel_open >/dev/null 2>&1 && android_panel_open
        elif [ ! -f "$X/ctl/sleep" ] && [ ! -f "$W/frozen" ] && [ ! -f "$W/saver_frozen" ] && type epd_send >/dev/null 2>&1; then
            # Trigger a clean full refresh after the 0ms native panel closes so zero ghosting remains on the reading page
            epd_send FULL >/dev/null 2>&1 || true
        fi
    ) </dev/null >/dev/null 2>&1 3>&- &
    echo $! > "$W/minipanel.pid"
    return 0
}

native_statusbar_draw() {
    [ -x "$VD/bin/vdminipanel" ] || return 0
    ( "$VD/bin/vdminipanel" statusbar ) </dev/null >/dev/null 2>&1 3>&- &
    return 0
}

# 这台有没有可调的暖光：机型文件里的 HAS_WARMTH 不全（PW3 / PW4 / KV 都没写，默认算有），直接问 powerd，结果记一次
native_panel_has_warm() {
    [ "${HAS_WARMTH:-1}" = 0 ] && return 1
    if [ ! -f "$W/warm.ok" ]; then
        _np_w=$(vd_timeout 3 lipc-get-prop com.lab126.powerd currentAmberLevel 2>/dev/null)
        if numeric "$_np_w"; then echo 1 > "$W/warm.ok"; else echo 0 > "$W/warm.ok"; fi
    fi
    [ "$(cat "$W/warm.ok" 2>/dev/null)" = 1 ]
}
native_panel_wm_step() { # $1 = +2 or -2
    _np_p=com.lab126.powerd
    _np_cur=$(vd_timeout 5 lipc-get-prop "$_np_p" currentAmberLevel 2>/dev/null)
    _np_max=$(vd_timeout 5 lipc-get-prop "$_np_p" maxAmberLevel 2>/dev/null)
    numeric "$_np_cur" || return 0
    numeric "$_np_max" || _np_max=$(vd_timeout 5 lipc-get-prop "$_np_p" flMaxIntensity 2>/dev/null)
    numeric "$_np_max" || _np_max=24
    _np_n=$((_np_cur + $1))
    [ "$_np_n" -lt 0 ] && _np_n=0
    [ "$_np_n" -gt "$_np_max" ] && _np_n=$_np_max
    vd_timeout 5 lipc-set-prop -i "$_np_p" currentAmberLevel "$_np_n" >/dev/null 2>&1
    type t >/dev/null 2>&1 && t "nativepanel: warmth $_np_cur -> $_np_n"
    return 0
}
native_panel_fl_step() { # $1 = +2 or -2
    _np_p=com.lab126.powerd
    _np_cur=$(vd_timeout 5 lipc-get-prop "$_np_p" flIntensity 2>/dev/null)
    _np_max=$(vd_timeout 5 lipc-get-prop "$_np_p" flMaxIntensity 2>/dev/null)
    numeric "$_np_cur" || return 0
    numeric "$_np_max" || _np_max=24
    _np_n=$((_np_cur + $1))
    [ "$_np_n" -lt 0 ] && _np_n=0
    [ "$_np_n" -gt "$_np_max" ] && _np_n=$_np_max
    if type light_set >/dev/null 2>&1; then
        light_set "$_np_n"
        [ "$_np_n" = 0 ] && type fl_off_sysfs >/dev/null 2>&1 && fl_off_sysfs
    else
        vd_timeout 5 lipc-set-prop -i "$_np_p" flIntensity "$_np_n" >/dev/null 2>&1
    fi
    return 0
}

# 一键开关背光（#191 #193，代替极速面板里容易误触的“返回 Kindle”）：亮着就记下当前亮度再关掉，关着就恢复记下的亮度
native_panel_fl_toggle() {
    _np_p=com.lab126.powerd
    _np_cur=$(vd_timeout 5 lipc-get-prop "$_np_p" flIntensity 2>/dev/null)
    numeric "$_np_cur" || return 0
    if [ "$_np_cur" -gt 0 ]; then
        echo "$_np_cur" > "$SYS/fl.last" 2>/dev/null
        _np_n=0
    else
        _np_n=$(cat "$SYS/fl.last" 2>/dev/null)
        numeric "$_np_n" && [ "$_np_n" -gt 0 ] || _np_n=8
    fi
    if type light_set >/dev/null 2>&1; then
        light_set "$_np_n"
        [ "$_np_n" = 0 ] && type fl_off_sysfs >/dev/null 2>&1 && fl_off_sysfs
    else
        vd_timeout 5 lipc-set-prop -i "$_np_p" flIntensity "$_np_n" >/dev/null 2>&1
    fi
    type t >/dev/null 2>&1 && t "nativepanel: light toggle $_np_cur -> $_np_n"
    return 0
}

native_panel_mode_apply() { # $1 = fast | clear
    # 只写 KFB_SMOOTH：档位自己会展开 MODE/HOLD/SETTLE（smooth_apply）。以前顺手写的 KFB_MODE/HOLD/SETTLE 原值留在
    # settings.conf 里，之后切回“自定义”会带着这组旧值。
    if [ "$1" = fast ]; then _np_sm=4; else _np_sm=3; fi
    printf 'KFB_SMOOTH=%s\n' "$_np_sm" > "$X/ctl/settings.new"
    type settings_apply >/dev/null 2>&1 && settings_apply
    # Wave 33（2群 黯淡星）：Mini 前台固定是微信读书，它的内置档位（appprofiles.conf: KFB_SMOOTH=2）在 settings_load
    # 里盖住全局值，面板只改全局 = 用户看不到任何变化。前台应用自己带了刷新档位 / 刷新方式时，把这一档存成该应用的
    # 用户设置（appset，保留它其余的键），appprof_set 会立即对前台重新生效。
    _np_pkg=$(cat "$W/appprof.pkg" 2>/dev/null)
    if [ -n "$_np_pkg" ] && [ "$_np_pkg" != home ] && type appprof_spec >/dev/null 2>&1 && type appprof_set >/dev/null 2>&1; then
        _np_spec=$(appprof_spec "$_np_pkg")
        case ";$_np_spec;" in
            *";KFB_SMOOTH="*|*";KFB_MODE="*)
                _np_rest=$(printf '%s\n' "$_np_spec" | tr ';' '\n' | grep -v '^KFB_SMOOTH=\|^KFB_MODE=\|^KFB_HOLD=\|^KFB_SETTLE=\|^$' | tr '\n' ';')
                appprof_set "$_np_pkg|${_np_rest}KFB_SMOOTH=$_np_sm"
                type t >/dev/null 2>&1 && t "nativepanel: mode $1 -> $_np_pkg KFB_SMOOTH=$_np_sm" ;;
        esac
    fi
    type settings_publish >/dev/null 2>&1 && settings_publish
    return 0
}

native_panel_cmd() { # $1 = command from vdminipanel FIFO, $2 = optional arg
    case "$1" in
        full)        type epd_send >/dev/null 2>&1 && epd_send FULL ;;
        fl_up)       native_panel_fl_step 2 ;;
        fl_down)     native_panel_fl_step -2 ;;
        fl_toggle)   native_panel_fl_toggle ;;
        wm_up)       native_panel_wm_step 2 ;;
        wm_down)     native_panel_wm_step -2 ;;
        mode_fast)   native_panel_mode_apply fast ;;
        mode_clear)  native_panel_mode_apply clear ;;
        statusbar)   native_statusbar_draw ;;
        wereadcover)
            case "$2" in 0|1)
                printf '%s\n' "$2" > "$SYS/weread-cover" 2>/dev/null
                printf '%s\n' "$2" > "$X/weread-cover" 2>/dev/null && chmod 644 "$X/weread-cover" 2>/dev/null || true ;;
            esac ;;
        nativepanel)
            case "$2" in 0|1)
                printf '%s\n' "$2" > "$SYS/native-panel" 2>/dev/null
                printf '%s\n' "$2" > "$X/native-panel" 2>/dev/null && chmod 644 "$X/native-panel" 2>/dev/null || true
                type vd_conf_set >/dev/null 2>&1 && vd_conf_set "$SYS/settings.conf" NATIVE_PANEL "$2" 2>/dev/null || true
                NATIVE_PANEL="$2"
                type t >/dev/null 2>&1 && t "nativepanel: set to $2" ;;
            esac ;;
        panel_android)
            # 原生面板上的「完整面板」：只打开这一次完整面板。以前顺手把极速面板永久关掉（写 NATIVE_PANEL=0），按钮名上看不出来，
            # 用户以为是“这次看完整面板”（2026-12-07 审计）。要长期改用完整面板，完整面板里有「极速面板(0ms)：开 / 关」开关
            type android_panel_open >/dev/null 2>&1 && android_panel_open ;;
    esac
    return 0
}
