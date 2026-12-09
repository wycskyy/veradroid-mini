#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Build VeraDroid-Mini.zip containing ONLY ONE self-contained ASCII-named entry script:
#   VeraDroid-Mini-Install.sh  (displayed on bookshelf as "VeraDroid Mini 安装")
# with installer/bootstrap-mini.sh embedded directly inside so both online and
# offline installs work cleanly with a single bookshelf file.
set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
BOOTSTRAP="$SCRIPT_DIR/bootstrap-mini.sh"
OUT_ZIP=${1:-"$SCRIPT_DIR/VeraDroid-Mini.zip"}
ENTRY_NAME="VeraDroid-Mini-Install.sh"

[ -f "$BOOTSTRAP" ] || { echo "ERROR: missing $BOOTSTRAP" >&2; exit 1; }
sh -n "$BOOTSTRAP"
if grep -q '__VERADROID_MINI_BOOTSTRAP_EOF__' "$BOOTSTRAP"; then
    echo "ERROR: bootstrap-mini.sh contains heredoc sentinel" >&2
    exit 1
fi

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

ENTRY_PATH="$STAGE/$ENTRY_NAME"
cat > "$ENTRY_PATH" <<'__HEADER_EOF__'
#!/bin/sh
# Name: VeraDroid Mini 安装
# Author: ajie / wenjin.jp
# Icon: data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAKAAAADwCAAAAACiKjAGAAAP80lEQVR42u2dCVyVxfrHfwfOEVRA2dxQWVIRRAQFt1wqNZXcwiU/YbmUWpmaqVEXSS3NcpfsZqlZmabkflWuS3aVQFRwQ0TcUFBQBEH2w4Ez/5l533OAewWU4/H4r3k+H995Znnf83WWZ+adeWdQEDzbYgYBKAAFYLWilBzFM4hGRBE/ySLW5+izIgrRiv+GdfDZsTZEFLEAFIACUAAKQAEoAAWgABSAf9N3ksri2QpZUZLq0B2Z0TU+zPJl7mRfulfdG++odklbynS+HuPx6+Hq31C4yErlqOWE5FpI6j8IKbOtEbALkSVrt2uVifrQ+GF63wRCDjwMSU9WXRHvBawHSuooICq7RsD6OsVuSPzUqhL50n8+j/OOV3UOmt0mZDPX3Gnc5Jqf9RIh+aGhy3ddZc96uYpEzxWR4naPnoPVAWIpIXl1mRJKiNqOKXU7eTmWx7fycmBO8y4+3vVkwAxezcbfI+SiVL0tPb25Yu3nLd/ZMMBOUtz6NTcQ0JcGBTIlnpBdjORwKQ25PZaqwWp1xGlCaGt4OY4/YXOTckBgJA0Ziny1+p+5hEwB/M9paUjKcNYsz6nVrDpPzqIh5xcZBIiLhGyhjgeNGgl43ZPbwFLeapjcw6ASOfCMWQVAUOpgyFFTMEYjJ1oM1KMOBfxS16AMAgyhlYoW3lxCHlgCR2lTPhR2k6bzlQBL1bGIpUm+nU+vZEhFwO8JWScBFpLBjbPpA1YsSCZE210GbEvL4vaCuVkGArpKWZdAyAbJPoyjFewMIeEccI+tuWXDlEIynpZbBiEfVwSk8b8zwIIhsMJXhBR3ABpdJ+SQDLiGkLSmtPUV1wSorLZZJkd3x6jfvDyBTdw2ELc5QCatUizyblAeyopbwt072MEizxFNKt5J872YufP3IJ/dGXUOyAgP1hsY+si16UDST5MM6EmobOqOV+pTI5h+BGhDcy9UCm7Bbjuex1Tb7wLNH3IjNdRXmMuzxx3gvcXBYDjYF+niLzA3dpJhfXG4BnUHU8At2kpzc+aNwHOS/gf/NZLy5Vy5X/k+674yYKb8I7xvKyv/Qa2c0NHAwULmQWoE3XkJIwnItzIzM7Pv06d3mt4SPQ+s97FrE1X5vlD6Pzip99E7+zKX2u77cjd9nRoFbjoN6UmYjObRl5gaQJUgmpH7qUlhjWAtC5xIiMYG6Ebbw0pdI1F22EuTbgNrJE6ywS+inYfDFdZypEbyDSG3GtOSLjKsFdPKnsfCedVTnqWNcdm8k9T/oh6QWeTvAr8sJDKgJjb2OrPmpMClHLAZtdbZi+eyHrCXDNiGJro+JzSdGAqIn1m4mzRYKZJN6xboARtl6Q0uB9RJVFuUA2JCqRy8Sm+oFz0RQ02lPw0+LuvukTxv5lIb8hYhC3hYb5YvmuipFQCzo3+YwOt2qg4Q3RJYRPpocMBcavXxdja7cXVZDYAKCUohTV3XOIlu42V7/aqmUpDK3TnzXHGNdd2uvUXC7cojV7e2d+PVD2sW5UBUeTzApyKVAMVLkwAUgAJQAApAASgA/0oTmPPmPgNI80URC0ABKAAFoAAUgAJQAApAASgAn9GXpkeRe2Gwm6HzfJuGsa1kfesF+w+g15XBbCofN9dhpPdDEjy6VFqGmEdqlhjw5WouV2gBHNBFDEArUq5jJlcigV8elqAamffIX31ULatkd7W26jQrjpmwDm69y528DdWk0Y7LNx2geg13NuRWV7mTZ5gM0AprSlglWU21qsRlNNbtMxXgWNzZSp39VzC26kTfNMPELBMBdvPjzSQMbfpXnchuHdLfM1UdnIq4KCQexJTqbh84EeFbTAT4miPNwjBYj6s21XJXvJdmGkCLSdhxfiPG2lTfln40y55por74XWXZoALF+zWk6jUDt0wE6BSIVPRzrynZAk+TjWbY94vTakxl+bPSVIA9fPDcwOqGRpLeaY6BY6dajGaMLk9iNCNG1AJQAApAASgAH6N3NOYnceRvkYNE1EEBKAAFoAAUgAJQAArApwdYWNWg7F6l7b3kf5Z4srRPHlDdcyXwmV0msMN5hxSU3DiYXvMD3HU/ty9UGi9mN3qx4q32bKUuxXu3PiDToWF57L2fY+73lSZfi44tGvRTtcPRama3VmG4f/9PsNMq/DPsloI+wSjm9ECE5L/fEG9oytycnVtA5ezs/Lru1gYqelkBDE/T71zqXP7g/Zichi5kSW9PR5ZDTpqqZ7eqG1HfXlhn8RC2aS+/8CIKTsHdBpofYM52Nt/Bu62p806g7ZFXN2aFq/lOvlJ5f59ePmg1efupZLNSFfedlF9uEtvq4k8dre/er23btq2VtRry5wZkhLjJeiJeBw68jO13fWx+5SE3btBLAOB7vK9Z9gkgx6v1QRqiNbvZhkWXgO+O37y/mxnM/DXApWI3ecq94k7LxBYGvJOsOT/hzTKcPIXRKLjkOfpTv3bI/QhvTV55Qt4pperGsqZpdL1+R5n3YnNW1extBrPy2VM2CIhJa7qe1fOTtKrZ44+WFR6e8jtyztHKzPeHKuvWCnBg0jLXRiG8bWapBw7/tLcTZqXCTqUKkFty4zvYOh9wjvho1L5G/qev9lJ81tIOtttYXMPC7cBLaY1ZQY6iF02RorfuwTt9gIgIJC3mm2SpvLqjVoDt1y/IGWHG11SjEH8NTXCY7/XDF6VSgnq07SbS30aA+tOcxuToJ3EYVeklOh0MsPiG1Bpv6IJZrnnTmuy7G1b57es+SFLW8rXz8hKM+yBW0mP6oyli0CKV6pF5Upjtu3h7tNaeZvC8n6YvptnyA15D3r94XIl2M3DLfA+6ufagNYK0SdmjX9dToRjPL6HKbry6MThoQahf7QDzA3NRf9UDqqW+0+/gbjRHwKXmX1FvhK6I6e0NmT38evVvS1SRZxDzHz+kB8m3B0mXf76rqAPEpVh4SIvgaMa2++IcfdDsQrywcUfQr+hdO8BfEuilDjOnb4YNbxFZxx8df+S7UG+S/zLyIaVfzr0cAaXDCJqts3hQWOmHPOP/lI662AZ1aznxNTcGGB0NzExXDVH8O+aiVafaAfbydd5FK5m5ecmdlfCP6V5PTr11nC7FfrnzCI61K30pATOpHZn/4hIetLaQu3P+5AcwQCOvqVy+pmIBOQjs9XkW0po69Dw2Ea/Vsg56HpvGjO/H41shpWWvmL668LLiBg2Yez9f3tF5Mi6SVgOAmo3/XpvLQSPuLpW8xwdgdRMe/MawsKyyjC6YeuyCWXBt+2K23p+MZkB8x/Q91FbrZdpNJrrV9sz+szMyMqbB/hB1RlV6QmkcXCRt9yZqr9b1zQ3he9rj2YZ5JJU5YUA99GltyGgmEW0LcMRi2SVsfvhxLmrk5BQ4Om79FlkDFlk6WlSI+qxLy5hmUl+UOmaM4wuDJmrW8T2/RdFmz/GK6Z/etxCHPkdtBwvjsb+BIm0FOnyrdNxXp0kyO0thE9kEaycm9bGfpvkJipVlB16BYkm4A5zCKw4W1sKi42HJW/rHB+yAlzZb+dkQh9Gdbap2N9vZDE3eUWBMcdWDhRoAh+FtkjMur6v5EbIQG3SA9RyZWHLARMutpDNtvHS0c2cIWBo9oLbSIIWcm2ELtGS7vPebr2aANn3a4/k08lt9bK4l4IfNT0/LZEr0CpoJoVRZ1Hwf2dP6Gx47v/VR/nkUIZv91xfwoB+76naZe7d+yDJhwbqOn0tjrwxCAntE7twyleXo2cGltQQUq53irU4ACkABKAAFoAAUgAKw5Ouu1gojiXXXr0tqJKxhwHrLx7gZ5HPLsAFryaCzxgU8O6jEoCL+7qyx69jZ7wwC3GT8VrDJIMAE4wMmGASYb3zAfGGoBWBtxHnlx5X8DVeubFjRv/DwEp2qMMPQ7eNokn37Gtbil2r5Kbvf9ORI5hbHSX7r6ViWwzUrPuHcz79HNLPAZQe123xmDw+8FQ7bANiWoFj7dAAB1z/Z9aYLLELMARvgI7YDa2Fhy71SvIW09uGmDbDcXgK/Aua5DvQ58rQA1UnsmkZJ5ZNF+d6N5WwB4IIWbfLZThczL6gueywNTH3OKg8KK+ST4ltPoYjrW7DZ4WQ2ga6lxZrN+iqrIGxiBo3PWncucrns8NVSWvAsU2/MU/bB7x+ydalWd59KHfz+dXZty3Z8pTcD7r5DlRZB+CSVx2pZYYaotPt5NkPrt7wn0z52rQcsLUxdgKdVxDp5cTq71gXWsRNgtcGulxCJDtD8zIIvECvbnrhEPDCkG/WOwbmnA/hlCHf6stMrWw6VA6UDsvcVS6syFvLiTKcfVh6K+MVjgF3pLJa1WU/HzKik1Rk+ox8zhV3tPkcoP8w2Oncoes7C2r0YMxLTb+BsZ9dJk1xSGjRGEN8gVnjgcX+s+hH1Q8dH5dH8N8+TVmhBSAu4EH7OrzKB3LdBkxy+0ReTKz/wraoIavNJQBWSrLe10gmfLvpfkpxXPGF7fadTA3zKfAeHw3zCANy1V25NmY1PN8LoOdgo9YDHG2OxYLNH31vsHHLk6nLQWcpBdFqVwe6N5ztTzXuHpRJytMn7RF1I0tvjcXPw8QE3kuyhpNQmiSyczA/Q/l9A1J/JV2YyQ2nn+z7TNErP93YRUtILxgd8iZAZ9UvJ4MXkmlkUyWnBANXFasIvFNBjzvcH7hNS+s02evuDLyzrXTtykmjpu9uwA4SU7fA1OmAYuaLCWbLseUI6ehSThQxQLxTQmy8vHWhHSzqCkFRWzL+xk9EP+2PYJULeM3ojmZEeq8F65+0n1iWk3pvtSA2vs+47BYelatqmZ3lduJBwh3rjBvaa9QXr/8KLTp06Tcc2u/ZO6rzG+I3kictfe6XJyvgEVgYBtjM+YDuDAIOMDxhkEOBkH2Pz+Uw2CLDOXmNPv+2tY9hrp9OJsC5GaylWXcJOOBk6HqwzdaqYWRCAAlAACkABKAAFoAAUgI8omf9ITw4pX32Lm2/wE5VPFrBBP7uyfvo/nQiXfiYEPJU0Rrt0hNvJpBG/Jln26XU2LifTe4TyeI+SUy/sLLyKHn1omsLE7jtLEws7jFSaoIhdT6uT084jtnlkyZy39+YWnH/1o6tJSCel9/Dg+rQ397KpuKL7eHDhzWkpZ0xRBx2aJl7seVF9tWOcdexV24twd7P1uibHdbV1bZos674uzbrGm6SRdIq/2JtEOzcosVCpejqy/TkWusnhijp9rVQVmwTQN17j0C6iI3xLuvv9/pC/WKWO4oxn8otOtzdJK7Zt6gLPP3zRY02Iys8zis0S8plCBRRcv7PDg1eFhZpmnQxoxk/iS/QHZTqtcGpJebCWnFtGNvypeWDIl+hPxA7qD9G7vd5LVR6sOLGb7ZJR2jw7htpxin1Fr2c7Kwyt+yz1JHUq8cGa1dQn2pMo5sP0UvkAnsp/r+7ZEfH36v4+gMoq6qbIwb8MoIKIHBSAAvD/N+D/AQ+Qh8OEB+/TAAAAAElFTkSuQmCC
# DontUseFBInk
#
# Self-contained Kindle bookshelf installer for standalone VeraDroid Mini.
# Works both online (Wi-Fi) and offline (local veradroid-mini-*.tar.gz).
{
trap '' PIPE
PATH=/usr/bin:/bin:/usr/sbin:/sbin:$PATH
export PATH

lipc-set-prop com.lab126.powerd preventScreenSaver 1 2>/dev/null || true
trap 'lipc-set-prop com.lab126.powerd preventScreenSaver 0 2>/dev/null || true' EXIT

VD=/mnt/base-us/veradroid-mini
SCRIPT_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd || echo /mnt/us/documents)
B="$VD/tmp/bootstrap-mini.sh"
if ! mkdir -p "$VD/logs" "$VD/tmp" 2>/dev/null; then
    B="/tmp/bootstrap-mini.sh"
