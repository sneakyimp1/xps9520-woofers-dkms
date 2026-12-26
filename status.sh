#!/bin/bash
# Show which driver runs the woofers. No root needed.
kver=$(uname -r)
file=$(modinfo -n snd_hda_codec_alc269 2> /dev/null)
echo "kernel:           $kver"
echo "driver on disk:   ${file:-not found}"
if grep -qs O /sys/module/snd_hda_codec_alc269/taint; then
	echo "driver loaded:    patched (this project)"
else
	echo "driver loaded:    Fedora's"
fi
echo "fallback service: $(systemctl is-active xps-woofers.service 2> /dev/null)"
command -v dkms > /dev/null && dkms status -m xps9520-woofers 2> /dev/null
journalctl -k -b --no-pager -o cat 2> /dev/null | grep -i tas2770 | tail -5
exit 0
