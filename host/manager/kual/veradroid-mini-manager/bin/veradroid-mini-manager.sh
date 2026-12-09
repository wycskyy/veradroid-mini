#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# KUAL entry wrapper for VeraDroid Mini Unified Manager
SELF_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd || echo .)
for _mgr in \
    /mnt/base-us/veradroid-mini/manager/veradroid-mini-manager.sh \
    /mnt/us/veradroid-mini/manager/veradroid-mini-manager.sh \
    "$SELF_DIR/../veradroid-mini-manager.sh" \
    "$SELF_DIR/veradroid-mini-manager-core.sh" \
    "$SELF_DIR/../../../veradroid-mini-manager.sh"; do
    if [ -r "$_mgr" ]; then
        exec /bin/sh "$_mgr" "$@"
    fi
done
echo "veradroid-mini-manager.sh not found" >&2
exit 1
