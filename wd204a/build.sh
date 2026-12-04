#!/bin/bash
# Fenvi WD204A firmware: build the tree once, then make two images with its
# ImageBuilder, the minimal base plus
#   openvpn   OpenVPN (wpad-basic)
#   easymesh  the prplMesh agent (full wpad)
# Images end up in bin/wd204a/ with sizes.txt. Extra arguments go to the
# tree's make, e.g. wd204a/build.sh -j2 V=s
set -euo pipefail

cd "$(dirname "$0")/.."
here=wd204a
out="$PWD/bin/wd204a"
ib="$PWD/build_dir/wd204a-imagebuilder"
variants="openvpn easymesh"

cp "$here/config.seed" .config
make defconfig
make -j"$(nproc)" "$@"

archive=$(ls bin/targets/ramips/mt76x8/openwrt-imagebuilder-*.tar.zst)
rm -rf "$ib" "$out"
mkdir -p "$ib" "$out"
tar --zstd -xf "$archive" -C "$ib" --strip-components=1

# -h: without it grep puts the file name in front of every package
list() { grep -hv '^\s*$' "$@" | tr '\n' ' '; }

# A failed image does not stop the other one: both end up in sizes.txt.
for variant in $variants; do
	make -C "$ib" image PROFILE=fenvi_wd204a \
		EXTRA_IMAGE_NAME="$variant" BIN_DIR="$out" \
		PACKAGES="$(list "$here/packages.common" "$here/packages.$variant")" \
		2>&1 | tee "$ib/$variant.log" || true
done

# The ImageBuilder leaves out an image larger than the firmware partition
# with only a warning: report it, and any other failure, and fail.
limit=$(sed -n 's/^  IMAGE_SIZE := \([0-9]*\)k$/\1/p' \
	<(sed -n '/^define Device\/fenvi_wd204a$/,/^endef$/p' target/linux/ramips/image/mt76x8.mk))
status=0
{
	echo "| Image | Size | Free of ${limit}k |"
	echo "|---|---:|---:|"
	for variant in $variants; do
		img=$(ls "$out"/*-"$variant"-*-squashfs-sysupgrade.bin 2>/dev/null || true)
		if [ -n "$img" ]; then
			size=$(( $(stat -c%s "$img") / 1024 ))
			echo "| $variant | ${size}k | $(( limit - size ))k |"
		else
			why=$(grep -ho 'too big.*' "$ib/$variant.log" | head -1 || true)
			[ -n "$why" ] || why="failed, see the log above"
			echo "| $variant | $why | - |"
			status=1
		fi
	done
} > "$out/sizes.txt"
cat "$out/sizes.txt"
exit $status
