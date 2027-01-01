#!/bin/bash
# Runs in the Debian trixie arm64 container: fetch pinned Mesa 26.3.2 + venus-protocol,
# apply guest/mesa/patches, build Venus-only Vulkan (virtio) and the zink GL stack, install
# into /work/out/mesa-debian/usr with --libdir=lib.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
. /src/guest/mesa/versions.env
MESA_COMMIT=${MESA_COMMIT:-959338a325b2ef29977b68cd67fd34df39a97093}
VENUS_PROTOCOL_COMMIT=${VENUS_PROTOCOL_COMMIT:-ca19b6358d7cc491bc3e4de76f04c6700876a8fa}

apt-get update -qq
# trixie-backports has wayland 1.26 (Mesa 26 needs the newer wayland-scanner/protocols).
printf 'deb http://deb.debian.org/debian trixie-backports main\n' > /etc/apt/sources.list.d/backports.list
apt-get update -qq
apt-get install -y --no-install-recommends \
    build-essential meson ninja-build pkg-config git ca-certificates patch \
    python3-mako python3-yaml python3-packaging python3-ply bison flex \
    libdrm-dev libexpat1-dev libzstd-dev zlib1g-dev libelf-dev libvulkan-dev libudev-dev \
    libx11-dev libxext-dev libxxf86vm-dev libxrandr-dev libxfixes-dev libxshmfence-dev libx11-xcb-dev \
    libglvnd-dev libxcb1-dev libxcb-dri3-dev libxcb-xfixes0-dev libxcb-randr0-dev libxcb-render0-dev libxcb-shape0-dev libxcb-present-dev libxcb-sync-dev libxcb-glx0-dev libxcb-shm0-dev \
    libwayland-dev wayland-protocols libwayland-egl-backend-dev
apt-get install -y -t trixie-backports --no-install-recommends libwayland-dev libwayland-bin wayland-protocols || true

# --- pinned sources
cd /
rm -rf /mesa /src-mesa
git init -q /src-mesa
git -C /src-mesa remote add origin "$MESA_URL"
n=0
until git -C /src-mesa fetch -q --depth 1 origin "$MESA_COMMIT"; do
    n=$((n + 1)); [ "$n" -ge 5 ] && { echo "mesa fetch failed" >&2; exit 1; }; sleep 5
done
git -C /src-mesa checkout -q FETCH_HEAD
echo "mesa: $(git -C /src-mesa log -1 --format='%H %s')"

wrap=/src-mesa/subprojects/venus-protocol.wrap
vp_dir=/src-mesa/subprojects/$(sed -n 's/^directory *= *//p' "$wrap")
git init -q "$vp_dir"
git -C "$vp_dir" remote add origin "$VENUS_PROTOCOL_URL"
n=0
until git -C "$vp_dir" fetch -q --depth 1 origin "$VENUS_PROTOCOL_COMMIT"; do
    n=$((n + 1)); [ "$n" -ge 5 ] && { echo "venus-protocol fetch failed" >&2; exit 1; }; sleep 5
done
git -C "$vp_dir" checkout -q FETCH_HEAD
# Generate the renderer headers from the pinned 1.1.3 generator plus DGC (guest/mesa 0010).
protocol_diff=/src/host/virglrenderer/patches/venus-protocol-dgc.diff
if patch -d "$vp_dir" -p1 --dry-run -f --fuzz=0 < "$protocol_diff" >/dev/null; then
    patch -d "$vp_dir" -p1 -f --fuzz=0 --no-backup-if-mismatch < "$protocol_diff"
else
    patch -d "$vp_dir" -p1 --dry-run -R -f --fuzz=0 < "$protocol_diff"
fi

# Preload the wayland-protocols wrap into packagecache if its version is missing.
wpwrap=/src-mesa/subprojects/wayland-protocols.wrap
wpurl=$(sed -n 's/^source_url *= *//p' "$wpwrap")
wpname=$(sed -n 's/^source_filename *= *//p' "$wpwrap")
wphash=$(sed -n 's/^source_hash *= *//p' "$wpwrap")
mkdir -p /src-mesa/subprojects/packagecache
if [ -n "$wpurl" ] && [ ! -f "/src-mesa/subprojects/packagecache/$wpname" ]; then
    curl -fsSL -o "/src-mesa/subprojects/packagecache/$wpname" "$wpurl" || rm -f "/src-mesa/subprojects/packagecache/$wpname"
    [ -f "/src-mesa/subprojects/packagecache/$wpname" ] && echo "$wphash  /src-mesa/subprojects/packagecache/$wpname" | sha256sum -c - || true
