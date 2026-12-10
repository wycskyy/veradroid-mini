#!/bin/sh
# cmpd.sh <ko> [MB]: attach a fresh test image (mode 1), compare it block by block with the image file read through vfat
KO=$1; MB=${2:-32}; T=/mnt/base-us/ldcmp.img; L=/sys/block/loopd0/loop
grep -q '^vdloop ' /proc/modules || insmod $KO
[ "$(cat $L/vd_mode)" = 0 ] || losetup -d /dev/loopd0
rm -f $T; i=0; while [ $i -lt $MB ]; do dd if=/dev/urandom bs=1048576 count=1 2>/dev/null; i=$((i+1)); done > $T; sync
echo 3 > /proc/sys/vm/drop_caches
n=$((MB * 256)); b=0; bad=0; first=
echo $T > $L/vd_attach || exit 1
echo "extents: $(cat $L/vd_extents)"; dmesg | grep vdloop | tail -1
while [ $b -lt $n ]; do
  x=$(dd if=$T bs=4096 skip=$b count=64 2>/dev/null | md5sum | cut -c1-8); y=$(dd if=/dev/loopd0 bs=4096 skip=$b count=64 2>/dev/null | md5sum | cut -c1-8)
  if [ "$x" != "$y" ]; then
    k=$b; while [ $k -lt $((b + 64)) ]; do
      x=$(dd if=$T bs=4096 skip=$k count=1 2>/dev/null | md5sum | cut -c1-8); y=$(dd if=/dev/loopd0 bs=4096 skip=$k count=1 2>/dev/null | md5sum | cut -c1-8)
      [ "$x" != "$y" ] && { bad=$((bad+1)); [ -z "$first" ] && first=$k; [ $bad -le 6 ] && echo "diff at 4k block $k"; }
      k=$((k+1)); done
  fi
  b=$((b + 64))
done
echo "blocks=$n bad=$bad first=$first"
od -A d -t x1 /mnt/base-us/../base-us 2>/dev/null | head -0
dd if=/dev/loop0 bs=512 count=1 2>/dev/null | od -A d -t u1 | sed -n 1,2p
losetup -d /dev/loopd0; rm -f $T
