#!/bin/bash
# Runs inside the arm64 Debian (trixie-slim) builder container. Apple's `container` cannot
# mount/mknod, so debootstrap is not used: packages are installed into the container's own
# root filesystem (a minimal trixie), configured, then copied into a fresh ext4 image
# work/out/debian-rootfs.img (the VM's /dev/vda).
set -euo pipefail
REPO=/src
WORK=/work
. "$REPO/scripts/debian/config.env"
export DEBIAN_FRONTEND=noninteractive

# Never start services during package installation.
printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d
chmod 0755 /usr/sbin/policy-rc.d

# gamescope is packaged in trixie-backports contrib (the trixie release has no gamescope).
cat > /etc/apt/sources.list.d/steamac-backports.sources <<EOF
Types: deb
URIs: $DEBIAN_MIRROR
Suites: trixie-backports
Components: main contrib
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
apt-get update
# shellcheck disable=SC2086
apt-get install -y --no-install-recommends $DEBIAN_PACKAGES
apt-get install -y --no-install-recommends -t trixie-backports "gamescope=$GAMESCOPE_VERSION"
# gamescope launches its helpers (gamescopereaper, gamescopectl, ...) by name from PATH;
# the user manager's PATH has /usr/local/bin but not /usr/games.
for helper in /usr/games/gamescope*; do
    ln -sfn "$helper" "/usr/local/bin/${helper##*/}"
done
rm -f /usr/sbin/policy-rc.d

# The guest boots straight to Steam: drop package timers, maintenance scrubbers, the
# resolved stub resolver, the extra console getty and systemd-oomd (replaced by the layer's
# memory guard). Mask as well as remove the enable links so package upgrades cannot bring them back.
for unit in apt-daily.timer apt-daily-upgrade.timer apt-daily.service apt-daily-upgrade.service \
            dpkg-db-backup.timer dpkg-db-backup.service e2scrub_all.timer e2scrub_all.service \
            e2scrub_reap.service console-getty.service systemd-resolved.service \
            systemd-resolved-monitor.socket systemd-oomd.service systemd-oomd.socket \
            modprobe@.service systemd-modules-load.service \
            systemd-hostnamed.service systemd-hostnamed.socket systemd-sysext.socket \
            systemd-tmpfiles-clean.timer serial-getty@hvc0.service; do
    find /etc/systemd/system -type l -name "$unit" -delete 2>/dev/null || true
    ln -sf /dev/null "/etc/systemd/system/$unit"
done

# --- newer libwayland-client (1.26, trixie-backports build): the Venus Vulkan ICD needs
#     wl_fixes_interface, which trixie's 1.23 lacks.
curl -fsSL -o /tmp/wl.deb https://deb.debian.org/debian/pool/main/w/wayland/libwayland-client0_1.26.0-1~bpo13+1_arm64.deb
dpkg -i /tmp/wl.deb
rm -f /tmp/wl.deb

# --- identity and login (dev default password: steam)
echo steamac > /etc/hostname
cat > /etc/hosts <<'EOF'
127.0.0.1 localhost steamac
EOF
echo 'root:steam' | chpasswd
for g in video render input audio; do getent group "$g" >/dev/null || groupadd --system "$g"; done
useradd -m -s /bin/bash steam || true
usermod -aG video,render,input,audio steam
echo 'steam:steam' | chpasswd

# --- overlay (autologin, gamescope session, Steam bootstrap, networkd, mesa env)
cp -a "$REPO/guest/debian/overlay/." /
chmod 0755 /usr/local/bin/steamac-* /usr/local/bin/xdg-open /usr/lib/steamos/gamescope-* 2>/dev/null || true
chmod 0644 /etc/systemd/network/20-wired.network
chown -R 1000:1000 /home/steam
mkdir -p /usr/share/steamac/home-skel/steam
cp -a "$REPO/guest/debian/overlay/home/steam/." /usr/share/steamac/home-skel/steam/
chown -R 1000:1000 /usr/share/steamac/home-skel/steam
chmod 0755 /usr/local/bin/steamac-prepare-home
# Make sure the first-boot home formatter is enabled even if the overlay link is missing.
ln -sfn ../steamac-prepare-home.service /etc/systemd/system/local-fs.target.wants/steamac-prepare-home.service

