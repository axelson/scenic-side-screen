# RPi3 update to nerves_system_rpi3 2.x: experiment log

## Problem

On 2026-11-09 the Pi dropped off the network after an over-the-network update
from `nerves_system_rpi3` 1.31.4 to a 2.x test firmware, and never came back.
The update also moves the card from the old partition layout to the 2.x layout
(automatic rollback), using the `upgrade.old-b` task in the system's
`fwup.conf`.

The question: is the fault in the partition move, in 2.x on this Pi, or in the
test firmware?

## Setup

- Raspberry Pi 3 Model B Plus Rev 1.3, wired Ethernet, 192.168.1.6.
- Experiments 2 to 5 use a 32 GB card that held an unused Raspberry Pi OS
  image. The card from experiment 1 is set aside, still holding that firmware.
- Network updates: `ssh -s 192.168.1.6 fwup < <file>.fw`.
- Card burns: `fwup -a -t complete -d /dev/rdiskN -i <file>.fw`.
- The known-good app firmware is the 2026-11-08 build on 1.31.4, UUID
  `3ebd55c8-672e-576d-0eb5-dbe3c41e9272` ("curve-pudding").

Serial console, added for experiments 4 and 5:

| USB cable wire | Pi header pin |
|---|---|
| black (GND) | 6 (GND) |
| yellow (RXD) | 8 (GPIO14, TXD) |
| orange (TXD) | 10 (GPIO15, RXD) |

The other three wires stay unconnected. On the Mac:
`screen /dev/cu.usbserial-ABSCDHAY 115200`. The IEx prompt appears there only
when erlinit has `ctty: "ttyAMA0"`; the app's `config/config.exs` sets it.

## Experiments

### 1. Hand-written test project on a custom 2.x build (2026-11-09)

A minimal display test project on `nerves_system_rpi3` `main` (Linux 6.18.50)
plus the two 7" display kernel options, sent over the network.

**Result: failed.** fwup printed `Success!`, then the Pi never rejoined the
network. The screen, LEDs and serial output were not checked.

### 2. Burn the known-good app (2026-12-31)

The 2026-11-08 app firmware, burned onto the 32 GB card.

**Result: works.** The Pi boots and joins the network. `:fw`, `piano_ui`,
`piano_ctl` and `piano_phx` don't start, which is expected with an empty
`/data`: it needs `/data/.target.secret.exs`, `/root/pianobar/` and
`/root/.config/pianobar/config`.

### 3. Hand-written bare project on official 2.2.1 (2026-12-31)

No app, no display setup, no custom kernel. Sent over the network on top of
experiment 2.

**Result: failed the same way.** fwup printed `Success!`, then no network.

- After the update: Ethernet LEDs off, the green LED blinking faintly about
  once a second.
- After a power cycle: Ethernet LED on and normal activity at first, then the
  same faint blink. Still no network.
- Serial console, connected later: erlinit runs and prints the hostname, then
  nothing. So Linux boots after the partition move.

**Cause:** the project's `releases` in `mix.exs` lacked
`include_erts: &Nerves.Release.erts/0`. The firmware therefore contained the
Mac's Erlang (`beam.smp` was `Mach-O 64-bit executable arm64`), which can't run
on the Pi. Experiment 1's project had the same omission, so it almost certainly
failed for the same reason; that build no longer exists to check.

To check a firmware before sending it:

```sh
file _build/rpi3_dev/rel/*/erts-*/bin/beam.smp   # must say ELF 32-bit ... ARM
```

### 4. Burn the known-good app again (2026-12-31)

Needed because experiment 3's firmware can't take network updates.

**Result: works,** with the full boot and an IEx prompt on the serial console.

### 5. Standard `mix nerves.new` project on official 2.2.5 (2026-12-31)

Generated with `mix nerves.new --target rpi3`. The only changes are
`ctty: "ttyAMA0"` and `quiet` removed from the kernel command line, so the boot
shows on serial. Linux 6.18.65, OTP 29. Sent over the network on top of
experiment 4.

**Result: works.** The Pi restarted by itself and answered SSH about 20 seconds
after the upload finished.

- Running from slot B on the new layout, and marked valid.
- `/data` survived with its files intact, now as `mmcblk0p7` instead of
  `mmcblk0p3`. (The filesystem UUID proves nothing: it is the same on every
  card.)
- No kernel crashes or card errors on serial.

### 6. The app on 1.31.4, in the 2.x layout (2026-12-31)

The goal was to get the side screen back without burning a card. The original
1.31.4 firmware can't be sent to a card that uses the 2.x layout: its update
tasks only accept a second partition starting at sector 77324 or 366368, and
here it starts at 63.

