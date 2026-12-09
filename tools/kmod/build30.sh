#!/bin/sh
# build30.sh <name> <scan-dir>: binder.ko + zram.ko for an old 3.0.35 kernel whose config differs from the PW3 / Voyage
# references (5.6.x: no DYNAMIC_DEBUG; PW2 5.4.x: no PREEMPT). Amazon's packages for those firmwares are gone (403), so the
# tree is Amazon's 5.16.2.1.1 linux-3.0.35 with the device's own config; fieldcmp.py then checks the struct offsets binder
# uses against the device kernel image. No MODVERSIONS on 3.0.35: only vermagic has to match.
set -eu
NAME=$1; FS=$2
W=$AOSP_WORK/kmod; O=$W/old30; B=$WORK/binder-all; umask 0
TC=$AOSP_WORK/src/prebuilts/gcc/linux-x86/arm/arm-linux-androideabi-4.9/bin/arm-linux-androideabi-
mkdir -p $O; T=$O/src-$NAME
[ -f $T/Makefile ] || { cp -a $W/linux-3.0.35-amazon $T; chown -R 1000:1000 $T; }
cp $FS/config $O/$NAME.config; cp $FS/config $T/.config
sed -i 's/^CONFIG_LOCALVERSION=.*/CONFIG_LOCALVERSION="-lab126"/' $T/.config
# the initramfs list only shapes the boot image (not the module ABI); the old timeconst.pl dies on a modern perl
sed -i 's/^CONFIG_INITRAMFS_SOURCE=.*/CONFIG_INITRAMFS_SOURCE=""/' $T/.config
# Lab126 FALCON (fast boot BIOS glue) from these old configs does not link against the 5.16 tree; it is a boot driver, not
# anything binder or zram touch, so the build tree goes without it (the device config file in old30/ stays untouched)
# CONFIG_FALCON gets selected back by oldconfig; its block driver (two functions fbios.c calls) is not in the 5.16 tree.
# Weak stubs let vmlinux link: it is only built to check struct offsets, nothing of it goes into the modules.
grep -q falcon_stub $T/arch/arm/kernel/Makefile || { printf 'int __attribute__((weak)) falcon_part_num_parse(void) { return 0; }\nint __attribute__((weak)) falcon_blk_kernel_sbios_call(void) { return 0; }\n' > $T/arch/arm/kernel/falcon_stub.c; echo 'obj-$(CONFIG_FALCON) += falcon_stub.o' >> $T/arch/arm/kernel/Makefile; chown 1000:1000 $T/arch/arm/kernel/falcon_stub.c; }
sed -i 's/defined(@\([a-z_]*\))/@\1/g' $T/kernel/timeconst.pl
docker run --rm --cpus=8 --memory=8g -v "$AOSP_WORK":"$AOSP_WORK" -w $T vdaosp:7.1 sh -c "
  export ARCH=arm CROSS_COMPILE=$TC; (yes '' | make oldconfig) >/dev/null 2>&1; nice -n 12 make -j8 vmlinux modules_prepare > $O/$NAME.kbuild.log 2>&1 || { tail -20 $O/$NAME.kbuild.log; exit 1; }"
python3 $B/kimg2.py $FS/kernel $O/$NAME.dev > /dev/null; python3 $W/imx41/tools/kimgsyms.py $O/$NAME.dev.Image > $O/$NAME.kallsyms
PREPARED=1 sh $W/kt3/tools/build-binder.sh old30/src-$NAME old30/$NAME.config android-3.0-staging $O/$NAME.kallsyms old30/out-$NAME | tail -3
rm -rf $O/zram-$NAME; mkdir -p $O/zram-$NAME; cp $T/drivers/staging/zram/*.[ch] $O/zram-$NAME/
printf 'obj-m := zram.o\nzram-y := zram_drv.o zram_sysfs.o xvmalloc.o\nccflags-y := -I$(src) -fno-pic -UCONFIG_ZRAM_DEBUG\n' > $O/zram-$NAME/Makefile
docker run --rm --cpus=4 --memory=6g -v "$AOSP_WORK":"$AOSP_WORK" -w $T vdaosp:7.1 sh -c "export ARCH=arm CROSS_COMPILE=$TC; nice -n 12 make M=$O/zram-$NAME modules >/dev/null 2>&1; chmod -R a+rwX $O/zram-$NAME 2>/dev/null || true"
grep -E ' __ksymtab_' $O/$NAME.kallsyms | sed 's/.* __ksymtab_//' | sort -u > $O/$NAME.exported
for m in out-$NAME/binder.ko zram-$NAME/zram.ko; do
  ${TC}nm -u $O/$m | awk '{print $2}' | grep -v '^__aeabi_\|^__gnu_mcount_nc$' | sort -u | comm -23 - $O/$NAME.exported > $O/$NAME.missing || true
  [ -s $O/$NAME.missing ] && { echo "$m: not exported: $(tr '\n' ' ' < $O/$NAME.missing)"; exit 1; }
done
${TC}objcopy -O binary $T/vmlinux $O/$NAME.ours.Image
python3 $W/imx41/fieldcmp.py $O/$NAME.dev.Image $O/$NAME.kallsyms $O/$NAME.ours.Image $T/System.map \
  get_task_mm sys_nice sys_getpriority check_kill_permission get_files_struct put_files_struct __lock_task_sighand dequeue_signal \
  task_tgid_nr_ns get_unused_fd_flags can_nice sys_geteuid do_munmap vm_insert_page special_mapping_fault find_vm_area \
  expand_files fd_install sys_close get_vm_area unmap_kernel_range mmput task_nice > $O/$NAME.fieldcmp 2>&1
grep -v SAME-OFFSETS $O/$NAME.fieldcmp || true
P=$B/kmod-pkg/3.0.35-lab126/$NAME; mkdir -p $P
cp $O/out-$NAME/binder.ko $O/zram-$NAME/zram.ko $P/; ${TC}strip --strip-debug $P/binder.ko $P/zram.ko
for m in $P/*.ko; do strings $m | grep ^vermagic=; done
