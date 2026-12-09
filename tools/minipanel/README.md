# vdminipanel

Pure-C / FBInk native status bar and quick control overlay panel for VeraDroid Mini (`MINI_NATIVE_PANEL=1`).
Zero JVM RAM, instant open, zero external font files required.

## Subcommands

### `vdminipanel statusbar`
Draws a crisp, ultra-thin (default 28px) top bar with current local time (`HH:MM`) and battery percentage (read directly from `/sys/class/power_supply/*/capacity`) using FBInk `WFM_DU` partial refresh.

```sh
vdminipanel statusbar [--height <20..48>] [--invert] [--no-refresh]
```

### `vdminipanel panel`
Renders a centered, high-contrast e-ink quick control panel via FBInk, waits for a single touch tap from evdev (with 15s idle auto-close, supporting MT Protocol B, MT Protocol A, and Single-Touch `ABS_X`/`ABS_Y`), restores the underlying framebuffer region, writes the selected command to the host command FIFO, and exits cleanly.

```sh
vdminipanel panel --touch <evdev> --cmd-fifo <fifo> [--timeout <sec>] [--no-restore]
```

| Button | FIFO Command |
|---|---|
| Frontlight - | `fl_down` |
| Frontlight + | `fl_up` |
| Full Refresh | `full` |
| Mode: Fast | `mode_fast` |
| Mode: Clear | `mode_clear` |
| Return Kindle | `exit` |
| Close / tap outside | *(none, closes cleanly)* |

## Cross-Compilation (build host `vdcross-legacy:gcc5-glibc219`)

```sh
docker run --rm \
  -v $WORK/vdminipanel:/work \
  -v $WORK/rel-2025-build/fbink-build:/fbink:ro \
  -w /work vdcross-legacy:gcc5-glibc219 \
  make FBINK_DIR=/fbink all check-idiv
```
