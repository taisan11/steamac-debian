#!/bin/sh
# Runs inside steamac-kernel-builder (native arm64). Invoked by build.sh.
# Mounts: /steamac = guest/kernel (ro), /cache = kernel tarball dir (ro),
#         /out = work/out (rw), /build = docker volume (case-sensitive work area).
set -eu
: "${KVER:?}" "${JOBS:?}"

src=/build/linux-$KVER
obj=/build/obj-$KVER
tarball=/cache/linux-$KVER.tar.xz
make_args="-C $src O=$obj ARCH=arm64 KBUILD_BUILD_USER=steamac KBUILD_BUILD_HOST=steamac"

# Source tree: (re)extract + patch whenever the tarball or a patch changes.
stamp=$(cat "$tarball" /steamac/patches/*.patch | sha256sum | cut -d' ' -f1)
if [ "$(cat "$src/.steamac-stamp" 2>/dev/null || true)" != "$stamp" ]; then
	echo ">> extracting $tarball"
	rm -rf "$src" "$obj"
	tar -C /build -xf "$tarball"
	for p in /steamac/patches/*.patch; do
		echo ">> applying $(basename "$p")"
		patch -d "$src" -p1 -F0 --no-backup-if-mismatch < "$p"
	done
	echo "$stamp" > "$src/.steamac-stamp"
fi
mkdir -p "$obj"

# Config: libkrunfw base + steamac-debian requirements/overrides (no Frame fragment).
echo ">> configuring"
cp /steamac/config/00-base-libkrunfw-aarch64.config "$obj/.config"
"$src/scripts/kconfig/merge_config.sh" -m -O "$obj" "$obj/.config" \
	/steamac/config/20-steamac.config \
	> "$obj/merge_config.log"
make $make_args olddefconfig > /dev/null
sh /steamac/check-config.sh "$obj/.config" /steamac/config/20-steamac.config > "$obj/check-config.log" || {
	cat "$obj/check-config.log"
	exit 1
}
tail -n1 "$obj/check-config.log"

echo ">> building Image with -j$JOBS"
make $make_args -j"$JOBS" Image
# temp + rename: a VM booting meanwhile reads either the old or the new Image, never half.
cp "$obj/arch/arm64/boot/Image" /out/Image.tmp
mv -f /out/Image.tmp /out/Image
cp "$obj/.config" /out/kernel.config
cp "$obj/check-config.log" /out/kernel-check-config.log
echo ">> $(cat "$obj/include/config/kernel.release")"
