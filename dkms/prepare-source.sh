#!/bin/bash
# prepare-source.sh KERNELVER - DKMS PRE_BUILD step, run from the DKMS build directory.
#
# The patched module shares private structures with Fedora's other sound modules, so it must
# be built from exactly the source Fedora used. This script:
#   1. downloads the driver source for this kernel version from the stable tree
#   2. builds it unpatched and compares the machine code with Fedora's own module
#   3. applies the patch, only if they are identical
# Any failure stops the DKMS build, and Fedora's driver stays in use.
set -euo pipefail

kver=$1
here=$PWD
rel=tree/sound/hda/codecs/realtek
mod=snd-hda-codec-alc269
modroot=${MODULES_ROOT:-/lib/modules}
backup=${DKMS_BACKUP:-/var/lib/dkms/xps9520-woofers/original_module}

die() { echo "prepare-source: $*" >&2; exit 1; }

ver=${kver%%-*}
[[ $ver =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "unexpected kernel version $kver"
tag=v${ver%.0}

fetch() { # path-in-kernel-tree; fails if no mirror has it
	local out=tree/$1 url
	mkdir -p "$(dirname "$out")"
	for url in "https://raw.githubusercontent.com/gregkh/linux/$tag/$1" \
		   "https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/$1?h=$tag"; do
		if curl -fsSL --proto '=https' --retry 2 --connect-timeout 10 -m 40 "$url" -o "$out.part"; then
			mv "$out.part" "$out"
			return 0
		fi
	done
	rm -f "$out.part"
	return 1
}

# --- 1. alc269.c and every local header or helper it includes, recursively
rm -rf tree
start=sound/hda/codecs/realtek/alc269.c
queue=("$start")
declare -A seen=(["$start"]=1)
fetch "$start" || die "cannot download $start for $tag"
while ((${#queue[@]})); do
	f=${queue[0]}; queue=("${queue[@]:1}")
	while read -r inc; do
		found=
		for cand in "$(dirname "$f")/$inc" "sound/hda/common/$inc"; do
			cand=$(realpath -m --relative-to="$here" "$here/$cand")
			[[ $cand == sound/* ]] || continue
			if [[ ${seen[$cand]:-} ]]; then found=1; break; fi
			if fetch "$cand"; then
				seen[$cand]=1; queue+=("$cand"); found=1; break
			fi
		done
		[[ $found ]] || die "cannot find \"$inc\", included by $f"
	done < <(sed -nE 's/^[[:space:]]*#[[:space:]]*include[[:space:]]+"([^"]+)".*/\1/p' "tree/$f" | sort -u)
done
echo "downloaded ${#seen[@]} source files for $tag"
cp Kbuild "$rel/Kbuild"

# --- 2. does the unpatched source reproduce Fedora's module?
stock=
for d in "$modroot/$kver/kernel" "$backup/$kver"; do
	[[ -d $d ]] || continue
	stock=$(find "$d" -name "$mod.ko*" ! -name '*.origin' -print -quit)
	[[ $stock ]] && break
done
[[ $stock ]] || die "Fedora's $mod for $kver not found"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
case $stock in
	*.xz) xz -dc "$stock" ;;
	*.zst) zstd -dcq "$stock" ;;
	*.gz) gzip -dc "$stock" ;;
	*) cat "$stock" ;;
esac > "$work/fedora.ko"

make -C "$modroot/$kver/build" M="$here/$rel" modules > "$work/make.log" 2>&1 ||
	{ tail -20 "$work/make.log" >&2; die "the unpatched driver does not build"; }
for sec in .text .data; do
	objcopy -O binary -j $sec "$work/fedora.ko" "$work/a"
	objcopy -O binary -j $sec "$here/$rel/$mod.ko" "$work/b"
	[[ -s $work/a ]] || die "no $sec section in $stock"
	cmp -s "$work/a" "$work/b" ||
		die "$sec differs from Fedora's module: different source or compiler, not patching"
done
echo "unpatched build matches Fedora's module"
make -C "$modroot/$kver/build" M="$here/$rel" clean > /dev/null

# --- 3. patch
patch -d tree -p1 --fuzz=0 --no-backup-if-mismatch < alc289-dell-tas2770.patch ||
	die "the patch does not apply to $tag"
grep -q 'SND_PCI_QUIRK(0x1028, 0x0b19, .*ALC289_FIXUP_DELL_TAS2770)' "$rel/alc269.c" ||
	die "the XPS 15 9520 entry was not patched"
echo "patched $tag"
