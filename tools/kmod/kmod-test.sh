#!/bin/sh
# VeraDroid binder / uinput / zram module test (the kernel release is in ./KREL). Run as root from this directory:
#   cd /mnt/us/vd-kmod-test && sh kmod-test.sh
# Loads the three modules, checks /proc/misc, runs bindertest (a binder round trip), then unloads them again.
# Modules live only in RAM: nothing is written to the system partition; a reboot also removes them.
# Output goes to the screen and to kmod-test.log next to this script.
cd "$(dirname "$0")" || exit 1
L=$PWD/kmod-test.log
exec 3>&1 > "$L.tmp" 2>&1
echo "== $(date) $(uname -r) $(uname -v)"
cat /etc/prettyversion.txt 2>/dev/null
for m in binder.ko uinput.ko zram.ko; do [ -f $m ] || continue; echo "$m: $(strings $m | grep ^vermagic=)"; done
KR=$(cat ./KREL 2>/dev/null || echo 3.10.53-lab126)
case "$(uname -r)" in "$KR") ;; *) echo "== stopped: kernel is $(uname -r), these modules are for $KR"; mv "$L.tmp" "$L"; cat "$L" >&3; exit 1 ;; esac
grep -E "^(binder|uinput|zram) " /proc/modules && echo "NOTE: already loaded"
insmod ./binder.ko; echo "insmod binder rc=$?"
insmod ./uinput.ko; echo "insmod uinput rc=$?"
[ -f ./zram.ko ] && insmod ./zram.ko num_devices=1; echo "insmod zram rc=$?"
grep -E "^(binder|uinput|zram) " /proc/modules
grep -wE "vndbinder|uinput" /proc/misc; ls -d /sys/block/zram0 2>&1
if grep -qw vndbinder /proc/misc; then
    n=/tmp/vd-test-vndbinder; rm -f $n /tmp/vd-bindertest
    mknod $n c 10 "$(awk "\$2 == \"vndbinder\" {print \$1}" /proc/misc)" && cp ./bindertest /tmp/vd-bindertest && chmod 755 /tmp/vd-bindertest && /tmp/vd-bindertest $n; echo "bindertest rc=$?"; rm -f $n /tmp/vd-bindertest
fi
if [ -e /sys/block/zram0 ]; then
    echo 16777216 > /sys/block/zram0/disksize && mkswap /dev/zram0 >/dev/null 2>&1 && swapon /dev/zram0 && echo "zram swap on" && grep zram /proc/swaps; swapoff /dev/zram0 2>/dev/null; echo 1 > /sys/block/zram0/reset
fi
dmesg | grep -iE "binder|uinput|zram|zsmalloc|version magic|unknown symbol|Oops" | tail -n 20
rmmod zram; echo "rmmod zram rc=$?"
rmmod uinput; echo "rmmod uinput rc=$?"
rmmod binder; echo "rmmod binder rc=$?"
grep -cE "^(binder|uinput|zram) " /proc/modules | sed "s/^/modules still loaded: /"
echo "== done"
mv "$L.tmp" "$L"; cat "$L" >&3
