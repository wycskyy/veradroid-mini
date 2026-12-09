#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# KUAL action: Launch VeraDroid Mini.
trap '' PIPE
PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH
export PATH

VD=/mnt/base-us/veradroid-mini
[ -f "$VD/boot/veradroid.sh" ] || VD=/mnt/us/veradroid-mini
if [ ! -f "$VD/boot/veradroid.sh" ]; then
    if command -v eips >/dev/null 2>&1; then
        eips -c >/dev/null 2>&1 || true
        eips 1 4 "VeraDroid Mini is not installed yet. Tap Install first." >/dev/null 2>&1 || true
    fi
    sleep 5
    exit 1
fi

export VD
if command -v setsid >/dev/null 2>&1; then
    setsid sh "$VD/boot/veradroid.sh" </dev/null >/dev/null 2>&1 &
else
    nohup sh "$VD/boot/veradroid.sh" </dev/null >/dev/null 2>&1 &
fi
sleep 1
exit 0
