# ddc-volume

Make a monitor's **built-in speaker volume** the system volume on Linux, the way
[BetterDisplay](https://github.com/waydabber/BetterDisplay) does on macOS.

The normal volume control for your HDMI/DisplayPort output (tray slider, volume
keys, on-screen display, per-app controls) drives the monitor's own speaker volume
over DDC/CI. Audio leaves the PC at full level and the monitor does the attenuation,
so you get the full dynamic range of the monitor's amp instead of a digitally
turned-down signal into a fixed-volume speaker.

It works with any desktop (KDE Plasma, GNOME, …), because it sits in the audio
stack (PipeWire/WirePlumber), not the desktop environment.

## How it works

PipeWire keeps two volumes per output node:

| Property         | Meaning                                                  |
|------------------|----------------------------------------------------------|
| `channelVolumes` | The volume users see and change (tray, keys, OSD, apps)  |
| `softVolumes`    | The attenuation PipeWire actually applies to the audio   |

For outputs with a hardware mixer, PipeWire splits these (hardware volume + leftover
software volume). HDMI has no mixer, so normally both are equal. ddc-volume treats
the monitor's DDC/CI speaker volume (VCP `0x62`) as the "hardware" volume:

1. **WirePlumber hook** (`wireplumber/scripts/ddc-volume/keep-soft-volume.lua`):
   whenever the output's `Props` change, it resets `softVolumes` to `1.0`. It runs
   inside WirePlumber's event loop, so the audio is never attenuated.
2. **Daemon** (`bin/ddc-volume daemon`, run by `ddc-volume.service`): watches the
   output's visible volume and writes it to the monitor over DDC/CI. DDC is slow
   (~0.3 s per write, ~0.5 s per read), so writes happen in a background writer that
   coalesces bursts: dragging the slider or holding a key sends only the latest
   value. It never reads from the monitor during normal operation.

Mute is left to PipeWire's software mute, which is instant. WirePlumber remembers
the output volume across reboots, and the daemon pushes it to the monitor at startup.

## Requirements

- PipeWire with `pipewire-pulse` (`pactl`) and **WirePlumber 0.5+** (Lua hooks API)
- [`ddcutil`](https://www.ddcutil.com/) 2.x, with your user able to access
  `/dev/i2c-*` (the `i2c-dev` module loaded and permissions set, which most distro
  packages handle). Check with `ddcutil detect`.
- A monitor with speakers that supports DDC/CI volume. Check with:
  ```sh
  ddcutil getvcp 62      # should print "Audio speaker volume ... Volume level: N"
  ```
- systemd user session

Tested on Kubuntu 26.04 (Plasma 6.6, PipeWire 1.6, WirePlumber 0.5.13, ddcutil 2.2.5)
with an LG UltraGear over DisplayPort on an NVIDIA GA102.

## Install

```sh
./install.sh
ddc-volume status
```

`install.sh` symlinks the script, the WirePlumber hook and its config into place (so
this repo stays the source of truth), copies the systemd unit, enables `ddc-volume.service`
(waiting until it has set the monitor volume) and then restarts WirePlumber.
`uninstall.sh` restores any files `install.sh` backed up as `*.bak`.

> **Before installing**, set your output's volume to roughly where you want the
> monitor. On startup the daemon writes the current output volume to the monitor,
> and since PipeWire stops attenuating, a low system volume combined with a high
> monitor volume would otherwise get loud.

Then select the monitor's HDMI/DP output as your sound device as usual.

## Configuration

Two values identify your hardware.

**Which PipeWire output to control.** Find yours with `pactl list sinks short`; the
GPU's HDMI/DP audio looks like `alsa_output.pci-0000_01_00.1.hdmi-stereo`. Use the
`pci-…` prefix so it keeps working if you switch audio profiles. Set it in both:

- `wireplumber/scripts/ddc-volume/keep-soft-volume.lua`: `TARGET_GLOB`
- `~/.config/ddc-volume.conf`: `SINK_PREFIX` (default `alsa_output.pci-0000_01_00.1.`)

**Which monitor.** By default, the first display `ddcutil detect` finds. For more
than one monitor, set the I2C bus explicitly.

`~/.config/ddc-volume.conf` (optional, sourced as shell):

```sh
DDC_BUS=13                                   # from `ddcutil detect`
SINK_PREFIX="alsa_output.pci-0000_01_00.1."
DDC_SLEEP_MULTIPLIER=0.5                     # raise to 1.0 if writes fail
```

Restart after changes: `systemctl --user restart ddc-volume` (and
`systemctl --user restart wireplumber` if you edited the Lua hook).

## Usage

```sh
ddc-volume status   # output volume vs. monitor volume, service state
ddc-volume sync     # used the monitor's own buttons? adopt its volume as the output volume
journalctl --user -u ddc-volume -f
```

## Uninstall

```sh
./uninstall.sh
```

Afterwards, set the monitor's speaker volume to 100 (with its buttons or
`ddcutil setvcp 62 100`) and use the system volume as before.

## Troubleshooting

- **Volume keys stop working or the OSD shows odd values after restarting PipeWire**
  (KDE Plasma): the volume-key service can lose track of the audio server. Run
  `systemctl --user restart plasma-kded6`. Restarting only WirePlumber (as
  `install.sh` does) doesn't trigger this.
- **Slider moves but loudness doesn't change**: the daemon isn't running or DDC
  writes fail. Check `ddc-volume status` and `journalctl --user -u ddc-volume`.
- **Volume changes are attenuated like normal**: the hook isn't loaded. Check
  `journalctl --user -u wireplumber` for Lua errors and that `TARGET_GLOB` matches
  your output's `node.name`. Inspect with `pw-dump` (look at `softVolumes`).

## Limitations

- Changes made with the monitor's own buttons aren't detected; run `ddc-volume sync`.
- Another computer sharing the monitor (e.g. a Mac on another input) can change its
  volume; the next volume change on Linux overrides it.
- For a fraction of a millisecond after each volume change, PipeWire applies the new
  software volume before the hook resets it. I haven't heard it.
- The volume is restored at login/daemon start, not when the monitor wakes or
  switches back from another input.
- Mapping is linear: the output's percentage (as `pactl` and Plasma show it) maps
  directly onto the monitor's 0–max range.

## Layout

```
bin/ddc-volume                                    daemon + sync/status CLI
wireplumber/scripts/ddc-volume/keep-soft-volume.lua  WirePlumber hook
wireplumber/wireplumber.conf.d/60-ddc-volume.conf    loads the hook
systemd/ddc-volume.service                        systemd user unit
install.sh / uninstall.sh
LICENSE                                           MIT
```

## License

MIT, see [LICENSE](LICENSE).