fi

# --- patched source copy
cp -a /src-mesa /mesa
for p in /src/guest/mesa/patches/*.patch; do
    echo "applying $(basename "$p")"
    patch -d /mesa -p1 --forward --no-backup-if-mismatch < "$p"
done

MESA_OPTS=(
    --prefix=/usr --buildtype=release -Db_ndebug=true --force-fallback-for=venus-protocol
    -Dvulkan-drivers=virtio -Dgallium-drivers= -Dplatforms=x11,wayland -Dllvm=disabled
    -Dvideo-codecs= -Dopengl=false -Dglx=disabled -Degl=disabled -Dgbm=disabled
    -Dgles1=disabled -Dgles2=disabled -Dvulkan-layers= -Dtools= -Dbuild-tests=false
    -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled -Dxlib-lease=disabled
    -Dspirv-tools=disabled -Dzstd=enabled -Dzlib=enabled -Dexpat=enabled
    -Ddisplay-info=disabled -Dshader-cache=enabled
)
GL_OPTS=(
    --prefix=/usr --buildtype=release -Db_ndebug=true
    -Dgallium-drivers=zink -Dvulkan-drivers= -Dplatforms=x11,wayland
    -Dopengl=true -Dglx=dri -Degl=enabled -Dgbm=enabled -Dglvnd=enabled
    -Dgles1=disabled -Dgles2=enabled -Dllvm=disabled -Dvideo-codecs= -Dtools=
    -Dbuild-tests=false -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled
    -Dspirv-tools=disabled -Dzstd=enabled -Dzlib=enabled -Dexpat=enabled -Dshader-cache=enabled
)

rm -rf /build-venus /dest-venus /build-gl /dest-gl
echo "=== meson setup venus"
meson setup /build-venus /mesa "${MESA_OPTS[@]}" --libdir=lib
echo "=== ninja venus"
ninja -C /build-venus
DESTDIR=/dest-venus meson install -C /build-venus --strip --no-rebuild --tags runtime

echo "=== meson setup gl"
meson setup /build-gl /mesa "${GL_OPTS[@]}" --libdir=lib
echo "=== ninja gl"
ninja -C /build-gl
DESTDIR=/dest-gl meson install -C /build-gl --strip --no-rebuild

OUT=/work/out/mesa-debian
rm -rf "$OUT"
mkdir -p "$OUT/usr/lib/dri" "$OUT/usr/lib/gbm" "$OUT/usr/share/vulkan/icd.d" \
         "$OUT/usr/share/glvnd/egl_vendor.d" "$OUT/usr/share/drirc.d"
install -m 0755 /dest-venus/usr/lib/libvulkan_virtio.so "$OUT/usr/lib/"
install -m 0644 /dest-venus/usr/share/vulkan/icd.d/virtio_icd.aarch64.json "$OUT/usr/share/vulkan/icd.d/"
(cd /dest-gl/usr/lib && cp -a libgallium-*.so libGLX_mesa.so* libEGL_mesa.so* libgbm.so* "$OUT/usr/lib/")
cp -a /dest-gl/usr/lib/dri/*_dri.so "$OUT/usr/lib/dri/"
cp -a /dest-gl/usr/lib/gbm/dri_gbm.so "$OUT/usr/lib/gbm/"
install -m 0644 /dest-gl/usr/share/glvnd/egl_vendor.d/50_mesa.json "$OUT/usr/share/glvnd/egl_vendor.d/"
install -m 0644 /dest-gl/usr/share/drirc.d/00-mesa-defaults.conf /dest-gl/usr/share/drirc.d/00-zink-defaults.conf \
    "$OUT/usr/share/drirc.d/"

chmod -R u+rwX,go+rX "$OUT"
echo "=== mesa-debian tree"
find "$OUT/usr" -maxdepth 4 -type f | sort
echo "[mesa-debian] built $(du -sh "$OUT" | cut -f1)"
