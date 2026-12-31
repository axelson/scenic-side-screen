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
`/data` (see experiment 6).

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
- `/data` survived: the same filesystem UUID, now `mmcblk0p7` instead of
  `mmcblk0p3`, with its files intact.
- No kernel crashes or card errors on serial.

## Conclusion

The partition move and Nerves 2.x both work on this Pi 3B+. The failures came
from test firmware packaged with the wrong Erlang.

Not tested: the side-screen app on 2.x. That needs its dependencies to work on
OTP 29, plus the display options from
[nerves_system_rpi3#426](https://github.com/nerves-project/nerves_system_rpi3/pull/426).

## Restoring the side screen

### 6. Known-good app plus `/data` contents (2026-12-31)

In progress. Going back from the 2.x layout needs a card burn, which empties
`/data`. The app then needs:

- `/data/.target.secret.exs`, from `fw/.target.secret.exs`
- `/root/pianobar/` (the pianobar binary and its libraries)
- `/root/.config/pianobar/config` (the Pandora login)