fi

cat > "$B.part" <<'__VERADROID_MINI_BOOTSTRAP_EOF__'
__HEADER_EOF__

cat "$BOOTSTRAP" >> "$ENTRY_PATH"

cat >> "$ENTRY_PATH" <<'__FOOTER_EOF__'
__VERADROID_MINI_BOOTSTRAP_EOF__

# 内嵌的安装器只在打包那天是最新的：用户手里的 zip 可能是几周前下的（2026-12-08 实测线上 zip 里还是 0.2.3 时代的安装器，
# 之后加的存储预检、binder 预检、机型识别都没生效）。联网时先取线上最新的 bootstrap-mini.sh，取不到（离线）再用内嵌的。
BS_URL=${MINI_BOOTSTRAP_URL:-https://veradroid.wenjin.jp/static/bootstrap-mini.sh}
if command -v curl >/dev/null 2>&1; then
    for _tls in "" "-k"; do
        if curl -fsSL $_tls --connect-timeout 8 --speed-time 20 --speed-limit 1024 --max-time 60 "$BS_URL" -o "$B.net" 2>/dev/null \
           && [ -s "$B.net" ] && grep -q '^MINI_BUILD=' "$B.net" && sh -n "$B.net" 2>/dev/null; then
            mv -f "$B.net" "$B.part"
            break
        fi
        rm -f "$B.net" 2>/dev/null
    done
fi

if [ -s "$B.part" ] && sh -n "$B.part" 2>/dev/null; then
    mv -f "$B.part" "$B"
    chmod 755 "$B"
    MINI_SCRIPT_DIR="$SCRIPT_DIR" exec sh "$B"
fi

rm -f "$B.part"
if command -v eips >/dev/null 2>&1; then
    eips -c >/dev/null 2>&1 || true
    eips 1 4 "VeraDroid Mini installer extract failed." >/dev/null 2>&1 || true
fi
sleep 5
exit 1
}
__FOOTER_EOF__

