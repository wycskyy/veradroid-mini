#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Build VeraDroid Mini online-update artifacts for https://veradroid.wenjin.jp/static/:
#   - veradroid-mini-boot.tgz  (boot/, models/, entries/VeraDroid-Mini.sh)
#   - MiniStub.apk             (copied from android/MiniStub/MiniStub.apk)
#   - mini-latest.json         (manifest with SHA256 hashes)
#
# Usage:
#   sh builder/mk-mini-ota.sh [out_dir] [build] [version] [notes]
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_DIR=$(cd "$SCRIPT_DIR/.." && pwd)
OUT_DIR=${1:-/tmp/veradroid-mini-ota}
BUILD=${2:-0.2.2}
VER=${3:-0.1.0}
NOTES=${4:-"v0.2.2：下拉面板新增屏幕方向切换、防旧离线包原地 TP、自动扩容防微信读书空间不足、排障显示真实可用内存"}
BASE_URL=${MINI_STATIC_URL:-https://veradroid.wenjin.jp/static}
MINISTUB_APK="$REPO_DIR/android/MiniStub/MiniStub.apk"

[ -f "$MINISTUB_APK" ] || { echo "ERROR: missing $MINISTUB_APK (run android/MiniStub/build.sh first)" >&2; exit 1; }

# Syntax check all host boot & entry scripts before packing
find "$REPO_DIR/host/boot" "$REPO_DIR/host/entries" -name '*.sh' | LC_ALL=C sort | while IFS= read -r _sh; do
    sh -n "$_sh" || { echo "ERROR: sh -n failed on $_sh" >&2; exit 1; }
done

STAGE=$(mktemp -d /tmp/mini-ota-stage.XXXXXX)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$OUT_DIR" "$STAGE/entries"

cp -a "$REPO_DIR/host/boot" "$STAGE/boot"
cp -a "$REPO_DIR/host/models" "$STAGE/models"
cp -f "$REPO_DIR/host/entries/VeraDroid-Mini.sh" "$STAGE/entries/VeraDroid-Mini.sh"
if [ -f "$REPO_DIR/host/bin/vdprefetch" ]; then
    mkdir -p "$STAGE/bin"
    cp -f "$REPO_DIR/host/bin/vdprefetch" "$STAGE/bin/vdprefetch"
fi
if [ -n "${VDMINIPANEL_BIN:-}" ] && [ -f "$VDMINIPANEL_BIN" ]; then
    mkdir -p "$STAGE/bin"
    cp -f "$VDMINIPANEL_BIN" "$STAGE/bin/vdminipanel"
elif [ -f "$REPO_DIR/host/bin/vdminipanel" ]; then
    mkdir -p "$STAGE/bin"
    cp -f "$REPO_DIR/host/bin/vdminipanel" "$STAGE/bin/vdminipanel"
fi

find "$STAGE" \( -name '.DS_Store' -o -name '._*' -o -name '*.rej' -o -name '*.orig' \) -delete
find "$STAGE" -type d -exec chmod 0755 {} +
find "$STAGE" -type f -exec chmod 0644 {} +
chmod 0755 "$STAGE/boot/"*.sh "$STAGE/boot/direct-boot/"*.sh "$STAGE/entries/VeraDroid-Mini.sh" "$STAGE/bin/"* 2>/dev/null || true
[ -f "$STAGE/boot/lib/auto-update.sh" ] && chmod 0755 "$STAGE/boot/lib/auto-update.sh"

BOOT_TGZ="$OUT_DIR/veradroid-mini-boot.tgz"
if [ -d "$STAGE/bin" ]; then
    COPYFILE_DISABLE=1 tar -czf "$BOOT_TGZ.tmp" -C "$STAGE" boot models entries bin
else
    COPYFILE_DISABLE=1 tar -czf "$BOOT_TGZ.tmp" -C "$STAGE" boot models entries
fi
gzip -t "$BOOT_TGZ.tmp"
mv -f "$BOOT_TGZ.tmp" "$BOOT_TGZ"
chmod 0644 "$BOOT_TGZ"

cp -f "$MINISTUB_APK" "$OUT_DIR/MiniStub.apk"
chmod 0644 "$OUT_DIR/MiniStub.apk"

sha256_file() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

BOOT_SHA=$(sha256_file "$BOOT_TGZ")
APK_SHA=$(sha256_file "$OUT_DIR/MiniStub.apk")

cat > "$OUT_DIR/mini-latest.json" <<EOF
{
  "version": "$VER",
  "build": "$BUILD",
  "boot_url": "${BASE_URL%/}/veradroid-mini-boot.tgz?v=${BOOT_SHA:0:8}",
  "boot_sha256": "$BOOT_SHA",
  "ministub_url": "${BASE_URL%/}/MiniStub.apk?v=${APK_SHA:0:8}",
  "ministub_sha256": "$APK_SHA",
  "notes": "$NOTES"
}
EOF
chmod 0644 "$OUT_DIR/mini-latest.json"

echo "[mk-mini-ota] built in $OUT_DIR:"
ls -lh "$OUT_DIR/veradroid-mini-boot.tgz" "$OUT_DIR/MiniStub.apk" "$OUT_DIR/mini-latest.json"
cat "$OUT_DIR/mini-latest.json"
