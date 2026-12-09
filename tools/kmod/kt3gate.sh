#!/bin/bash
# kt3gate.sh <machine> <tag> <stage-dir>: real installer (offline bundle) on a fresh emulator, then boot to
# sys.boot_completed, framebuffer shot, kmod log lines, return to Kindle. Uses emu_lib (only this machine).
MACH=$1; TAG=$2; STG=$3
QA=$WORK/qa
. $QA/emu_lib.sh; emu_up "$MACH" "$TAG"
# the emulated i.MX watchdog resets the guest when the busy build host lets the vCPU fall behind (seen mid-install twice): log only
for i in $(seq 1 120); do (cd $EMU && ./scripts/eink-qmp.py --machine "$MACH" qmp watchdog-set-action --arguments '{"action":"debug"}' >/dev/null 2>&1) && { echo "WATCHDOG_DEBUG after ${i}s"; break; }; sleep 1; done
O=$WORK/binder-all/gate-$TAG; rm -rf $O; mkdir -p $O
for i in $(seq 1 90); do $SSH -n "echo SSH_OK" 2>/dev/null | grep -q SSH_OK && { echo "SSH_READY iter=$i"; break; }; sleep 5; done
$SSH -n "uname -a; df -h /mnt/us /mnt/base-us | tail -2; free; for i in 1 2 3 4 5 6 7 8 9 10 11 12; do lipc-set-prop -i com.lab126.powerd preventScreenSaver 1 2>/dev/null && break; sleep 10; done; echo preventScreenSaver=\$(lipc-get-prop com.lab126.powerd preventScreenSaver)"
$SSH -n "rm -rf /mnt/base-us/veradroid-mini /mnt/base-us/system/veradroid-mini /mnt/base-us/veradroid-mini-sys.img /dev/shm/veradroid-mini /mnt/us/veradroid-mini-legacy-*.tar.gz"
B=$(ls $STG/veradroid-mini-legacy-*.tar.gz | head -1)
# the guest reconfigures USB networking while the Kindle framework comes up: wait for powerd, then push with a size check
for i in $(seq 1 60); do $SSH -n "lipc-get-prop com.lab126.powerd status" >/dev/null 2>&1 && break; sleep 10; done; sleep 30
SZ=$(stat -c %s "$B")
for try in 1 2 3 4; do
    $SSH "cat > /mnt/us/$(basename $B)" < "$B"
    [ "$($SSH -n "stat -c %s /mnt/us/$(basename $B)" 2>/dev/null | tr -d '\r\n')" = "$SZ" ] && { echo "BUNDLE_PUSHED try=$try"; break; }
    echo "BUNDLE_PUSH_SHORT try=$try"; sleep 20
done
$SSH -n "mkdir -p /mnt/us/veradroid-mini-apks"; $SSH "cat > /mnt/us/veradroid-mini-apks/weread-eink-2.1.2.apk" < $CLOUD_DIR/static/weread-eink-2.1.2.apk
$SSH "cat > /tmp/bootstrap-mini.sh" < $STG/bootstrap-mini.sh
echo "=== INSTALL"
T0=$(date +%s)
$SSH -n "cd /tmp && MINI_BUNDLE=/mnt/us/$(basename $B) sh /tmp/bootstrap-mini.sh > /tmp/install.out 2>&1; echo INSTALL_RC=\$?" | tee $O/install-rc
$SSH -n "cat /tmp/install.out" > $O/install.out; grep -aE "kmod|binder|ABORT|安装完成|kernel=" $O/install.out | tail -8
echo "install took $(( $(date +%s) - T0 ))s"
L=/mnt/base-us/system/veradroid-mini/veradroid.log
BC=0
for i in $(seq 1 120); do
    r=$($SSH -n 'P=$(cat /dev/shm/veradroid-mini/pid 2>/dev/null); [ -n "$P" ] && { nsenter -t $P -m -p /system/bin/getprop sys.boot_completed 2>/dev/null || nsenter -t $P -m /system/bin/getprop sys.boot_completed 2>/dev/null; }' 2>/dev/null | tr -d "\r\n")
    [ "$r" = 1 ] && { BC=1; echo "BOOT_COMPLETED after $(( $(date +%s) - T0 ))s since install start (iter $i)"; break; }
    sleep 10
done
$SSH -n "cat /dev/fb0" > $O/fb-boot.raw; echo "FB_BOOT_BYTES=$(wc -c < $O/fb-boot.raw)"
$SSH -n "grep -aE 'kmod|binder|model profile|started|boot' $L | tail -25; echo; cat /proc/misc | grep -wE 'vndbinder|uinput'; grep -E '^(binder|uinput|zram) ' /proc/modules; cat /proc/swaps" | tee $O/kmod.txt
[ $BC = 1 ] || { echo BOOT_NOT_COMPLETED; $SSH -n "tail -60 $L; dmesg | tail -40" > $O/fail.txt; }
sleep 60
$SSH -n 'P=$(cat /dev/shm/veradroid-mini/pid); nsenter -t $P -m /system/bin/sh -c "export PATH=/system/bin; timeout 120 dumpsys activity activities | grep -m3 -E \"mResumedActivity|mFocusedActivity\""; dmesg | grep -ciE "oom-killer"' | tee $O/fg.txt
$SSH -n "cat /dev/fb0" > $O/fb.raw; $SSH -n 'cat /sys/class/graphics/fb0/virtual_size /sys/class/graphics/fb0/bits_per_pixel /sys/class/graphics/fb0/stride 2>/dev/null' > $O/fbinfo
echo "FB_BYTES=$(wc -c < $O/fb.raw) $(tr '\n' ' ' < $O/fbinfo)"
$SSH -n "sh /mnt/base-us/veradroid-mini/boot/stop.sh >/tmp/stop.log 2>&1; sleep 3; echo STOP_REMAINING_MINI_MOUNTS=\$(grep -c veradroid-mini /proc/mounts)"
[ $BC = 1 ] && echo "GATE_${TAG}_PASS" || echo "GATE_${TAG}_FAIL"
