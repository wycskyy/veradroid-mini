# emu_lib.sh — run several eink emulators side by side (user OK'd parallel emulators 2026-12-08).
# Usage in a gate script:  . "$QA/emu_lib.sh"; emu_up <machine> <tag>
# Sets: EMU KEY DISK BAK PORT WPORT SSH QPID ST (per-run state dir); installs an EXIT trap that only
# kills THIS machine's QEMU (matched by its disk path) and restores THIS machine's disk.
QA=${QA:-$WORK/qa}
EMU=$WORK/emulators/eink-emulator
KEY=$EMU/build/ssh/id_ed25519
# only real QEMU processes (a shell whose command line merely mentions the disk path must not count)
emu_qemu_pids() { pgrep -f "^[^ ]*qemu-system-[a-z0-9_]* .*machines/$1/disk.qcow2" 2>/dev/null; }
emu_qemu_count() { emu_qemu_pids "$1" | wc -l; }
emu_up() {
    MACH=$1; TAG=$2
    DISK="$EMU/machines/$MACH/disk.qcow2"; BAK="$QA/$MACH-disk.qcow2.bak"
    [ -f "$DISK" ] || { echo "NO_SUCH_MACHINE $MACH"; exit 2; }
    exec 8>"/tmp/emu-mach-$MACH.lock"
    flock -n 8 || { echo "MACHINE_BUSY $MACH"; exit 2; }
    [ "$(emu_qemu_count "$MACH")" = 0 ] || { echo "MACHINE_ALREADY_RUNNING $MACH"; exit 2; }
    [ -f "$BAK" ] && { echo "STALE_BACKUP_RESTORED $BAK"; mv -f "$BAK" "$DISK"; }
    PORT=
    for p in 2232 2242 2252 2262 2272 2282 2292 2302 2312 2322 2332 2342 2352 2362 2372 2382; do
        exec 7>"/tmp/emu-port-$p.lock"
        flock -n 7 || continue
        if ss -ltn 2>/dev/null | grep -qE ":($p|$((p+1)))[[:space:]]"; then exec 7>&-; continue; fi
        PORT=$p; break
    done
    [ -n "$PORT" ] || { echo "NO_FREE_PORT"; exit 2; }
    WPORT=$((PORT + 1))
    ST="$QA/run-$TAG"; rm -rf "$ST"; mkdir -p "$ST"
    cp -a "$DISK" "$BAK"; chmod 644 "$DISK"
    trap emu_down EXIT
    (cd "$EMU" && exec nohup ./eink run --headless --ssh-port "$PORT" --wifi-ssh-port "$WPORT" "$MACH" --qmp-socket -- -action watchdog=debug > "$QA/$TAG-qemu.log" 2>&1 < /dev/null) &
    QPID=$!
    echo "STARTED $MACH pid=$QPID port=$PORT"
    SSH="ssh -i $KEY -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=30 -o ServerAliveInterval=15 -o ServerAliveCountMax=8 -p $PORT root@127.0.0.1"
    echo "$PORT" > "$ST/port"
}
emu_down() {
    set +e   # gate scripts run with set -e: a failing kill must not abort the restore
    [ -n "${QPID:-}" ] && kill -9 "$QPID" 2>/dev/null
    for _p in $(emu_qemu_pids "$MACH"); do kill -9 "$_p" 2>/dev/null; done
    sleep 1
    if [ -f "$BAK" ] && [ "$(emu_qemu_count "$MACH")" = 0 ]; then mv -f "$BAK" "$DISK"; echo "DISK_RESTORED"; fi
    echo "QEMU_PROCS=$(emu_qemu_count "$MACH")"
    return 0
}
