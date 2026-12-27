#!/bin/bash
# Install the patched driver through DKMS for the running kernel: sudo ./install.sh
set -euo pipefail
cd "$(dirname "$0")"
name=xps9520-woofers kver=$(uname -r)
ver=$(sed -nE 's/^PACKAGE_VERSION="(.*)"/\1/p' dkms/dkms.conf)
src=/usr/src/$name-$ver

die() { echo "install: $*" >&2; exit 1; }
[[ $EUID -eq 0 ]] || die "run with sudo"
grep -qs 'Subsystem Id: 0x10280b19' /proc/asound/card*/codec#0 ||
	die "this is not a Dell XPS 15 9520 (codec subsystem 1028:0b19)"
command -v dkms > /dev/null || die "dkms is missing: sudo dnf install dkms"
[[ -e /lib/modules/$kver/build/Makefile ]] || die "headers are missing: sudo dnf install kernel-devel-$kver"
if [[ $(mokutil --sb-state 2> /dev/null) == *'SecureBoot enabled'* ]]; then
	die "Secure Boot is on: enroll the DKMS key first (sudo mokutil --import /var/lib/dkms/mok.pub), or the module will not load"
fi

# replace any version already installed
for v in $(dkms status -m $name 2> /dev/null | sed -nE "s#^$name/([^,:]+).*#\1#p" | sort -u); do
	dkms remove -m $name -v "$v" --all
done
rm -rf /usr/src/$name-[0-9]*
install -d "$src"
install -m 644 dkms/dkms.conf dkms/Kbuild dkms/alc289-dell-tas2770.patch "$src/"
install -m 755 dkms/prepare-source.sh "$src/"

# Fedora's DKMS rebuilds the boot image of every kernel after each build. This driver loads
# after boot, so that is only needed if it is in the image. The setting covers all of DKMS,
# so leave it alone when other DKMS modules are installed.
conf=/etc/dkms/framework.conf.d/$name.conf
rm -f "$conf"
if [[ -z $(dkms status 2> /dev/null) ]] && list=$(lsinitrd -k "$kver" 2> /dev/null) &&
	[[ $list != *snd-hda-codec-alc269* ]]; then
	install -d "${conf%/*}"
	printf '# %s: the sound driver is not in the boot image, no need to rebuild it\npost_transaction=""\n' "$name" > "$conf"
fi

dkms add -m $name -v $ver
dkms install -m $name -v $ver -k "$kver"
echo
echo "Installed $ver for $kver. Reboot to load it, then run ./status.sh"
