# xps9520-woofers-dkms

Makes the woofers of the **Dell XPS 15 9520** (Realtek ALC289, subsystem `1028:0b19`) play on
**Fedora**, from the kernel driver, with no background service.

The woofers sit behind two TI TAS2770 amplifiers that mainline Linux never switches on. This is a
DKMS package of [rg422's driver patch](https://github.com/rg422/xps9520-linux-woofers), which found
the amps and how to program them, with these additions:

- **Fedora kernels:** the right driver source is fetched and checked for each kernel update.
- **Sleep fix:** the periodic amp check stops, and the amps shut down, before suspend and power-off.
- **Bass protection:** the amps' own 100 Hz high-pass filter is on. It only affects the woofers.

> **Status:** builds on Fedora 44 kernels 7.3.6, 7.3.8 and 7.3.10. **Not yet tested on hardware**,
> see the checklist below. It writes amplifier registers found by reverse engineering: use it at
> your own risk.

## Install

```sh
sudo dnf install dkms kernel-devel-$(uname -r)
sudo ./install.sh
```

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
The build log is `/var/lib/dkms/xps9520-woofers/1.0/build/make.log`.

rg422's `xps-woofers` service can stay installed as a fallback. It exits by itself when this driver is
loaded, and drives the woofers when it isn't (without the high-pass filter).

## Speaker protection

Windows runs TI's speaker protection algorithm; Linux does not. What limits the woofers here is the
100 Hz high-pass and the amps' peak limiter at about 7.5 V, as set by Dell's Windows driver. Neither replaces the
real thing, so avoid sustained loud bass. An equalizer such as rg422's EasyEffects preset is still
worth using for sound quality.

## Test checklist

- [ ] woofers play after boot
- [ ] sleep while idle, wake, play
- [ ] sleep while playing, wake: woofers come back, no errors in `journalctl -k`
- [ ] hibernate and resume
- [ ] headphones in and out while playing
- [ ] woofers play after a kernel update

## Development

`tests/build-all.sh` builds for every installed kernel in a temp folder and checks that a mismatched
driver is refused. It needs no root and installs nothing.

## Licence

GPL-2.0-or-later, like the kernel driver it patches. The driver code is by rg422; see the header of
[the patch](dkms/alc289-dell-tas2770.patch). rg422's project is MIT licensed apart
from its kernel code; that notice is kept in [LICENSE.rg422](LICENSE.rg422).