chmod 0755 "$ENTRY_PATH"
sh -n "$ENTRY_PATH"

mkdir -p "$(dirname "$OUT_ZIP")"
rm -f "$OUT_ZIP"
if command -v python3 >/dev/null 2>&1; then
    python3 - "$ENTRY_PATH" "$OUT_ZIP" "$ENTRY_NAME" <<'__PY_EOF__'
import sys, time, zipfile
src, out_zip, arcname = sys.argv[1], sys.argv[2], sys.argv[3]
with open(src, "rb") as f:
    data = f.read()
zi = zipfile.ZipInfo(arcname, time.localtime()[:6])
zi.compress_type = zipfile.ZIP_DEFLATED
zi.create_system = 3  # Unix
zi.external_attr = (0o100755 << 16)
zi.flag_bits |= 0x800  # UTF-8 filename flag for Windows/macOS/Linux
with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    zf.writestr(zi, data)
__PY_EOF__
else
    (cd "$STAGE" && zip -q -X "$OUT_ZIP" "$ENTRY_NAME")
fi
unzip -tq "$OUT_ZIP" >/dev/null || { echo "ERROR: $OUT_ZIP failed unzip -tq" >&2; exit 1; }
chmod 0644 "$OUT_ZIP"
echo "[mk-installer-zip] built $OUT_ZIP"
