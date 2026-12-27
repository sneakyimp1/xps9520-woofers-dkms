#!/bin/bash
# Replace the EasyEffects speaker preset with the same tuning inside PipeWire.
# Run as your own user, not root. Undo with ./pipewire/uninstall.sh
set -u
here=$(dirname "$(readlink -f "$0")")
config=${XDG_CONFIG_HOME:-$HOME/.config}
data=${XDG_DATA_HOME:-$HOME/.local/share}
state=${XDG_STATE_HOME:-$HOME/.local/state}/xps15-speakers
sink=alsa_output.pci-0000_00_1f.3.analog-stereo

die() { echo "error: $*" >&2; exit 1; }
[ "$(id -u)" != 0 ] || die "run this without sudo"

missing=
for p in pipewire-module-filter-chain-lv2 lsp-plugins-lv2; do
	rpm -q "$p" >/dev/null 2>&1 || missing="$missing $p"
done
[ -z "$missing" ] || die "install the missing packages first: sudo dnf install$missing"
awk '/^Node /{n=$2} n=="0x17" && /0x03\*/{ok=1} END{exit !ok}' /proc/asound/card*/codec#0 ||
	die "the woofers aren't on DAC 0x03: this tuning needs driver 1.1 (see ./status.sh)"

mkdir -p "$state"
if systemctl --user is-active -q easyeffects.service || systemctl --user is-enabled -q easyeffects.service 2>/dev/null; then
	touch "$state/easyeffects-was-on"
	systemctl --user disable --now easyeffects.service || die "could not stop EasyEffects"
elif pgrep -x easyeffects >/dev/null; then
	die "close EasyEffects first, or the tuning would be applied twice"
fi

# The rule's script goes in before the config that requires it: WirePlumber won't start without it.
if ! { install -Dm644 "$here/xps15-speakers.lua" "$data/wireplumber/scripts/xps15-speakers.lua" &&
	install -Dm644 "$here/50-xps15-speakers.conf" "$config/wireplumber/wireplumber.conf.d/50-xps15-speakers.conf" &&
	install -Dm644 "$here/xps15-speakers.conf" "$config/pipewire/xps15-speakers.conf" &&
	install -Dm644 "$here/xps15-speakers.service" "$config/systemd/user/xps15-speakers.service" &&
	systemctl --user daemon-reload &&
	systemctl --user restart wireplumber.service &&
	systemctl --user enable xps15-speakers.service &&
	systemctl --user restart xps15-speakers.service; }; then
	echo "setup failed, going back" >&2
	"$here/uninstall.sh"
	exit 1
fi

for _ in $(seq 15); do
	sleep 1
	if pw-link -l 2>/dev/null | grep -A1 '^effect_output.xps15-speakers:output_FL' | grep -q "$sink"; then
		sleep 2
		systemctl --user is-active -q xps15-speakers.service || break
		echo "Speaker tuning is on, inside PipeWire. EasyEffects is off."
		exit 0
	fi
done
echo "the tuning didn't connect to the speakers, going back. Log:" >&2
journalctl --user -u xps15-speakers -u wireplumber -n 15 --no-pager >&2
"$here/uninstall.sh"
exit 1