# --- enable units
WANTS=/etc/systemd/system/multi-user.target.wants
mkdir -p "$WANTS" /etc/systemd/system/getty.target.wants \
         /etc/systemd/system/sockets.target.wants
ln -sf /usr/lib/systemd/system/ssh.service "$WANTS/ssh.service" 2>/dev/null || \
    ln -sf /lib/systemd/system/ssh.service "$WANTS/ssh.service"
# No serial login prompt: console=hvc0 stays for the launcher's boot log, but an extra
# getty session is not needed on the VM console (SSH is the opt-in debug login).
ln -sf /lib/systemd/system/systemd-networkd.service /etc/systemd/system/sockets.target.wants/systemd-networkd.socket 2>/dev/null || true
mkdir -p /etc/systemd/system/sysinit.target.wants
ln -sf /lib/systemd/system/systemd-networkd.service /etc/systemd/system/sysinit.target.wants/systemd-networkd.service
ln -sf /lib/systemd/system/systemd-networkd.socket /etc/systemd/system/sockets.target.wants/systemd-networkd.socket
ln -sf /lib/systemd/system/systemd-networkd.service "$WANTS/systemd-networkd.service"
mkdir -p /etc/systemd/system/sysinit.target.wants
ln -sf ../steamac-swap.service /etc/systemd/system/sysinit.target.wants/steamac-swap.service

# --- Venus Mesa (built from source by scripts/debian/build-mesa.sh when present; else the
#     upstream release layer's tree) + DXMT/Fossilize payloads (upstream layer).
SRC_LAYER=/work/out/upstream-layer
SRC_MESA=/work/out/mesa-debian/usr
MESA_SRC=$SRC_MESA
[ -d "$MESA_SRC/lib" ] || MESA_SRC="$SRC_LAYER/usr"
if [ -d "$MESA_SRC/lib" ]; then
    mkdir -p /usr/lib/dri /usr/lib/gbm /usr/share/vulkan/icd.d /usr/share/glvnd \
             /usr/share/guestos /usr/lib/steamac/x86_64
    cp -a "$MESA_SRC/lib/dri/." /usr/lib/dri/
    cp -a "$MESA_SRC/lib/gbm/." /usr/lib/gbm/
    cp -a "$MESA_SRC/lib/libgallium-"*.so /usr/lib/
    cp -a "$MESA_SRC/lib/libEGL_mesa.so"* "$MESA_SRC/lib/libGLX_mesa.so"* \
          "$MESA_SRC/lib/libgbm.so"* "$MESA_SRC/lib/libvulkan_virtio.so" /usr/lib/
    cp -a "$MESA_SRC/share/vulkan/icd.d/." /usr/share/vulkan/icd.d/
    cp -a "$MESA_SRC/share/glvnd/." /usr/share/glvnd/
    cp -a "$MESA_SRC/share/drirc.d" /usr/share/
    if [ -d "$SRC_LAYER/usr/share/guestos" ]; then
        cp -a "$SRC_LAYER/usr/share/guestos/." /usr/share/guestos/
    fi
    # Steam's FEX compatibility tool (Proton Experimental / EAC games) requires the x86-64
    # graphics provider; fail the image build instead of shipping a rootfs where FEX cannot run.
    [ -f /usr/share/guestos/fex-mesa/graphics_provider.json ] || {
        echo "missing FEX graphics provider: /usr/share/guestos/fex-mesa (fex-mesa artifact)" >&2
        exit 1
    }
    if [ -d "$SRC_LAYER/usr" ]; then
        cp -a "$SRC_LAYER/usr/lib/steamac/x86_64/fault-report.so" /usr/lib/steamac/x86_64/ 2>/dev/null || true
        cp -a "$SRC_LAYER/usr/lib/steamac/fossilize-replay" /usr/lib/steamac/ 2>/dev/null || true
    fi
    DXMT_SRC=/work/out/dxmt
    [ -d "$DXMT_SRC/x86_64-unix" ] || DXMT_SRC="$SRC_LAYER/usr/lib/steamac/dxmt"
    if [ -d "$DXMT_SRC" ]; then
        cp -a "$DXMT_SRC" /usr/lib/steamac/dxmt
        echo "[debian-rootfs] DXMT payload: $DXMT_SRC"
    else
        echo "[debian-rootfs] no DXMT payload in /work/out/dxmt or $SRC_LAYER" >&2
    fi
    chmod -R u+rwX,go+rX /usr/lib/dri /usr/lib/gbm /usr/share/vulkan /usr/share/glvnd /usr/share/drirc.d
    chmod a+r /usr/lib/lib*.so* 2>/dev/null || true
    echo "[debian-rootfs] Mesa source: $MESA_SRC; missing shared libraries:"
    for lib in /usr/lib/libvulkan_virtio.so /usr/lib/libgallium-*.so /usr/lib/libEGL_mesa.so.0.0.0 \
               /usr/lib/libGLX_mesa.so.0.0.0 /usr/lib/dri/zink_dri.so /usr/lib/libgbm.so.1.0.0; do
        [ -e "$lib" ] || continue
        ldd "$lib" 2>/dev/null | grep "not found" | sed "s|^|  $lib: |" || true
    done
