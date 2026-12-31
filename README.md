# xps9520-woofers-dkms

Makes the woofers of the **Dell XPS 15 9520** (Realtek ALC289, subsystem `1028:0b19`) play on
**Fedora**, from the kernel driver, with no background service.

The woofers sit behind two TI TAS2770 amplifiers that mainline Linux never switches on. This is a
DKMS package of [rg422's driver patch](https://github.com/rg422/xps9520-linux-woofers), which found
the amps and how to program them, with these additions:

- **Fedora kernels:** the right driver source is fetched and checked for each kernel update.
- **Sleep fix:** the periodic amp check stops, and the amps shut down, before suspend and power-off.
- **Full bass (1.1):** the woofers play from DAC 0x03. DAC 0x02, which Linux uses for all speakers on
  this laptop, has a fixed filter that takes 14 dB off at 150 Hz and 24 dB off at 100 Hz.
- **Woofer protection:** the amps' own 100 Hz high-pass filter is on, and their peak limiter is set to
  4 V instead of Windows' 7.5 V. Both only affect the woofers.

> **Status:** 1.1 plays both woofers after boot on Fedora 44, kernel 7.3.10, with about 9 dB more signal
> at 150 Hz than 1.0, measured at the amps. The woofers also came back after
> one sleep, checked by ear. Headphones, hibernation and kernel updates are **not yet tested on 1.1**. It
> also builds on 7.3.6 and 7.3.8. This writes amplifier registers found by reverse engineering: use it at your
> own risk.

## Install

```sh
sudo dnf install dkms kernel-devel-$(uname -r)
sudo ./install.sh
```

**Load one of the 1.1 presets below before playing anything on 1.1.** rg422's preset and the
Fuller one boost bass to make up for the filter that 1.1 avoids, so they are far too strong for it.

Reboot, then run `./status.sh`. It should say `driver loaded: patched`.

Remove it with `sudo ./uninstall.sh` and a reboot. Do this before removing the `dkms` package, because
DKMS keeps Fedora's original driver in its own folder and puts it back on uninstall.

Secure Boot: the installer stops if it is on, until you enroll the DKMS signing key.

## How it stays safe across kernel updates

The driver shares private data structures with Fedora's other sound modules, so building it from the
wrong source could corrupt memory. For each kernel, `dkms/prepare-source.sh`:

1. downloads that version's driver source from the kernel.org stable tree (GitHub mirror first)
2. builds it **unpatched** and compares the machine code with Fedora's own module
3. applies the patch only if they are identical

If any step fails, including when there is no network, nothing is installed for that kernel and
Fedora's driver is used: the tweeters play and the woofers don't. Retry with `sudo dkms autoinstall`.
The build log is `/var/lib/dkms/xps9520-woofers/1.1/build/make.log`.

rg422's `xps-woofers` service can stay installed as a fallback. It exits by itself when this driver is
loaded, and drives the woofers when it isn't (without the high-pass filter).

## Speaker protection

Windows runs TI's speaker protection algorithm; Linux does not. What limits the woofers here is
the amps' 100 Hz high-pass and 4 V peak limiter, plus the bass compressor in the EasyEffects preset.
None of them replaces the real thing, so avoid sustained loud bass.

## EasyEffects presets

Both are based on rg422's preset.

| Preset | For driver | Compared with rg422's |
|---|---|---|
| [`XPS 15 Woofers 1.1`](easyeffects/) | 1.1 | no bass boost, +2.5 dB at 12 kHz |
| [`XPS 15 Woofers 1.1 Bass`](easyeffects/) | 1.1 | as 1.1, +4 dB at 145 Hz, later bass compression |
| [`XPS 15 Woofers 1.1 Bass Plus`](easyeffects/) | 1.1 | as 1.1 Bass, +3 dB at 145 Hz, 3 dB lower overall |
| [`XPS 15 Woofers Fuller`](easyeffects/) | 1.0 only | +4 dB at 145 Hz, +2.5 dB at 12 kHz, later bass compression |

```sh
cp easyeffects/*.json ~/.local/share/easyeffects/output/
easyeffects -l "XPS 15 Woofers 1.1 Bass Plus"
```

To load a preset by itself, EasyEffects 8.2 needs an autoload entry for the output route `Speakers`.

## Speaker tuning without EasyEffects (experimental)

`pipewire/` holds the `1.1 Bass Plus` tuning as a PipeWire filter, using the same LSP plugins and settings.
Fed the same music, its output differs from EasyEffects' by about 78 dB less than the music itself.
On the speakers, a phone recording of sweeps through both matched within 0.4 dB from 250 Hz to 16 kHz
(below that was too noisy), and the tuning came back after one sleep (2026-12-27). Switching off for
headphones is **only tested in simulation**.

```bash
sudo dnf install pipewire-module-filter-chain-lv2
./pipewire/install.sh
```

The installer turns `easyeffects.service` off, and puts it back if the tuning doesn't connect.
`./pipewire/uninstall.sh` undoes it. The tuning applies only to the built-in speakers and turns itself off
for headphones. Other EasyEffects features, such as microphone noise reduction, stop too. Don't run
EasyEffects' speaker preset at the same time, or the tuning is applied twice.

## Microphone noise removal

The built-in mics pick up the fans, mainly as a constant tone at four times the fan speed (293 Hz at
4,400 rpm). `mic/` removes it with RNNoise, inside PipeWire. Apps get the cleaned-up mic automatically.

```bash
./mic/install.sh
```

It needs `rnnoise` and `gcc`, and no root. `./mic/uninstall.sh` undoes it. With only the fans running, an app
hears about -65 dB instead of -34 dB. In a test with recorded and synthetic speech mixed into the fan noise,
the speech level changed by at most 1.5 dB. It adds roughly 30 ms of delay, combines both mics into one channel, and
also applies to a headset mic. Real speech sounds clear by ear (2026-12-30). **Not yet tested**: sleep, headset mics. If an `rnnoise` update
stops it from starting, run the installer again.

## Test checklist

- [x] woofers play after boot (1.0 and 1.1 on 7.3.10, 2026-12-27)
- [x] sleep, wake, resume a song: woofers come back, no driver errors (1.1 on 7.3.10, 2026-12-27, by ear)
- [ ] sleep while idle, wake, play
- [ ] sleep with audio still running, wake: woofers come back, no errors in `journalctl -k`
- [ ] hibernate and resume
- [ ] headphones in and out while playing, with full bass and working volume
- [ ] woofers play after a kernel update

## Checking the woofers

A 150 Hz tone is hard to hear at normal volume even when the woofers work, so measure instead. Both
scripts need rg422's tools in `/usr/local/lib/xps-woofers`, which the fallback service installs.

- `sudo tests/measure-woofers.py` plays 150 Hz left, right, then silence, and shows the voltage and
  current each amp sends to its woofer. At 44% volume on 1.0, a working side reads about -53 dB
  current and silence below -100 dB; 1.1 should read about 14 dB higher. Voltage is coarse at low levels.
- `sudo tests/probe-split.py` and `sudo tests/probe-response.py` compare the two DACs. They expect 1.0.
- `sudo tests/check-amps.sh` plays tones and reads the amps' power, fault and clock registers.

`./tests/sweep-mic.py ab` plays sweeps through EasyEffects, PipeWire and EasyEffects again for a phone to
record; `split` and `compare` analyse the recording. It needs the EasyEffects setup to be the active one.

## Development

`tests/build-all.sh` builds for every installed kernel in a temp folder and checks that a mismatched
driver is refused. It needs no root and installs nothing.

## Licence

GPL-2.0-or-later, like the kernel driver it patches. The driver code is by rg422; see the header of
[the patch](dkms/alc289-dell-tas2770.patch). rg422's project is MIT licensed apart
from its kernel code; that notice is kept in [LICENSE.rg422](LICENSE.rg422).
