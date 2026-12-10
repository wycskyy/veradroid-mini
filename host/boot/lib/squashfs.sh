# SPDX-License-Identifier: GPL-3.0-or-later
# Read-only SquashFS /system mount + writable single-file bind-mount overlays for VeraDroid Mini v0.4.0.
# Zero OverlayFS dependency: Android /system is natively read-only and /data is a separate ext4 mount.
# If system.sqsh is absent or the kernel lacks squashfs, silently falls back to ext4 $R/system.

# In-place sed that preserves the target inode (required when build.prop is bind-mounted over RO SquashFS,
# where `sed -i` fails with EROFS trying to create a temp file in RO /system).
prop_sed_inplace() {
    _psi_tmp="$W/prop.sed.$$"
    sed "$1" "$2" > "$_psi_tmp" 2>/dev/null && cat "$_psi_tmp" > "$2" 2>/dev/null
    _psi_rc=$?
    rm -f "$_psi_tmp"
    return $_psi_rc
}

sqsh_find_image() {
    for _sq in "$SYS/system.sqsh" "$VD/system.sqsh"; do
        [ -f "$_sq" ] && { echo "$_sq"; return 0; }
    done
    return 1
}

sqsh_active() {
    [ -f "$W/sqsh.mounted" ] && grep -q " $R/system squashfs " /proc/mounts 2>/dev/null
}