else
    echo "[debian-rootfs] no Mesa tree ($SRC_MESA, $SRC_LAYER): building without Venus Mesa" >&2
fi

# --- guest layer (Phase 4): steamac helper scripts, progress agent, systemd units, udev rules
LAYER="$REPO/guest/layer/usr"
mkdir -p /usr/lib/steamac /usr/lib/udev/rules.d
for f in audio-layout compact-disk coredump-report doom-eternal eac-launch mac-clock-format reclaim-memory \
         steam_vdf.py steam-compat-default steam-dxmt-tool steam-fex-eac \
         steam-gfx-path steam-idle-screensaver steam-keyboard steam-profiles-wait steam-shader-defaults \
         steam-share-library steam-title-defaults; do
    install -m 0755 "$LAYER/lib/steamac/$f" /usr/lib/steamac/$f
done
cp -a "$LAYER/lib/steamac/fex-eac" /usr/lib/steamac/fex-eac
if [ -f /work/out/fex-eac/fex-eac-linux-arm64.tar.gz ]; then
    install -m 0644 /work/out/fex-eac/fex-eac-linux-arm64.tar.gz /usr/lib/steamac/fex-eac/prebuilt.tar.gz
    echo "[debian-rootfs] FEX-EAC prebuilt payload installed"
fi
install -m 0755 /work/cache/progress-agent/fx-progress-agent /usr/lib/steamac/fx-progress-agent
install -m 0644 "$LAYER/lib/udev/rules.d/70-fx-clipboard.rules" "$LAYER/lib/udev/rules.d/70-fx-progress.rules" /usr/lib/udev/rules.d/
for d in coredump.conf.d logind.conf.d sleep.conf.d system.conf.d user.conf.d; do
    [ -d "$LAYER/lib/systemd/$d" ] && cp -a "$LAYER/lib/systemd/$d" /usr/lib/systemd/
done
for d in systemd-coredump@.service.d systemd-suspend.service.d systemd-hybrid-sleep.service.d systemd-suspend-then-hibernate.service.d; do
    [ -d "$LAYER/lib/systemd/system/$d" ] && cp -a "$LAYER/lib/systemd/system/$d" /usr/lib/systemd/system/
done
mkdir -p /usr/lib/systemd/user
for d in app-steam-.scope.d wireplumber.service.d; do
    [ -d "$LAYER/lib/systemd/user/$d" ] && cp -a "$LAYER/lib/systemd/user/$d" /usr/lib/systemd/user/
