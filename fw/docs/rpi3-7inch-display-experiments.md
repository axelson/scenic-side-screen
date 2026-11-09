# RPi3 7" display on nerves_system_rpi3 1.31.4: experiment log

## Problem

After moving from `nerves_system_rpi3` 1.27.1 (OTP 26) to 1.31.4 (OTP 27), the
official 7" DSI touchscreen stays fully dark. There's no backlight and no touch
events, even though:

- Scenic renders correctly. `Fw.ScreenCapture` shows the Launcher home screen
  in the dispmanx output.
- The firmware detects the panel. `vcgencmd get_lcd_info` returns `800 480 24`,
  `display_power=1`, `ignore_lcd=0`, and `bcm2708_fb` registers an 800x480
  framebuffer.
- `/sys/class/backlight/rpi_backlight` reports `brightness=255`, `bl_power=0`.
  Toggling `bl_power` has no visible effect.
- `raspberrypi-ts` registers as `input5`, but 10 taps produce 0 events on
  `/dev/input/event5`.

This matches the regression reported in
[nerves_system_rpi3#336](https://github.com/nerves-project/nerves_system_rpi3/issues/336)
and the
[Elixir Forum thread](https://elixirforum.com/t/missing-console-on-raspi3-7-touchscreen/66393).
There, the setup worked on 1.27.1, broke on 1.28.x, and was never confirmed
fixed.

## Setup

`config/config.txt` and `config/cmdline.txt` were not used before: the
firmware shipped the system's stock files. `config/fwup.conf` is the stock
1.31.4 `fwup.conf` with those two `host-path`s pointed at `${NERVES_APP}/config/`.
It's enabled for `:rpi3` only in `config/config.exs`.

Differences between the stock 1.31.4 `config.txt` and ours:

- stock has `camera_auto_detect=1`; ours doesn't
- ours has `audio_pwm_mode=2`
- stock `cmdline.txt` adds `quiet`

Each experiment is built with `SCENIC_LOCAL_TARGET=bcm MIX_TARGET=rpi3 mix
firmware` and pushed with `ssh -s 192.168.1.6 fwup`. Results are judged by
looking at the panel, plus `bl_power` toggling and a touch-event count.

## Experiments

### 1. Project `config.txt` (no `camera_auto_detect`)

Same overlays as 1.27.1 (`rpi-ft5406`, `rpi-backlight`), `camera_auto_detect`
removed. Confirmed active on the device: `vcgencmd get_config
camera_auto_detect` returns `-1`, `audio_pwm_mode=514`, and there's no `quiet` in
`/proc/cmdline`.

**Result: no change.** The panel is fully off. The firmware still reports
`get_lcd_info` `800 480 24` and `display_power=1`, there's no `/dev/dri`, and
`/proc/fb` shows `0 BCM2708 FB`. All apps start. `camera_auto_detect` is not the
cause.

### 2. Add `dtoverlay=vc4-fkms-v3d` (firmware KMS)

Experiment 1's config plus `dtoverlay=vc4-fkms-v3d`, still keeping `rpi-ft5406`
and `rpi-backlight`. `config/fwup.conf` now also packages
`vc4-fkms-v3d.dtbo`; the stock file doesn't.

The vc4 driver loads in fkms mode (`bound 3f600000.firmwarekms`,
`[drm] Initialized vc4`, `fb0: vc4drmfb`). DRM exposes a `card0-DSI-1`
connector, so the firmware still sees the DSI panel. `vcgencmd dispmanx_list`
now shows only the console layer, and Scenic's `bcm` layer is gone.

**Result: no change.** The panel is still fully off.

### Kernel config check for full KMS

The 1.31.4 `vc4-kms-dsi-7inch.dtbo` declares these compatibles:
`toshiba,tc358762` (DSI bridge), `raspberrypi,7inch-dsi` + `simple-panel`,
`raspberrypi,7inch-touchscreen-panel-regulator` (ATtiny power/backlight) and
`edt,edt-ft5506` (touch).

In `nerves_system_rpi3`'s `linux-6.6.defconfig`:

- `CONFIG_REGULATOR_RASPBERRYPI_TOUCHSCREEN_ATTINY=m`, `CONFIG_TOUCHSCREEN_EDT_FT5X06=m`, `CONFIG_DRM_VC4=m`: present
- `CONFIG_DRM_PANEL_RASPBERRYPI_TOUCHSCREEN=m`: present, but the current overlay no longer uses it
- `CONFIG_DRM_TOSHIBA_TC358762`, `CONFIG_DRM_PANEL_SIMPLE`: **missing**

So full KMS can't produce an image without a custom system build. It can
still show whether the ATtiny regulator powers the panel and backlight.

### 3. Full KMS: `vc4-kms-v3d` + `vc4-kms-dsi-7inch`

`rpi-ft5406`, `rpi-backlight` and `vc4-fkms-v3d` removed; `dtoverlay=vc4-kms-v3d`
and `dtoverlay=vc4-kms-dsi-7inch` added.

The kernel now drives the display board's I2C itself:

- `rpi_panel_attiny_regulator` loads, and the backlight device becomes
  `/sys/class/backlight/10-0045` (`brightness=255`, `bl_power=0`)
- `edt_ft5x06 10-0038` probes and registers `generic ft5x06` as `input5`
- dmesg shows DT dependency-cycle notes for `dsi@7e700000`, `bridge@0` and
  `panel_disp@1`, but no DRM connector appears under `/sys/class/drm`. This is
  expected, since the TC358762 bridge and simple-panel drivers aren't built.

**Result: the panel stays fully off.** The backlight is dark, and a 20 s tap
test counted 0 touch events. The ATtiny only powers the panel and backlight when
the panel driver enables its regulator, and that driver is missing, so a dark
panel is expected here. Both the ATtiny and the touch controller answered on I2C
during probe, which suggests the display hardware itself is fine.

## Conclusions

- **Legacy firmware path (1.27.1-style overlays, with or without fkms):** the
  firmware detects the 800x480 LCD but never powers it on 1.31.4, the same
  regression as nerves_system_rpi3#336. No `config.txt` change fixed it.
- **Full KMS path:** needs a custom `nerves_system_rpi3` with
  `CONFIG_DRM_TOSHIBA_TC358762=m` and `CONFIG_DRM_PANEL_SIMPLE=m`. Scenic would
  also need its `drm` backend, which needs `libdrm`, `libgbm` and Mesa. The rpi3
  system ships the Broadcom userland EGL/GLES instead, so that's also a
  custom-system change.

### 4. Custom system + full KMS + Scenic `cairo-fb` (works)

- **System:** `~/dev/forks/nerves_system_rpi3`, branch `v1.31.4-7inch-kms`. It's
  v1.31.4 plus `CONFIG_DRM_PANEL_SIMPLE=m` and `CONFIG_DRM_TOSHIBA_TC358762=m`,
  built locally through the Nerves Docker runner (`nerves: [compile: true]`).
  - GitHub returned 504 for the toolchain release asset during the build. `gh
    release download` worked, and the tarball was seeded into
    `~/.nerves/dl/toolchain-external-custom/`.
  - The build writes to `~/.nerves/artifacts/nerves_system_rpi3-portable-1.31.4`,
    replacing the stock artifact of the same name.
- **`config.txt`:** `dtoverlay=vc4-kms-v3d` + `dtoverlay=vc4-kms-dsi-7inch`.
- **Scenic:** `scenic_driver_local` 0.12.0-rc.0 with
  `SCENIC_LOCAL_TARGET=cairo-fb`, which draws with Cairo straight to
  `/dev/fb0`. No Mesa is needed, and `rpi-userland` stays.

`tc358762` and `panel_simple` load, but **the TC358762 bridge driver doesn't
bind to `3f700000.dsi.0` at boot**. Its mipi-dsi device has no `modalias`, and
debugfs isn't available to see why. Without it, vc4 binds only the HVS and
never creates `card0`/`fb0`. Writing `3f700000.dsi.0` to
`/sys/bus/mipi-dsi/drivers/tc358762/bind` completes the DRM device at once:
`card0-DSI-1` and `fb0: vc4drmfb` appear, and the panel lights. `Fw.Display`
does this at boot, then waits for `/dev/fb0` before Scenic starts. `cairo-fb`
exits if `/dev/fb0` is missing when it starts.

`cmdline.txt` changes:

- `video=DSI-1:800x480-32@60`: vc4's fbdev defaults to 16 bpp (RGB565), and
  `cairo-fb` converts its ARGB32 surface down to that
- `vt.global_cursor_default=0` and no `console=tty1`: hides the fbcon cursor
  and keeps kernel messages off the panel

The backlight is `/sys/class/backlight/10-0045` (0–255) under KMS.

**Result: works after a cold boot.** The launcher shows, touch works, and
there's no console cursor.

### White boxes behind icons

Under `cairo-fb`, icons with transparent areas drew white boxes behind them.
`cairo_image_ops.c` in scenic_driver_local (v0.12.0-rc.0, and still on
upstream `main`) converts Scenic's straight-alpha RGBA to ARGB but never
premultiplies. `CAIRO_FORMAT_ARGB32` requires premultiplied alpha, so
transparent pixels stored as white get added at full strength.

The fix premultiplies in `convert_rgba_to_argb`. It lives in
`~/dev/forks/scenic_driver_local-worktrees/cairo-premultiply-alpha` (branch
`jason/cairo-premultiply-alpha`, from v0.12.0-rc.0), which fw uses as a path
dep. Confirmed fixed on the device. Upstream PR:
[ScenicFramework/scenic_driver_local#87](https://github.com/ScenicFramework/scenic_driver_local/pull/87).

Upstream draft PR for the kernel options:
[nerves-project/nerves_system_rpi3#426](https://github.com/nerves-project/nerves_system_rpi3/pull/426).
