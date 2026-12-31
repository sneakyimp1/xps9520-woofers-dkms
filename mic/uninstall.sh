#!/bin/bash
# Remove the microphone noise removal. Apps go back to the plain mic.
set -u
config=${XDG_CONFIG_HOME:-$HOME/.config}
[ "$(id -u)" != 0 ] || { echo "error: run this without sudo" >&2; exit 1; }

systemctl --user disable --now xps15-mic.service
rm -f "$config/systemd/user/xps15-mic.service" "$config/pipewire/xps15-mic.conf"
rm -f "$HOME/.local/lib/xps15-mic/rnnoise-ladspa.so" "$HOME/.local/lib/xps15-mic/new.so"
rmdir "$HOME/.local/lib/xps15-mic" 2>/dev/null
systemctl --user daemon-reload
echo "Mic noise removal removed."
