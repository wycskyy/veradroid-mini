#!/bin/sh
# vdt1.sh <vdloop.ko> <mode: 1|2>: on a scratch image only. Attach, write+checksum, detach, fsck, reread via the normal loop.
KO=$1; MODE=${2:-1}
T=/mnt/base-us/ldtest.img; MNT=/tmp/ldmnt; L=/sys/block/loopd0/loop
fail() { echo "FAIL: $*"; exit 1; }
# busybox mount -o loop does not always free its loop device on umount (OA2 / KT4): it would keep the image open for writing
freeloops() { for b in /sys/block/loop[0-9]*/loop/backing_file; do grep -q ldtest $b 2>/dev/null || continue; n=${b#/sys/block/loop}; n=${n%%/*}; losetup -d /dev/loop$n 2>/dev/null || losetup -d /dev/loop/$n; done; }
freeloops
grep -q '^vdloop ' /proc/modules || insmod "$KO" || fail insmod
M=$(cut -d: -f1 /sys/block/loopd0/dev)
[ -b /dev/loopd0 ] || mknod /dev/loopd0 b $M 0
[ "$(cat $L/vd_mode)" = 0 ] || losetup -d /dev/loopd0
rm -f $T; dd if=/dev/zero of=$T bs=1048576 count=${VDT_MB:-96} 2>/dev/null || fail dd
FS=ext3; case "$(uname -r)" in 3.0*) ;; *) FS=ext4 ;; esac
mke2fs -F -q -t $FS $T 2>/dev/null || mke2fs -F -q -j $T || fail mkfs
# the emulator's mke2fs may enable ext4 features an old kernel cannot mount: fall back to ext3 then
mkdir -p $MNT; if mount -o loop -t $FS $T $MNT 2>/dev/null; then umount $MNT; sync; else for b in /sys/block/loop[0-9]*/loop/backing_file; do grep -q ldtest $b 2>/dev/null || continue; n=${b#/sys/block/loop}; n=${n%%/*}; losetup -d /dev/loop$n 2>/dev/null || losetup -d /dev/loop/$n; done; FS=ext3; mke2fs -F -q -t ext3 $T 2>/dev/null || mke2fs -F -q -j $T; echo "fs: ext3 (ext4 from this mke2fs does not mount)"; fi
# busybox mount -o loop does not always free its loop device on umount: it would hold the image open for writing
for b in /sys/block/loop[0-9]*/loop/backing_file; do grep -q ldtest $b 2>/dev/null || continue; n=${b#/sys/block/loop}; n=${n%%/*}; losetup -d /dev/loop$n 2>/dev/null || losetup -d /dev/loop/$n; done
sync
if [ "$MODE" = 2 ]; then
  bk=$(cat /sys/block/loop0/loop/backing_file); off=$(cat /sys/block/loop0/loop/offset)
  echo "$T $bk $off" > $L/vd_attach || fail attach2
else
  echo "$T" > $L/vd_attach || fail attach
fi
echo "attached: mode=$(cat $L/vd_mode) dio=$(cat $L/dio) ext=$(cat $L/vd_extents) file=$(cat $L/backing_file) size=$(cat /sys/block/loopd0/size)"
dmesg | grep vdloop | tail -3
AM=$(cat $L/vd_mode); [ "$AM" = "$MODE" ] || echo "NOTE: mode $AM, wanted $MODE"
# image must be write-protected and undeletable while attached
( echo x >> $T ) 2>/dev/null && fail "image writable while attached"
rm -f $T 2>/dev/null; [ -f $T ] || fail "image deleted while attached"
losetup /dev/loopd0
mkdir -p $MNT; mount -t $FS /dev/loopd0 $MNT || fail mount
i=0; while [ $i -lt 12 ]; do dd if=/dev/urandom of=$MNT/f$i bs=65536 count=$((20 + i * 7)) 2>/dev/null; i=$((i+1)); done
cp -a /bin $MNT/bin 2>/dev/null; sync
(cd $MNT && md5sum f* > /tmp/ld.md5)
echo "1st read (in-cache) check: $(cd $MNT && md5sum -c /tmp/ld.md5 2>&1 | grep -vc ': OK$') bad"
umount $MNT || fail umount
losetup -d /dev/loopd0 2>&1 && echo "detach busy-check ok"
mount -t $FS /dev/loopd0 $MNT 2>/dev/null && fail "mounted after detach"
dmesg | grep vdloop | tail -1
e2fsck -fn $T > /tmp/ld.fsck 2>&1; echo "fsck rc=$?"; tail -1 /tmp/ld.fsck
mount -o loop,ro -t $FS $T $MNT || fail "normal loop mount"
bad=$(cd $MNT && md5sum -c /tmp/ld.md5 2>&1 | grep -vc ': OK$')
echo "reread via normal loop: $bad bad of $(wc -l < /tmp/ld.md5)"
umount $MNT; freeloops
# again through vdloop after normal-loop use (cache coherence the other way)
echo "$T" > $L/vd_attach || fail reattach
mount -t $FS -o ro /dev/loopd0 $MNT || fail remount
bad2=$(cd $MNT && md5sum -c /tmp/ld.md5 2>&1 | grep -vc ': OK$')
echo "reread via vdloop: $bad2 bad"
umount $MNT; losetup -d /dev/loopd0
[ "$bad" = 0 ] && [ "$bad2" = 0 ] && echo "VDT1_PASS mode=$AM" || echo VDT1_FAIL
rm -f $T
