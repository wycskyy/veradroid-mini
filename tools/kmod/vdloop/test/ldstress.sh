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
say "== $TAG: kernel $(r 'uname -r') image $(r "ls -la $IMG | awk '{print \$5}'")"
r "rm -rf $VD/boot"; $E "tar -xzf - -C $VD" < $TGZ; r "mkdir -p $VD/state; rm -f $VD/state/loop-kmod* /mnt/base-us/ldstress.md5"
reboot_guest
if [ "${SKIP_BASE:-0}" != 1 ]; then
say "--- baseline (LOOP_KMOD off)"
boot_mini baseline || exit 1
stop_mini
reboot_guest
fi
say "--- vdloop (state/loop-kmod=1)"
r "echo 1 > $VD/state/loop-kmod"
boot_mini vdloop1 || exit 1
say "stress: writing ${MB} MB in /data"
r "df -k $SYS | tail -1; mkdir -p $SYS/data/ldstress; cd $SYS/data/ldstress; i=0; t=0; while [ \$t -lt $MB ]; do n=\$((3 + i % 9)); dd if=/dev/urandom of=f\$i bs=1048576 count=\$n 2>/dev/null; i=\$((i+1)); t=\$((t+n)); done; sync; md5sum f* > /mnt/base-us/ldstress.md5; sync; echo files=\$i mb=\$t"
verify after-write
say "split/fast: $(r 'cat /sys/block/loopd0/loop/vd_extents 2>/dev/null')"
stop_mini
reboot_guest
say "--- vdloop after reboot"
boot_mini vdloop2 || exit 1
verify after-reboot
r "tail -3 /mnt/base-us/veradroid-mini/logs/fsck.log"
say "--- clean stop + fsck"
stop_mini
full_umount
say "fsck: $(r "e2fsck -fn $IMG > /tmp/ld-fsck.log 2>&1; echo rc=\$?; tail -1 /tmp/ld-fsck.log")"
r "mkdir -p /tmp/ldro; mount -o loop,ro $IMG /tmp/ldro && echo ro-mounted"
verify normal-loop-ro
r "umount /tmp/ldro; losetup -a | grep mini-sys; rm -rf /tmp/ldro"
say "dmesg: $(r "dmesg | grep -ci 'oops\|BUG:\|I/O error\|EXT4-fs error\|EXT3-fs error'") errors; $(r "dmesg | grep vdloop | tail -3")"
say DONE
