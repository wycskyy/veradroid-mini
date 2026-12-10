#!/usr/bin/env bash
# ldrepro.sh <machine> <tag> <boot.tgz> <vdloop.ko> [secs]: Mini start with vdloop on, poll vd_debug + Writeback
M=$1; TAG=$2; TGZ=$3; KO=$4; SECS=${5:-480}
B=$WORK/ld-build; QA=$WORK/qa
cd $B; rm -f $QA/run-$TAG/stop $QA/run-$TAG/up
nohup bash ld-hold.sh $M $TAG 2 > $TAG.hold.log 2>&1 < /dev/null &
for i in $(seq 1 200); do [ -f $QA/run-$TAG/up ] && break; sleep 3; done
E=$(cat $QA/run-$TAG/ssh); VD=/mnt/base-us/veradroid-mini; SYS=/mnt/base-us/system/veradroid-mini
sleep 30
$E -n "rm -rf $VD/boot"; $E "tar -xzf - -C $VD" < $TGZ
r=$($E -n uname -r); d=$($E -n "ls -d $VD/boot/kmod/extra/$r/*/vdloop.ko $VD/boot/kmod/extra/$r/vdloop.ko 2>/dev/null" | tr '\n' ' ')
for f in $d; do $E "cat > $f" < $KO; done
echo "replaced: $d"
$E -n "mkdir -p $VD/state; echo 1 > $VD/state/loop-kmod; rm -f $VD/state/loop-kmod.pending; nohup sh $VD/boot/veradroid.sh > /tmp/ld-mini.log 2>&1 < /dev/null &"
t=0
while [ $t -lt $SECS ]; do
  sleep 10; t=$((t+10))
  $E -n "echo \"--- t=$t up=\$(cut -d' ' -f1 /proc/uptime) wb=\$(awk '/^Writeback:/{print \$2}' /proc/meminfo) booted=\$([ -f /dev/shm/veradroid-mini/booted ] && echo 1 || echo 0)\"; for d in /sys/block/loopd*; do [ \$(cat \$d/loop/vd_mode) = 0 ] && continue; echo \"\${d##*/}: \$(cat \$d/loop/vd_debug | head -6 | tr '\n' '|')\"; done; dmesg | grep -c 'blocked for more'"
done
$E -n "grep -a 'vdloop\|sqsh\]\|storage: mounted\|loop dio\|swapfile' $SYS/veradroid.log | tail -8 | cut -c1-160; dmesg | grep -A12 'blocked for more' | head -30"
