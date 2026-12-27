#!/bin/bash
# Remove the PipeWire speaker tuning, and turn EasyEffects back on if install.sh turned it off.
set -u
config=${XDG_CONFIG_HOME:-$HOME/.config}
data=${XDG_DATA_HOME:-$HOME/.local/share}
state=${XDG_STATE_HOME:-$HOME/.local/state}/xps15-speakers
[ "$(id -u)" != 0 ] || { echo "error: run this without sudo" >&2; exit 1; }

systemctl --user disable --now xps15-speakers.service
rm -f "$config/systemd/user/xps15-speakers.service" "$config/pipewire/xps15-speakers.conf"
systemctl --user daemon-reload
# The config goes before the script it requires.
rm -f "$config/wireplumber/wireplumber.conf.d/50-xps15-speakers.conf"
rm -f "$data/wireplumber/scripts/xps15-speakers.lua"
systemctl --user restart wireplumber.service
if [ -e "$state/easyeffects-was-on" ]; then
	systemctl --user enable --now easyeffects.service && rm "$state/easyeffects-was-on"
	echo "PipeWire speaker tuning removed, EasyEffects is back on."
else
	echo "PipeWire speaker tuning removed."
fi
