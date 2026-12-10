#!/usr/bin/env bash
# ldstress.sh <tag> <boot.tgz> [MB]: Mini on a running ld-hold emulator: baseline (buffered loop + dedup) vs vdloop,
# then data-integrity stress through vdloop (write checksummed files in /data, reboot, re-verify, clean stop, fsck).
TAG=$1; TGZ=$2; MB=${3:-300}
QA=$WORK/qa
E=$(cat $QA/run-$TAG/ssh)
VD=/mnt/base-us/veradroid-mini; SYS=/mnt/base-us/system/veradroid-mini; IMG=/mnt/base-us/veradroid-mini-sys.img
say() { echo "[$(date +%T)] $*"; }
r() { $E -n "$*"; }
up() { for i in $(seq 1 200); do r "echo SSH_OK" 2>/dev/null | grep -q SSH_OK && return 0; sleep 3; done; say SSH_TIMEOUT; exit 1; }
reboot_guest() {
    say "reboot guest"; r "sync; (sleep 1; reboot) >/dev/null 2>&1 &" ; sleep 25
    up; for i in $(seq 1 60); do r "grep -q ' /mnt/base-us ' /proc/mounts && pidof powerd >/dev/null && echo Y" 2>/dev/null | grep -q Y && break; sleep 3; done
    sleep 20; say "guest up: $(r 'cat /proc/uptime')"
}
boot_mini() { # label
    r "rm -f /dev/shm/veradroid-mini/pid /dev/shm/veradroid-mini/booted; : > /tmp/ld-mini.log"
    t0=$(r "cut -d' ' -f1 /proc/uptime")
    r "nohup sh $VD/boot/veradroid.sh > /tmp/ld-mini.log 2>&1 < /dev/null &"
    ok=0
    for i in $(seq 1 400); do
        r "[ -f /dev/shm/veradroid-mini/booted ] && echo Y" 2>/dev/null | grep -q Y && { ok=1; break; }
        sleep 2
    done
    t1=$(r "cut -d' ' -f1 /proc/uptime")
    [ $ok = 1 ] || { say "$1: BOOT_TIMEOUT"; r "tail -30 /tmp/ld-mini.log; tail -30 $SYS/veradroid.log"; return 1; }
    say "$1: BOOT_S=$(echo "$t0 $t1" | awk '{printf "%.1f", $2 - $1}') (veradroid.sh start -> \$W/booted)"
    r "awk -v b=\$(cat /dev/shm/veradroid-mini/booted) 'match(\$0, /up=[0-9]+/) { u = substr(\$0, RSTART + 3, RLENGTH - 3) + 0 } u <= b + 1 { print }' $SYS/veradroid.log | tail -400 > /tmp/ld-boot-$1.log; grep -a 'started\|boot completed\|storage: mounted\|vdloop\|cache dedup' /tmp/ld-boot-$1.log | cut -c1-170 | tail -6"
    r "for l in /sys/block/loop*/loop/backing_file; do case \$(cat \$l) in *mini-sys.img) d=\${l%/loop/backing_file}; echo \"img dev: \${d##*/} dio=\$(cat \$d/loop/dio 2>/dev/null) mode=\$(cat \$d/loop/vd_mode 2>/dev/null)\";; esac; done"
    sleep 60
    say "$1: MEM+60s $(r "awk '/^(MemTotal|MemFree|MemAvailable|Buffers|Cached|SwapCached|Active.file.|Inactive.file.|SwapTotal|SwapFree):/{printf \"%s%s \", \$1, \$2}' /proc/meminfo")"
    say "$1: vmstat $(r "awk '/^(pgpgin|pgpgout|pswpin|pswpout|workingset_refault)/{printf \"%s=%s \", \$1, \$2}' /proc/vmstat")"
    sleep 120
    say "$1: MEM+180s $(r "awk '/^(MemFree|MemAvailable|Buffers|Cached|SwapCached|SwapFree):/{printf \"%s%s \", \$1, \$2}' /proc/meminfo")"
    say "$1: vmstat+180s $(r "awk '/^(pgpgin|pgpgout|pswpin|pswpout|workingset_refault)/{printf \"%s=%s \", \$1, \$2}' /proc/vmstat")"
}
stop_mini() { r "sh $VD/boot/stop.sh > /tmp/ld-stop.log 2>&1; echo stop-rc=\$?; grep ' $SYS ' /proc/mounts | cut -d' ' -f1-3"; }
full_umount() { # unmount the image completely (as storage_umount does)
    r ". $VD/boot/lib/common.sh >/dev/null 2>&1 </dev/null; storage_umount; echo left: \$(grep -c ' $SYS ' /proc/mounts) loops: \$(img_loops | tr '\n' ' ')" 2>&1 | tail -2
}
verify() { # label
    say "$1: verify $(r "sync; echo 3 > /proc/sys/vm/drop_caches; cd $SYS/data/ldstress 2>/dev/null || cd /tmp/ldro/data/ldstress || exit 9; md5sum -c /mnt/base-us/ldstress.md5 2>&1 | grep -c ': OK\$'; md5sum -c /mnt/base-us/ldstress.md5 2>&1 | grep -v ': OK\$' | head -3") of $(r "wc -l < /mnt/base-us/ldstress.md5")"
}
say "== $TAG nested sqsh: kernel $(r 'uname -r')"
r "rm -rf $VD/boot"; $E "tar -xzf - -C $VD" < $TGZ; r "mkdir -p $VD/state; echo 1 > $VD/state/loop-kmod; rm -f $VD/state/loop-kmod.pending"
reboot_guest
say "copy system.sqsh into the system image: $(r ". $VD/boot/lib/common.sh >/dev/null 2>&1 </dev/null; grep ' $SYS ' /proc/mounts | cut -d' ' -f1; cp $VD/system.sqsh $SYS/system.sqsh && sync && md5sum $VD/system.sqsh $SYS/system.sqsh | cut -c1-12 | tr '\n' ' '")"
reboot_guest
boot_mini nested || exit 1
r "grep -a 'sqsh\]' $SYS/veradroid.log | tail -2 | cut -c1-160; for d in /sys/block/loopd*; do echo \"\${d##*/}: \$(cat \$d/loop/backing_file) mode=\$(cat \$d/loop/vd_mode) \$(cat \$d/loop/vd_extents)\"; done"
stop_mini
full_umount
say "fsck: $(r "e2fsck -fn $IMG > /tmp/ld-fsck.log 2>&1; echo rc=\$?; tail -1 /tmp/ld-fsck.log")"
say "sqsh: $(r "mkdir -p /tmp/ldro; mount -o loop,ro $IMG /tmp/ldro && md5sum /tmp/ldro/system.sqsh $VD/system.sqsh | cut -c1-12 | tr '\n' ' '; rm -f /tmp/ldro/system.sqsh 2>/dev/null; umount /tmp/ldro")"
r "mount -o loop $IMG /tmp/ldro && rm -f /tmp/ldro/system.sqsh && sync; umount /tmp/ldro; echo removed-copy"
say "dmesg: $(r "dmesg | grep -i 'Unable to handle\|BUG:\|I/O error\|EXT4-fs error\|EXT3-fs error\|SQUASHFS error' | head -3") / $(r "dmesg | grep vdloop | tail -4")"
say DONE