Instead of going back to the old layout, the app now uses the 2.x one while
staying on the 1.31.4 system (Linux 6.6.74, OTP 27):

- `config/fwup.conf` and `config/fwup_include/fwup-common.conf` come from
  `nerves_system_rpi3` 2.2.5, with a few file paths changed.
- `config/cmdline-a.txt` and `cmdline-b.txt` set the root partition for each
  slot (`mmcblk0p5` and `mmcblk0p6`).
- `rootfs_overlay_rpi3/` replaces the system's `ops.fw`, which marks firmware
  as good, with the 2.2.5 one.
- erlinit mounts `/root` from `mmcblk0p7`.
- `startup_guard_enabled: true` marks a new firmware as good once every
  application has started. `hang_on_exit` and `run_on_exit` are off on rpi3, so
  a crash reboots instead of waiting at a shell.

An update goes to the slot that isn't running and gets one trial boot
(`reboot: Restarting system with command '0 tryboot'` on serial). If it isn't
marked good, the next reboot goes back to the previous firmware.

`/data` was filled over SSH beforehand, while the test firmware was running: it
is shared by both slots.

**Result: boots over the network, no card burn.** All applications start and
the firmware marks itself good. The display didn't come up: see experiment 7.

### 7. Retry the display bridge (2026-12-31)

On experiment 6's boot, `Fw.Display` logged
`failed to bind tc358762: :eagain` and gave up, so `/dev/fb0` never appeared.
Writing to the driver's `bind` file again by hand worked. The panel's driver
isn't always ready at the first try, so this could have happened on the old
layout too.

`Fw.Display` now retries on `:eagain`, for up to 15 seconds.

**Result: works.** `/dev/fb0` came up by itself on the first boot and on two
restarts after it, with the Scenic driver, pianobar and `:fw` running each
time. The picture and touch both work.

### 8. Force a rollback (2026-12-31)

A new firmware was sent to slot A and restarted with `Nerves.Runtime.reboot()`
10 seconds into its trial boot, while its status was still `:unvalidated`.

**Result: works.** Serial shows the trial boot (`'0 tryboot'`, root on
`mmcblk0p5`), then a plain restart into the previous firmware (root on
`mmcblk0p6`). Sending the same firmware again and leaving it alone validated it.

### 9. Dry run for upgrading the original card (2026-12-31)

The original card still has the 1.27.1 system and the old layout. Its fwup is
1.10.1, and the current firmware needs 1.12 or later, so it takes two updates.
This was rehearsed on the 32 GB card, burned with a bare 1.27.1 project (OTP 26)
and loaded with the app's data plus a 50 MB test file:

1. Sending the current app directly is refused (`Unexpected error parsing
   meta.conf`), and the Pi keeps running.
2. `fw-2026-11-08-1.31.4-old-layout.fw` installs to slot B and brings fwup
   1.13.2.
3. The current app then runs `upgrade.old-a`, the first use of that path, and
   boots from `mmcblk0p5` marked valid.

**Result: works.** Checksums of all test files matched at each step. Only
SQLite's `-shm` and empty `-wal` files went away, as they do on a clean close.
The app was fully up about a minute after the second update was sent.

`sftp -r` skips symlinks and named pipes, so a backup of `/data` needs pianobar's
nine library links recorded separately.

### 10. Upgrade the original card (2026-12-31)

The same two updates on the original 16 GB card, after a verified backup of
`/data` to `~/.local/share/side-screen-backups/2026-12-31-original-card`. This
card was running from slot B, so the first update went to slot A and the second
used `upgrade.old-b`.

**Result: works.** The card runs from `mmcblk0p6` on the 2.x layout, marked
valid. By checksum, only files the system rewrites changed, and the Pomodoro
database kept all 7922 entries.

## Conclusion

- The partition move and Nerves 2.x both work on this Pi 3B+. The failures came
  from test firmware packaged with the wrong Erlang.
- The app runs on the 2.x layout, so its updates go over the network with
  rollback. Replacing a 2.2.5 firmware with a 1.31.4 one worked in this layout.

Not tested:

- A rollback after a crash, a hang or a power cut. Experiment 8 used a clean
  restart.
- The app on the 2.x system. That needs its dependencies to work on OTP 29, plus
  the display options from
  [nerves_system_rpi3#426](https://github.com/nerves-project/nerves_system_rpi3/pull/426).

The last firmware for the old layout (experiment 2) is kept at
`_build/known-good/fw-2026-11-08-1.31.4-old-layout.fw`, which is not in git.