# Find an already-attached loop block device backed by $1 (supports both /dev/loop/N and /dev/loopN).
sqsh_find_loop() {
    _sfl_img=$1
    for _sfl_bf in /sys/block/loop*/loop/backing_file; do
        [ -r "$_sfl_bf" ] || continue
        _sfl_cur=
        read -r _sfl_cur < "$_sfl_bf" 2>/dev/null || continue
        [ "$_sfl_cur" = "$_sfl_img" ] || continue
        _sfl_n=${_sfl_bf#/sys/block/loop}; _sfl_n=${_sfl_n%%/loop/backing_file}
        for _sfl_dev in "/dev/loop/$_sfl_n" "/dev/loop$_sfl_n"; do
            [ -b "$_sfl_dev" ] && { echo "$_sfl_dev"; return 0; }
        done
    done
    return 1
}

# Mount SquashFS $1 onto $2 read-only, reusing existing loop device or falling back to manual /dev/loop/N + losetup
# (Kindle 3.0.35/4.1.15 BusyBox `mount -o loop` often fails when loop nodes live at /dev/loop/N).
sqsh_loop_mount() {
    _slm_img=$1; _slm_dst=$2
    _slm_dev=
    [ -r "$W/sqsh.loop" ] && read -r _slm_dev < "$W/sqsh.loop" 2>/dev/null || true
    if [ -n "$_slm_dev" ] && [ -b "$_slm_dev" ]; then
        if mount -t squashfs -o ro "$_slm_dev" "$_slm_dst" 2>/dev/null; then
            return 0
        fi
    fi
    _slm_dev=$(sqsh_find_loop "$_slm_img" 2>/dev/null || true)
    if [ -n "$_slm_dev" ] && [ -b "$_slm_dev" ]; then
        if mount -t squashfs -o ro "$_slm_dev" "$_slm_dst" 2>/dev/null; then
            printf '%s\n' "$_slm_dev" > "$W/sqsh.loop" 2>/dev/null || true
            return 0
        fi
    fi
    # vdloop（common.sh，$VD/state/loop-kmod=1）：system.sqsh（Android 读得最多的 /system）也不再在页缓存里多存几份。
    # 在系统盘里（$SYS/system.sqsh，安装器的布局）：模式 1，bio 转给系统盘所在的设备（loopd0 再直通分区），ext4 里那份压缩数据的缓存也省了；
    # 在 vfat 上（$VD/system.sqsh）：模式 2。只读；更新时 sqsh_apply_pending 照样能摘掉它（sqsh_find_loop 也认 loopdN），
    # 停止时 img_release_nested 按 backing_file 摘（和嵌套的普通 loop 一样）
    if type vdloop_on >/dev/null 2>&1 && vdloop_on && _slm_dev=$(vdloop_attach "$_slm_img"); then
        if mount -t squashfs -o ro "$_slm_dev" "$_slm_dst" 2>/dev/null; then
            printf '%s\n' "$_slm_dev" > "$W/sqsh.loop" 2>/dev/null || true
            t "[sqsh] through vdloop mode $(cat /sys/block/${_slm_dev##*/}/loop/vd_mode 2>/dev/null) (${_slm_dev##*/})"
            return 0
        fi
        losetup -d "$_slm_dev" 2>/dev/null || true
    fi
    if mount -t squashfs -o ro,loop "$_slm_img" "$_slm_dst" 2>/dev/null; then
        _slm_dev=$(sqsh_find_loop "$_slm_img" 2>/dev/null || true)
        [ -n "$_slm_dev" ] && printf '%s\n' "$_slm_dev" > "$W/sqsh.loop" 2>/dev/null || true
        return 0
    fi
    for _slm_dev in /dev/loop/[0-9]* /dev/loop[0-9]*; do
        [ -b "$_slm_dev" ] || continue
        losetup "$_slm_dev" >/dev/null 2>&1 && continue
        losetup "$_slm_dev" "$_slm_img" 2>/dev/null || continue
        if mount -t squashfs -o ro "$_slm_dev" "$_slm_dst" 2>/dev/null; then
            printf '%s\n' "$_slm_dev" > "$W/sqsh.loop" 2>/dev/null || true
            return 0
        fi
        losetup -d "$_slm_dev" 2>/dev/null || true
    done
    return 1
}

sqsh_apply_pending() {
    [ -s "$SYS/system.sqsh.new" ] || return 0
    grep -q " $R/system squashfs " /proc/mounts 2>/dev/null && return 0
    if [ "$(dd if="$SYS/system.sqsh.new" bs=4 count=1 2>/dev/null)" != "hsqs" ]; then
        t "[sqsh] discarding invalid system.sqsh.new (bad magic)"
        rm -f "$SYS/system.sqsh.new" "$SYS/system.sqsh.new.sha256" 2>/dev/null || true
        return 0
    fi
    _sap_want=$(head -n 1 "$SYS/system.sqsh.new.sha256" 2>/dev/null | tr -cd '0-9a-fA-F' | tr 'A-Z' 'a-z')
    if [ -n "$_sap_want" ] && command -v sha256sum >/dev/null 2>&1; then
        _sap_got=$(sha256sum "$SYS/system.sqsh.new" 2>/dev/null | awk '{print tolower($1); exit}')
        if [ "$_sap_got" != "$_sap_want" ]; then
            t "[sqsh] discarding corrupt system.sqsh.new (sha256 mismatch)"
            rm -f "$SYS/system.sqsh.new" "$SYS/system.sqsh.new.sha256" 2>/dev/null || true
            return 0
        fi
    fi
    _sap_old_loop=$(sqsh_find_loop "$SYS/system.sqsh" 2>/dev/null || true)
    [ -n "$_sap_old_loop" ] && losetup -d "$_sap_old_loop" 2>/dev/null || true
    rm -f "$W/sqsh.loop" 2>/dev/null || true
    if mv -f "$SYS/system.sqsh.new" "$SYS/system.sqsh" 2>/dev/null; then
        [ -n "$_sap_want" ] && printf '%s\n' "$_sap_want" > "$SYS/.sqsh.sha256" 2>/dev/null || true
        rm -f "$SYS/system.sqsh.new.sha256" 2>/dev/null || true
        t "[sqsh] applied pending OTA system.sqsh update"
    fi
    return 0
}

sqsh_mount() {
    _sq_in_ns=0
    [ "$1" = "--in-ns" ] && _sq_in_ns=1
    [ "$_sq_in_ns" = 0 ] && sqsh_apply_pending
    _sq_img=$(sqsh_find_image) || return 0
    grep -qw squashfs /proc/filesystems 2>/dev/null || {
        t "[sqsh] kernel lacks squashfs, using ext4 /system"
        return 0
    }
    mkdir -p "$R/system" 2>/dev/null || true
    if [ "$_sq_in_ns" = 1 ]; then
        if [ ! -e "$R/system/bin/app_process32" ] && [ ! -e "$R/system/bin/app_process" ]; then
            if ! sqsh_loop_mount "$_sq_img" "$R/system"; then
                echo "veradroid: [sqsh] failed to mount $_sq_img on $R/system inside ns" >&2
                return 1
            fi
        fi
    elif ! grep -q " $R/system squashfs " /proc/mounts 2>/dev/null; then
        if ! sqsh_loop_mount "$_sq_img" "$R/system"; then
            t "[sqsh] failed to mount $_sq_img on $R/system, falling back to ext4"
            return 0
        fi
        t "[sqsh] mounted $_sq_img read-only on $R/system ($(cat "$W/sqsh.loop" 2>/dev/null || echo loop))"
    fi
    : > "$W/sqsh.mounted" 2>/dev/null || true

    # Bind-mount writable RAM copy of build.prop so props_apply / memory.sh work transparently
    if [ -f "$R/system/build.prop" ]; then
        if [ "$_sq_in_ns" = 1 ]; then
            [ -f "$W/build.prop" ] || { cp -f "$R/system/build.prop" "$W/build.prop" 2>/dev/null && chmod 644 "$W/build.prop" 2>/dev/null; }
            [ -f "$W/build.prop" ] && mount --bind "$W/build.prop" "$R/system/build.prop" 2>/dev/null || true
        elif ! grep -q " $R/system/build.prop " /proc/mounts 2>/dev/null; then
            cp -f "$R/system/build.prop" "$W/build.prop" 2>/dev/null \
                && chmod 644 "$W/build.prop" 2>/dev/null \
                && mount --bind "$W/build.prop" "$R/system/build.prop" 2>/dev/null || true
        fi
    fi

    # Bind-mount writable RAM copy of /system/usr/keylayout so page_keys_layout() (KV fsr_keypad.kl / OA gpio-keys.kl)
    # can write & live-update keylayouts over read-only SquashFS with zero EROFS.
    if [ -d "$R/system/usr/keylayout" ]; then
        if [ "$_sq_in_ns" = 1 ]; then
            if [ ! -d "$W/keylayout" ]; then
                mkdir -p "$W/keylayout" 2>/dev/null \
                    && cp -a "$R/system/usr/keylayout"/. "$W/keylayout/" 2>/dev/null || true
            fi
            [ -d "$W/keylayout" ] && mount --bind "$W/keylayout" "$R/system/usr/keylayout" 2>/dev/null || true
        elif ! grep -q " $R/system/usr/keylayout " /proc/mounts 2>/dev/null; then
            mkdir -p "$W/keylayout" 2>/dev/null \
                && cp -a "$R/system/usr/keylayout"/. "$W/keylayout/" 2>/dev/null \
                && mount --bind "$W/keylayout" "$R/system/usr/keylayout" 2>/dev/null || true
        fi
    fi

    # Bind-mount OTA-updated MiniStub.apk over read-only SquashFS if present
    if [ -f "$SYS/apks/MiniStub.apk" ] && [ -f "$R/system/priv-app/MiniStub/MiniStub.apk" ]; then
        if [ "$_sq_in_ns" = 1 ] || ! grep -q " $R/system/priv-app/MiniStub/MiniStub.apk " /proc/mounts 2>/dev/null; then
            mount --bind "$SYS/apks/MiniStub.apk" "$R/system/priv-app/MiniStub/MiniStub.apk" 2>/dev/null \
                && { [ "$_sq_in_ns" = 1 ] || t "[sqsh] bound OTA MiniStub.apk"; } || true
        fi
    fi

    # Bind-mount updated libvdshim.so / hwcomposer.kindle.so over read-only SquashFS if newer
    if [ -f "$VD/bin/libvdshim.so" ] && [ -f "$R/system/lib/libvdshim.so" ] &&
       ! cmp -s "$VD/bin/libvdshim.so" "$R/system/lib/libvdshim.so"; then
        if [ "$_sq_in_ns" = 1 ] || ! grep -q " $R/system/lib/libvdshim.so " /proc/mounts 2>/dev/null; then
            mount --bind "$VD/bin/libvdshim.so" "$R/system/lib/libvdshim.so" 2>/dev/null || true
        fi
    fi
    if [ -f "$VD/bin/hwcomposer.kindle.so" ] && [ -f "$R/system/lib/hw/hwcomposer.kindle.so" ] &&
       ! cmp -s "$VD/bin/hwcomposer.kindle.so" "$R/system/lib/hw/hwcomposer.kindle.so"; then
        if [ "$_sq_in_ns" = 1 ] || ! grep -q " $R/system/lib/hw/hwcomposer.kindle.so " /proc/mounts 2>/dev/null; then
            mount --bind "$VD/bin/hwcomposer.kindle.so" "$R/system/lib/hw/hwcomposer.kindle.so" 2>/dev/null || true
        fi
    fi
    return 0
}

sqsh_umount() {
    for _mp in \
        "$R/system/build.prop" \
        "$R/system/usr/keylayout" \
        "$R/system/priv-app/MiniStub/MiniStub.apk" \
        "$R/system/lib/libvdshim.so" \
        "$R/system/lib/hw/hwcomposer.kindle.so" \
        "$R/system/bin/netd"; do
        grep -q " $_mp " /proc/mounts 2>/dev/null && { umount "$_mp" 2>/dev/null || umount -l "$_mp" 2>/dev/null || true; }
    done
    if grep -q " $R/system squashfs " /proc/mounts 2>/dev/null; then
        umount "$R/system" 2>/dev/null || umount -l "$R/system" 2>/dev/null || true
    fi
    _su_dev=
    [ -r "$W/sqsh.loop" ] && read -r _su_dev < "$W/sqsh.loop" 2>/dev/null || true
    [ -n "$_su_dev" ] && [ -b "$_su_dev" ] && losetup -d "$_su_dev" 2>/dev/null || true
    # Fallback: detach any remaining loop backed by system.sqsh even if $W/sqsh.loop was missing or umount -l needed a tick
    for _su_bf in /sys/block/loop*/loop/backing_file; do
        [ -r "$_su_bf" ] || continue
        _su_f=
        read -r _su_f < "$_su_bf" 2>/dev/null || continue
        case "$_su_f" in
            *system.sqsh*)
                _su_n=${_su_bf#/sys/block/loop}; _su_n=${_su_n%%/loop/backing_file}
                for _su_d in "/dev/loop/$_su_n" "/dev/loop$_su_n"; do
                    [ -b "$_su_d" ] && losetup -d "$_su_d" 2>/dev/null || true
                done ;;
        esac
    done
    rm -rf "$W/sqsh.mounted" "$W/build.prop" "$W/keylayout" "$W/sqsh.loop" 2>/dev/null || true
    return 0
}
