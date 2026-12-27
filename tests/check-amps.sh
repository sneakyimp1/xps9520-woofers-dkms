#!/bin/bash
# Play three tones and read the woofer amps while they run: sudo tests/check-amps.sh
# Tone 3 sets the high-pass filter to the chip's default; the driver restores it at the next
# playback. Nothing else is written. Needs rg422's tools in /usr/local/lib/xps-woofers.
tool=/usr/local/lib/xps-woofers/tas2770.py
[[ $EUID -eq 0 && ${SUDO_USER:-} ]] || { echo "run with sudo from your own account" >&2; exit 1; }
[[ -f $tool ]] || { echo "$tool is missing" >&2; exit 1; }
dbg=/proc/dynamic_debug/control
trap 'echo "module snd_hda_codec_alc269 -p" > $dbg' EXIT
echo "module snd_hda_codec_alc269 +p" > $dbg
start=$(date '+%F %T')
tone() { runuser -u "$SUDO_USER" -- env XDG_RUNTIME_DIR=/run/user/"$SUDO_UID" \
	timeout 10 speaker-test -c2 -t sine -f "$1" -l 1 > /dev/null 2>&1; }

sleep 6 # let the sound card go idle, so the driver starts the amps afresh
echo "Tone 1: 440 Hz (tweeters and woofers)"; tone 440
sleep 1
echo "Tone 2: 150 Hz (woofers only)"; tone 150 & player=$!
sleep 2
echo "pcm: $(head -1 /proc/asound/card0/pcm0p/sub0/status)"
for amp in 0x41 0x42; do
	python3 -I "$tool" read $amp 0x02 0x03 0x04 0x05 0x0a 0x0c 0x15 0x18 0x19 0x22 0x23 0x24 0x25 0x27 0x77 0x7d
done
wait $player
sleep 1
echo "Tone 3: 150 Hz again, 100 Hz filter off"; tone 150 & player=$!
sleep 1.5
for amp in 0x41 0x42; do
	python3 -I "$tool" write $amp 0x04 0x01
	python3 -I "$tool" read $amp 0x02 0x04 0x24
done
wait $player
echo "driver messages:"
journalctl -k --since "$start" --no-pager -o short | grep -i tas2770 || echo "  none"
