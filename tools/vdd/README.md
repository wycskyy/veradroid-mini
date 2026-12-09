# vdd — VeraDroid Mini Unified Host Daemon (Phase 1)

Opt-in (`VDD_RUST=0` default-off) static ARMv7 Rust daemon replacing hot-path shell subshells with zero-fork native syscalls:

- **cmd FIFO event loop** (`$X/ctl/vdd.cmd`): handles `panel` (0ms `vdminipanel`), `full` (direct `$X/epd.fifo`), `fl_up` / `fl_down` (direct `/sys/class/backlight/*/brightness`), `mode_fast` / `mode_clear`, `statusbar`, `nativepanel 0|1`, `quit_full`, and transparently forwards any other command to `$X/ctl/cmd`.
- **Direct `/proc` watchdog**: scans `/proc/<pid>/cmdline` in pure Rust to track `system_server` + `SINGLE_APP` and keep `SINGLE_APP` `/proc/<pid>/oom_score_adj` pinned to `-500` with 0 shell forks.

## Cross-compile (static ARMv7 Cortex-A9, `IDIV_COUNT=0`)

```sh
docker run --rm \
  -v "$PWD":/home/rust/src \
  -e RUSTFLAGS="-C target-cpu=cortex-a9 -C target-feature=-hwdiv,-hwdiv-arm" \
  messense/rust-musl-cross:armv7-musleabihf \
  cargo build --release --offline --target armv7-unknown-linux-musleabihf
```
