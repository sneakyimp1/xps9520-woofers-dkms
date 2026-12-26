#!/bin/bash
# Build for every installed kernel that has headers, in a temp directory. No root, installs nothing.
# Also checks that a source which does not match Fedora's module is refused.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
rel=tree/sound/hda/codecs/realtek

build() {
	local kver=$1 dir=$tmp/$1
	cp -r "$repo/dkms" "$dir" && cd "$dir" || return 1
	./prepare-source.sh "$kver" &&
		make -C "/lib/modules/$kver/build" M="$dir/$rel" modules &&
		grep -qa dell-tas2770 "$rel/snd-hda-codec-alc269.ko"
}

pids=() kvers=()
for d in /lib/modules/*/build/Makefile; do
	kver=${d#/lib/modules/}; kver=${kver%%/*}
	build "$kver" > "$tmp/$kver.log" 2>&1 & pids+=($!); kvers+=("$kver")
done
fail=0
for i in "${!pids[@]}"; do
	if wait "${pids[i]}"; then echo "PASS build $(grep -c 'warning:' "$tmp/${kvers[i]}.log") warnings  ${kvers[i]}"
	else echo "FAIL build ${kvers[i]}"; tail -15 "$tmp/${kvers[i]}.log"; fail=1; fi
done

# negative test: compare this kernel's source with a module whose code was altered
kver=$(uname -r); fake=$tmp/fakeroot; mkdir -p "$fake/$kver/kernel"
ln -s "/lib/modules/$kver/build" "$fake/$kver/build"
real=$(find "/lib/modules/$kver" /var/lib/dkms/xps9520-woofers/original_module -path '*/build' -prune -o \
	-name 'snd-hda-codec-alc269.ko*' ! -path '*/extra/*' ! -name '*.origin' -print 2> /dev/null | head -1)
xz -dc "$real" > "$fake/$kver/kernel/snd-hda-codec-alc269.ko"
objcopy -O binary -j .text "$fake/$kver/kernel/snd-hda-codec-alc269.ko" "$tmp/text"
printf '\x90\x90\x90\x90' | dd of="$tmp/text" bs=1 seek=4096 conv=notrunc status=none
objcopy --update-section .text="$tmp/text" "$fake/$kver/kernel/snd-hda-codec-alc269.ko"
cp -r "$repo/dkms" "$tmp/neg"; cd "$tmp/neg" || exit 1
if MODULES_ROOT=$fake ./prepare-source.sh "$kver" > "$tmp/neg.log" 2>&1; then
	echo "FAIL mismatch was accepted"; fail=1
elif grep -q "differs from Fedora's module" "$tmp/neg.log" && ! grep -q TAS2770 "$rel/alc269.c"; then
	echo "PASS mismatch refused, source left unpatched"
else
	echo "FAIL refused for another reason"; tail -5 "$tmp/neg.log"; fail=1
fi
exit $fail
