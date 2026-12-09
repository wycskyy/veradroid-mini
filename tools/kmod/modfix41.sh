#!/bin/sh
# modfix41.sh <name> <scan-dir>: for a 4.1.15 kernel whose GPL package does not reproduce every CRC (5.12.2-5.12.4):
# binder.ko from build-amazon.sh's tree; only the imported symbols listed in $SYMS get the device CRC (their offsets
# were checked with fieldcmp.py first); uinput.ko built from the same tree must match without any change.
set -eu
NAME=$1; FS=$2
G=$AOSP_WORK/kmod/gap41; T=$G/tools; W=$G; cd $W; umask 0
TC=$AOSP_WORK/src/prebuilts/gcc/linux-x86/arm/arm-linux-androideabi-4.9/bin/arm-linux-androideabi-
OUT=$WORK/binder-all/kmod-pkg/4.1.15-lab126/$NAME; mkdir -p $OUT
python3 $T/modcrc.py check amz-binder-$NAME/binder.ko $NAME.crcs | grep -v "^OK" || true
SYMS=$(python3 $T/modcrc.py check amz-binder-$NAME/binder.ko $NAME.crcs | awk '$1 == "DIFF" {print $2}')
[ -n "$SYMS" ] || { echo "nothing to fix"; exit 1; }
python3 $T/modcrc.py set amz-binder-$NAME/binder.ko $NAME.crcs $OUT/binder.ko $SYMS
python3 $T/modcrc.py check $OUT/binder.ko $NAME.crcs | grep -v "^OK" || true
rm -rf amz-uinput-$NAME; mkdir -p amz-uinput-$NAME
cp amz/src-$NAME/drivers/input/misc/uinput.c amz/src-$NAME/drivers/input/input-compat.h amz-uinput-$NAME/
sed -i 's|"../input-compat.h"|"input-compat.h"|' amz-uinput-$NAME/uinput.c
printf 'obj-m := uinput.o\nccflags-y := -fno-pic -I$(src)\n' > amz-uinput-$NAME/Makefile
docker run --rm --cpus=4 --memory=6g -v "$AOSP_WORK":"$AOSP_WORK" -w $W/amz/src-$NAME vdaosp:7.1 sh -c "export ARCH=arm CROSS_COMPILE=$TC; nice -n 12 make M=$W/amz-uinput-$NAME modules >/dev/null; chmod -R a+rwX $W/amz-uinput-$NAME 2>/dev/null || true"
python3 $T/modcrc.py check amz-uinput-$NAME/uinput.ko $NAME.crcs > amz-uinput-$NAME/uinput.ko.crccheck || { grep -v "^OK" amz-uinput-$NAME/uinput.ko.crccheck; echo "uinput CRCs differ"; exit 1; }
cp amz-uinput-$NAME/uinput.ko $OUT/
${TC}strip --strip-debug $OUT/binder.ko $OUT/uinput.ko
sed -n 's/^Linux version .*) \(#.*\)$/\1/p' $NAME.banner > $OUT/uname-v
printf 'binder.ko: Amazon %s tree + device config; the GPL package does not reproduce every CRC of this kernel (networking types differ),\nso the imported %s got the device CRC after fieldcmp.py checked the offsets binder uses. uinput.ko unmodified.\n' "$NAME" "$(echo $SYMS)" > $OUT/BUILD-NOTES
strings $OUT/binder.ko | grep ^vermagic=; ls -la $OUT
