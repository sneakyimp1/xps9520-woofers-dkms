#!/bin/bash
# Remove the patched driver and restore Fedora's: sudo ./uninstall.sh
set -euo pipefail
name=xps9520-woofers
[[ $EUID -eq 0 ]] || { echo "uninstall: run with sudo" >&2; exit 1; }
for v in $(dkms status -m $name 2> /dev/null | sed -nE "s#^$name/([^,:]+).*#\1#p" | sort -u); do
	dkms remove -m $name -v "$v" --all
done
rm -rf /usr/src/$name-[0-9]*
rm -f /etc/dkms/framework.conf.d/$name.conf
echo "Removed. Now using: $(modinfo -n snd_hda_codec_alc269)"
echo "Reboot to load Fedora's driver."
