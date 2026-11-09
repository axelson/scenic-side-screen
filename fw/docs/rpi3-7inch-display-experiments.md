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
- `config/config.txt` is back to the experiment 1 config (legacy overlays,
  which the Scenic `bcm` backend needs). The device itself is still running
  the experiment 3 firmware.
