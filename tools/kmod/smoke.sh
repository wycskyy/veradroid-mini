#!/bin/bash
# smoke.sh <machine> <tag> <kit-dir>: boot, copy the kit, run kmod-test.sh, shut down
. $WORK/binder-all/emu_lib_wd.sh
emu_up "$1" "$2"
for i in $(seq 1 90); do $SSH true 2>/dev/null && break; sleep 10; done
SCP="scp -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -P $PORT"
$SSH "rm -rf /mnt/us/vd-kmod-test"; tar -C "$(dirname $3)" -cf - "$(basename $3)" | $SSH "tar -xf - -C /mnt/us/"
$SSH "sh /mnt/us/vd-kmod-test/kmod-test.sh"
