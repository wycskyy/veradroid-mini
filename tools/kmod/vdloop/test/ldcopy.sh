#!/bin/sh
# ldcopy.sh <vdloop.ko> [MB]: page cache cost + speed of reading the (unmounted) system image: normal loop vs vdloop mode 1 / 2
KO=$1; MB=${2:-150}; IMG=/mnt/base-us/veradroid-mini-sys.img; M=/tmp/ldm; L=/sys/block/loopd0/loop
grep -q " /mnt/base-us/system/veradroid-mini " /proc/mounts && { echo "image still mounted"; exit 1; }
grep -q '^vdloop ' /proc/modules || insmod $KO || exit 1
[ "$(cat $L/vd_mode)" = 0 ] || losetup -d /dev/loopd0
mkdir -p $M
cb() { awk '/^(Cached|Buffers):/{s+=$2} END{print s}' /proc/meminfo; }
up() { cut -d' ' -f1 /proc/uptime; }
FS=ext4; case "$(uname -r)" in 3.0*) FS=ext3 ;; esac
bk=$(cat /sys/block/loop0/loop/backing_file); off=$(cat /sys/block/loop0/loop/offset)
for m in loop vd1 vd2 loop; do
  case $m in
    loop) mount -t $FS -o loop,ro $IMG $M || { echo "mount $m failed"; continue; } ;;
    vd1) echo $IMG > $L/vd_attach && mount -t $FS -o ro /dev/loopd0 $M || { echo "attach $m failed"; continue; } ;;
    vd2) echo "$IMG $bk $off" > $L/vd_attach && mount -t $FS -o ro /dev/loopd0 $M || { echo "attach $m failed"; continue; } ;;
  esac
  [ $m = loop ] || echo "  ($m: mode $(cat $L/vd_mode), $(cat $L/vd_extents | cut -d' ' -f1) extents)"
  # the biggest files in the image, read until MB
  F=$(find $M -xdev -type f -size +4096k 2>/dev/null | head -40)
  sync; echo 3 > /proc/sys/vm/drop_caches; sleep 2
  c0=$(cb); t0=$(up); left=$((MB * 1024)); got=0
  for f in $F; do
    [ $left -le 0 ] && break
    k=$(( $(stat -c %s "$f") / 1024 )); [ $k -gt $left ] && k=$left
    dd if="$f" of=/dev/null bs=4096 count=$((k / 4)) 2>/dev/null
    left=$((left - k)); got=$((got + k))
  done
  t1=$(up); c1=$(cb)
  echo "$m: read $((got / 1024)) MB in $(echo "$t0 $t1" | awk '{printf "%.1f", $2-$1}') s, page cache +$(( (c1 - c0) / 1024 )) MB = $(echo "$c0 $c1 $got" | awk '{printf "%.2f", ($2-$1)/$3}') x data read"
  umount $M; [ $m = loop ] || losetup -d /dev/loopd0
done
