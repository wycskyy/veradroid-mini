#!/usr/bin/env bash
# ldload.sh <machine> <tag>: boot the template, pick vdloop.ko the way common.sh vdloop_ko does, vdt1 modes 1+2, zram lz4 (3.x)
M=$1; TAG=$2; B=$WORK/ld-build; QA=$WORK/qa
cd $B; rm -f $QA/run-$TAG/stop $QA/run-$TAG/up
nohup bash ld-hold.sh $M $TAG 2 > $TAG.hold.log 2>&1 < /dev/null &
for i in $(seq 1 200); do [ -f $QA/run-$TAG/up ] && break; sleep 3; done
E=$(cat $QA/run-$TAG/ssh)
sleep 40   # let the Kindle framework settle
$E -n "df -k /mnt/base-us | tail -1"
$E "rm -rf /tmp/kmod; mkdir -p /tmp/kmod; tar xf - -C /tmp/kmod" < kmodtree.tar
$E "cat > /tmp/vdt1.sh" < vdt1.sh; $E "cat > /tmp/zt.sh" < zt.sh
$E -n "export VDT_MB=${VDT_MB:-96}"'
r=$(uname -r); v=$(uname -v); K=/tmp/kmod; ko=
for d in $K/extra/$r/*/; do [ -f ${d}vdloop.ko ] && [ -f $K/$r/$(basename $d)/uname-v ] && grep -qxF -- "$v" $K/$r/$(basename $d)/uname-v && { ko=${d}vdloop.ko; break; }; done
[ -n "$ko" ] || ko=$K/extra/$r/vdloop.ko
echo "kernel: $r $v"
if [ ! -f "$ko" ]; then
  # emulator kernel not in any set (custom build): the first set module the kernel accepts (insmod checks every CRC)
  for c in $K/extra/$r/*/vdloop.ko; do insmod $c 2>/dev/null && { ko=$c; echo "no set matches uname -v; kernel accepts ${c#$K/}"; break; }; done
fi
echo "module: ${ko#$K/}"
[ -f "$ko" ] || { echo "NO MODULE"; exit 1; }
sh /tmp/vdt1.sh $ko 1 2>&1 | grep -E "attached|VDT1|FAIL|bad|fsck rc"
sh /tmp/vdt1.sh $ko 2 2>&1 | grep -E "attached|VDT1|FAIL|bad|fsck rc|NOTE"
dmesg | grep -E "vdloop" | grep -v "detached\|devices" | tail -4
z=$(dirname $ko)/zram.ko
case $r in 3.*) [ -f $z ] && sh /tmp/zt.sh $z ;; esac
echo "oops: $(dmesg | grep -ci "oops\|BUG:\|Unable to handle")"; dmesg | grep -i -B2 -A12 "oops\|BUG:\|Unable to handle" | head -60
'
touch $QA/run-$TAG/stop
