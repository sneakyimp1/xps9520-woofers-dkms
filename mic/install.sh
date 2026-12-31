#!/bin/bash
# Add noise removal to the built-in microphone, inside PipeWire.
# Run as your own user, not root. Undo with ./mic/uninstall.sh
set -u
here=$(dirname "$(readlink -f "$0")")
config=${XDG_CONFIG_HOME:-$HOME/.config}
lib=$HOME/.local/lib/xps15-mic
mic=alsa_input.pci-0000_00_1f.3.analog-stereo

die() { echo "error: $*" >&2; exit 1; }
[ "$(id -u)" != 0 ] || die "run this without sudo"
missing=
for p in rnnoise gcc; do
	rpm -q "$p" >/dev/null 2>&1 || missing="$missing $p"
done
[ -z "$missing" ] || die "install the missing packages first: sudo dnf install$missing"

mkdir -p "$lib" || die "could not make $lib"
# Built under another name and moved in whole, so a running filter never sees half a file.
gcc -O2 -Wall -shared -fPIC -fvisibility=hidden -o "$lib/new.so" \
	"$here/rnnoise-ladspa.c" -l:librnnoise.so.0 || die "could not build the RNNoise plugin"

if ! { mv -f "$lib/new.so" "$lib/rnnoise-ladspa.so" &&
	install -Dm644 "$here/xps15-mic.conf" "$config/pipewire/xps15-mic.conf" &&
	install -Dm644 "$here/xps15-mic.service" "$config/systemd/user/xps15-mic.service" &&
	systemctl --user daemon-reload &&
	systemctl --user enable xps15-mic.service &&
	systemctl --user restart xps15-mic.service; }; then
	echo "setup failed, going back" >&2
	"$here/uninstall.sh"
	exit 1
fi

# Open the mic the way an app does, throw the sound away, and see whether it goes through the filter.
sleep 2
timeout 15 pw-record -P '{ node.name = "xps15-mic-check" }' --target "$mic" - >/dev/null 2>&1 &
for _ in $(seq 12); do
	sleep 1
	links=$(pw-link -l 2>/dev/null)
	if grep -A3 '^xps15-mic-check:input' <<<"$links" | grep -q 'effect_output.xps15-mic:' &&
		grep -A3 '^effect_input.xps15-mic:input_FL' <<<"$links" | grep -q "$mic" &&
		systemctl --user is-active -q xps15-mic.service; then
		kill %1 2>/dev/null
		echo "Mic noise removal is on."
		exit 0
	fi
done
kill %1 2>/dev/null
echo "the filter didn't connect to the mic, going back. Log:" >&2
journalctl --user -u xps15-mic -n 15 --no-pager >&2
"$here/uninstall.sh"
exit 1
