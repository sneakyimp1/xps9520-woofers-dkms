#!/bin/bash
# Remove the patched driver and restore Fedora's: sudo ./uninstall.sh
set -euo pipefail
name=xps9520-woofers ver=1.0
[[ $EUID -eq 0 ]] || { echo "uninstall: run with sudo" >&2; exit 1; }
if [[ -n $(dkms status -m $name -v $ver 2> /dev/null) ]]; then
	dkms remove -m $name -v $ver --all
fi
rm -rf /usr/src/$name-$ver
rm -f /etc/dkms/framework.conf.d/$name.conf
echo "Removed. Now using: $(modinfo -n snd_hda_codec_alc269)"
echo "Reboot to load Fedora's driver."
