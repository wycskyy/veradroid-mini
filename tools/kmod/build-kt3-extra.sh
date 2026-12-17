#!/bin/sh
# uinput.ko + zram.ko (zram + zsmalloc in one module) for the KT3 3.10.53-lab126 kernel, from Amazon s own tree.
#   sh build-extra.sh   (runs on the build host; tree kt3/amz already configured with the device config and built)
set -eu
W=$AOSP_WORK/kmod/kt3; T=$W/amz; K=$W/kt3-51621.kallsyms
TC=$AOSP_WORK/src/prebuilts/gcc/linux-x86/arm/arm-linux-androideabi-4.9/bin/arm-linux-androideabi-
umask 0
rm -rf $W/out-uinput $W/out-zram; mkdir -p $W/out-uinput $W/out-zram
cp $T/drivers/input/misc/uinput.c $T/drivers/input/input-compat.h $W/out-uinput/; sed -i "s|\"../input-compat.h\"|\"input-compat.h\"|" $W/out-uinput/uinput.c
printf 'obj-m := uinput.o\nccflags-y := -fno-pic -I$(src)\n' > $W/out-uinput/Makefile
cp $T/drivers/staging/zram/*.[ch] $T/drivers/staging/zsmalloc/*.[ch] $W/out-zram/
sed -i "s|\"../zsmalloc/zsmalloc.h\"|\"zsmalloc.h\"|" $W/out-zram/*.[ch]
# one module: zsmalloc must not register its own module_init/exit against zram s
printf "obj-m := zram.o\nzram-y := zram_drv.o zram_sysfs.o zsmalloc-main.o\nccflags-y := -I\$(src) -fno-pic -UCONFIG_ZRAM_DEBUG\n" > $W/out-zram/Makefile
sed -i "s|^module_init(zs_init);|static int __maybe_unused vd_zs_init_unused(void) { return 0; } /* zs_init called from zram */|; s|^module_exit(zs_exit);||; s|^MODULE_LICENSE.*||; s|^MODULE_AUTHOR.*||" $W/out-zram/zsmalloc-main.c
printf "\nint vd_zs_init(void) { return zs_init(); }\nvoid vd_zs_exit(void) { zs_exit(); }\n" >> $W/out-zram/zsmalloc-main.c
sed -i "0,/^static int __init zram_init(void)/s|^static int __init zram_init(void)|int vd_zs_init(void); void vd_zs_exit(void);\nstatic int __init zram_init(void)|" $W/out-zram/zram_drv.c
sed -i "/^static int __init zram_init(void)/,/^{/{s|^{|{\n\tif (vd_zs_init()) return -ENOMEM;|}" $W/out-zram/zram_drv.c
sed -i "/^static void __exit zram_exit(void)/,/^}/{s|^}|\tvd_zs_exit();\n}|}" $W/out-zram/zram_drv.c
for d in out-uinput out-zram; do
  docker run --rm --cpus=4 --memory=6g -v $AOSP_WORK:$AOSP_WORK -w $T vdaosp:7.1 sh -c "export ARCH=arm CROSS_COMPILE=$TC; nice -n 12 make M=$W/$d modules 2>&1 | grep -E \"error|warning|WARNING\" || true"
done
grep -E " __ksymtab_" $K | sed "s/.* __ksymtab_//" | sort -u > $W/exported.txt
for m in out-uinput/uinput.ko out-zram/zram.ko; do
  ${TC}nm -u $W/$m | awk "{print \$2}" | grep -v "^__aeabi_\|^__gnu_mcount_nc$" | sort -u | comm -23 - $W/exported.txt > $W/$m.missing
  [ -s $W/$m.missing ] && { echo "$m: not exported: $(tr "\n" " " < $W/$m.missing)"; exit 1; }
  ${TC}strip --strip-debug $W/$m; strings $W/$m | grep ^vermagic=; ls -la $W/$m
done