done
mkdir -p /usr/lib/systemd/system /usr/lib/systemd/user
for f in fx-clock-sync.service fx-compact-disk.path fx-compact-disk.service fx-memory-guard.service \
         fx-pad.service fx-pad@.service fx-reclaim-memory.path fx-reclaim-memory.service; do
    install -m 0644 "$LAYER/lib/systemd/system/$f" /usr/lib/systemd/system/$f
done
for f in fx-clipboard-agent.service fx-progress-agent.service steam.service \
         steamac-fex-watch.service gamescope-session.service gamescope-session.target; do
    install -m 0644 "$LAYER/lib/systemd/user/$f" /usr/lib/systemd/user/$f
done
ln -sf /usr/lib/systemd/system/fx-compact-disk.path /etc/systemd/system/multi-user.target.wants/fx-compact-disk.path
ln -sf /usr/lib/systemd/system/fx-memory-guard.service /etc/systemd/system/multi-user.target.wants/fx-memory-guard.service
ln -sf /usr/lib/systemd/system/fx-reclaim-memory.path /etc/systemd/system/multi-user.target.wants/fx-reclaim-memory.path
ln -sf ../steamac-share.service /etc/systemd/system/multi-user.target.wants/steamac-share.service

# --- clean up
rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/*.deb
# OCI/Docker leaves these markers in the builder rootfs; without removing them systemd
# inside the VM detects "docker" and applies container semantics to a real guest.
rm -f /.dockerenv /run/.containerenv
: > /etc/machine-id
# Static resolver: systemd-resolved is not installed. (/etc/resolv.conf may be a bind
# mount in the builder container, so overwrite it rather than unlinking it.)
printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/resolv.conf

# --- ext4 partition images (no loop device needed) and a GPT disk:
#     p1 "rootfs" (ROOTFS_PART_MIB, ext4 with the configured tree)
#     p2 "home"   (HOME_SIZE_GIB, ext4 skeleton with steam's .bash_profile; grows on boot)
rm -rf /rootfs /tmp/rootfs.tar /tmp/rootfs.part /tmp/home.part /tmp/homestage
mkdir -p /rootfs
tar -C / --exclude=./proc --exclude=./sys --exclude=./dev --exclude=./work --exclude=./src \
    --exclude=./tmp --exclude=./run --exclude=./rootfs -cf /tmp/rootfs.tar .
tar -C /rootfs -xf /tmp/rootfs.tar
rm -f /tmp/rootfs.tar

truncate -s "${ROOTFS_PART_MIB}M" /tmp/rootfs.part
mkfs.ext4 -q -F -L rootfs -d /rootfs /tmp/rootfs.part

mkdir -p /tmp/homestage/steam
cp -a "$REPO/guest/debian/overlay/home/steam/." /tmp/homestage/steam/
chown -R 1000:1000 /tmp/homestage/steam
truncate -s "${HOME_SIZE_GIB}G" /tmp/home.part
mkfs.ext4 -q -F -L home -m 0 -d /tmp/homestage /tmp/home.part

# Also keep the bare rootfs partition image (bundled/downloaded for "Create New Disk…").
dd if=/tmp/rootfs.part of=/work/out/debian-rootfs.img bs=1M conv=sparse status=none

# GPT disk (p1 rootfs, p2 home), written by a dependency-free Python helper.
python3 /src/scripts/debian/make-disk.py /work/out/debian.img /tmp/rootfs.part /tmp/home.part \
    "$ROOTFS_PART_MIB" "$HOME_SIZE_GIB"
rm -f /tmp/rootfs.part /tmp/home.part
echo "[debian-disk] /work/out/debian.img: apparent $(du -h --apparent-size /work/out/debian.img | cut -f1), allocated $(du -h /work/out/debian.img | cut -f1); p1 rootfs ${ROOTFS_PART_MIB} MiB, p2 home ${HOME_SIZE_GIB} GiB"
