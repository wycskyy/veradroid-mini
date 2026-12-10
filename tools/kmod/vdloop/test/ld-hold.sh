#!/usr/bin/env bash
# ld-hold.sh <machine> <tag> [hours]: bring an emulator up (template overlay) and keep it until $QA/run-<tag>/stop exists
QA=$WORK/qa
MACH=$1; TAG=$2; H=${3:-6}
export EMU_TEMPLATE=${EMU_TEMPLATE:-1} EMU_MAX=${EMU_MAX:-9}
. "$QA/emu_lib.sh"; emu_up "$MACH" "$TAG"
echo "$SSH" > "$ST/ssh"
for i in $(seq 1 120); do $SSH -n "echo SSH_OK" 2>/dev/null | grep -q SSH_OK && { echo "SSH_READY iter=$i"; break; }; sleep 3; done
touch "$ST/up"
end=$(( $(date +%s) + H * 3600 ))
while [ ! -f "$ST/stop" ] && [ "$(date +%s)" -lt "$end" ]; do
    kill -0 "$QPID" 2>/dev/null || { echo "QEMU_EXITED"; break; }
    sleep 10
done
echo "HOLD_END"
