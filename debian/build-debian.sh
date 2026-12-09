#!/bin/bash
# Build a ready-to-flash Debian 13 (trixie, armhf) + Phosh Linux image and
# optimized mainline 7.3.1 boot.img for Samsung Galaxy Tab E 9.6 3G (SM-T561,
# gtel3g) booting directly from internal eMMC (PARTLABEL=userdata).
#
# Runs cleanly in Windows 11 WSL2 (Ubuntu 24.04) in ~10-15 min using ~5 GB disk.
#
# Usage:
#   ./debian/build-debian.sh
#
# Optional env overrides:
#   DTB=sc7730-samsung-gtel3g.dtb   (default: SM-T561; use sc7730-samsung-gtelwifi.dtb for SM-T560)
#   DEBIAN_SUITE=trixie
#   TAB_USER=tab
#   TAB_PASS=1234
#   CPU_MAX_KHZ=1300000             (set 1612000 for overclocking)
#   OUT_DIR=~/gtel3g-debian-out
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
KVER=${KVER:-7.3.1}
DTB=${DTB:-sc7730-samsung-gtel3g.dtb}
DEBIAN_SUITE=${DEBIAN_SUITE:-trixie}
TAB_USER=${TAB_USER:-tab}
TAB_PASS=${TAB_PASS:-1234}
CPU_MAX_KHZ=${CPU_MAX_KHZ:-1300000}
WORK_DIR=${WORK_DIR:-$HOME/gtel3g-debian-work}
OUT_DIR=${OUT_DIR:-$HOME/gtel3g-debian-out}

KSRC="$WORK_DIR/linux-$KVER"
KOUT="$WORK_DIR/kout"
ROOTFS="$WORK_DIR/rootfs"
PKG_DEV="$REPO_ROOT/packages/device-samsung-gtelwifi"
FW_SRC="$REPO_ROOT/lineageos/device/samsung/gtelwifi"

need() {
	command -v "$1" >/dev/null 2>&1 || {
		echo "Missing required tool: $1" >&2
		echo "Install prerequisites:" >&2
		echo "  sudo apt-get update && sudo apt-get install -y \\" >&2
		echo "    bc bison build-essential cpio curl debootstrap flex \\" >&2
		echo "    gcc-arm-linux-gnueabihf git kmod libelf-dev libssl-dev \\" >&2
		echo "    python3 qemu-user-static rsync xz-utils" >&2
		exit 1
	}
}

for cmd in arm-linux-gnueabihf-gcc bc bison cpio curl debootstrap flex git make python3 qemu-arm-static rsync; do
	need "$cmd"
done

mkdir -p "$WORK_DIR" "$OUT_DIR"

echo "=== [1/4] Preparing Linux $KVER + patches 0001-0131 ==="
TARBALL="$WORK_DIR/linux-$KVER.tar.xz"
if [ ! -f "$TARBALL" ]; then
	curl -fL -o "$TARBALL" "https://cdn.kernel.org/pub/linux/kernel/v${KVER%%.*}.x/linux-$KVER.tar.xz"
fi

STAMP=$(cat "$REPO_ROOT"/patches/*.patch | sha256sum | awk '{print $1}')
if [ ! -f "$KSRC/.patch-stamp" ] || [ "$(cat "$KSRC/.patch-stamp")" != "$STAMP" ]; then
	rm -rf "$KSRC"
	tar -C "$WORK_DIR" -xf "$TARBALL"
	git -C "$KSRC" init -q
	git -C "$KSRC" add -A
	git -C "$KSRC" -c user.name=build -c user.email=build@localhost commit -q -m "Linux $KVER"
	git -C "$KSRC" -c user.name=build -c user.email=build@localhost am -q "$REPO_ROOT"/patches/*.patch
	echo "$STAMP" > "$KSRC/.patch-stamp"
else
	echo "  -> Patched Linux $KVER tree already up to date"
fi

echo "=== [2/4] Building optimized Linux $KVER kernel + modules + $DTB ==="
mkdir -p "$KOUT"
MAKE="make -C $KSRC ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- O=$KOUT"
$MAKE allnoconfig
"$KSRC/scripts/kconfig/merge_config.sh" -m -O "$KOUT" "$KOUT/.config" \
	"$REPO_ROOT/buildkit/gtelwifi.config" \
	"$REPO_ROOT/debian/gtel3g-debian.config"
$MAKE olddefconfig
$MAKE -j"$(nproc)" zImage dtbs modules

# Pack Android v0 boot.img with SPRD dt.img (all board revisions) and a tiny empty ramdisk for sboot
EMPTY_RD="$WORK_DIR/empty-ramdisk.cpio.gz"
printf '' | cpio -H newc -o --quiet | gzip -9 > "$EMPTY_RD"
python3 "$REPO_ROOT/lineageos/device/samsung/gtelwifi/tools/mkbootimg_sprd.py" \
	--kernel "$KOUT/arch/arm/boot/zImage" \
	--ramdisk "$EMPTY_RD" \
	--sprd_dtb "$KOUT/arch/arm/boot/dts/unisoc/$DTB" \
	--pagesize 2048 --base 0x00000000 \
	--kernel_offset 0x00008000 --ramdisk_offset 0x01000000 \
	--second_offset 0x00f00000 --tags_offset 0x00000100 --header_version 0 \
	-o "$OUT_DIR/debian-gtel3g-boot.img"

echo "  -> Built $OUT_DIR/debian-gtel3g-boot.img ($(stat -c%s "$OUT_DIR/debian-gtel3g-boot.img") bytes)"

echo "=== [3/4] Building Debian $DEBIAN_SUITE (armhf) + Phosh rootfs (requires sudo) ==="
sudo rm -rf "$ROOTFS"
sudo debootstrap --arch=armhf --foreign "$DEBIAN_SUITE" "$ROOTFS" http://deb.debian.org/debian
sudo cp "$(command -v qemu-arm-static)" "$ROOTFS/usr/bin/"

cleanup_mounts() {
	for m in dev/pts dev proc sys; do
		sudo umount -lf "$ROOTFS/$m" 2>/dev/null || true
	done
}
trap cleanup_mounts EXIT

sudo chroot "$ROOTFS" /debootstrap/debootstrap --second-stage

# Install kernel modules directly into rootfs
sudo $MAKE INSTALL_MOD_PATH="$ROOTFS" INSTALL_MOD_STRIP=1 modules_install

# Copy Wi-Fi/BT firmware and NVRAM (both gtel3g and gtelwifi compatible names)
sudo mkdir -p "$ROOTFS/lib/firmware/brcm"
sudo cp -f "$FW_SRC/firmware/brcm/brcmfmac43430-sdio.bin" "$ROOTFS/lib/firmware/brcm/"
sudo cp -f "$FW_SRC/firmware/brcm/brcmfmac43430-sdio.clm_blob" "$ROOTFS/lib/firmware/brcm/"
sudo cp -f "$FW_SRC/firmware/brcm/BCM43430A1.hcd" "$ROOTFS/lib/firmware/brcm/"
sudo cp -f "$FW_SRC/configs/wifi/nvram_net.txt" "$ROOTFS/lib/firmware/brcm/brcmfmac43430-sdio.samsung,gtel3g.txt"
sudo cp -f "$FW_SRC/configs/wifi/nvram_net.txt" "$ROOTFS/lib/firmware/brcm/brcmfmac43430-sdio.samsung,gtelwifi.txt"

# Copy hardware integration files from packages/device-samsung-gtelwifi
sudo install -Dm644 "$PKG_DEV/drirc.conf" "$ROOTFS/usr/share/drirc.d/50-samsung-gtelwifi.conf"
sudo install -Dm644 "$PKG_DEV/ucm2/gtelwifi.conf" "$ROOTFS/usr/share/alsa/ucm2/Unisoc/SC7730/gtelwifi/gtelwifi.conf"
sudo install -Dm644 "$PKG_DEV/ucm2/HiFi.conf" "$ROOTFS/usr/share/alsa/ucm2/Unisoc/SC7730/gtelwifi/HiFi.conf"
sudo mkdir -p "$ROOTFS/usr/share/alsa/ucm2/conf.d/simple-card"
sudo ln -sf ../../Unisoc/SC7730/gtelwifi/gtelwifi.conf "$ROOTFS/usr/share/alsa/ucm2/conf.d/simple-card/gtelwifi.conf"

sudo install -Dm644 "$PKG_DEV/90-samsung-gtelwifi-audio.rules" "$ROOTFS/etc/udev/rules.d/90-samsung-gtelwifi-audio.rules"
sudo install -Dm644 "$PKG_DEV/90-samsung-gtelwifi-efs-mac.rules" "$ROOTFS/etc/udev/rules.d/90-samsung-gtelwifi-efs-mac.rules"
sudo install -Dm644 "$PKG_DEV/91-samsung-gtelwifi-gpu-name.rules" "$ROOTFS/etc/udev/rules.d/91-samsung-gtelwifi-gpu-name.rules"
sudo install -Dm755 "$PKG_DEV/efs-mac" "$ROOTFS/usr/libexec/samsung-gtelwifi/efs-mac"
sudo install -Dm755 "$PKG_DEV/cpufreq-limit" "$ROOTFS/usr/libexec/samsung-gtelwifi/cpufreq-limit"
sudo install -Dm755 "$PKG_DEV/samsung-gtelwifi-undim-on-shutdown" "$ROOTFS/usr/libexec/samsung-gtelwifi/undim-on-shutdown"
sudo install -Dm644 "$PKG_DEV/samsung-gtelwifi-cpufreq-limit.service" "$ROOTFS/etc/systemd/system/samsung-gtelwifi-cpufreq-limit.service"
sudo install -Dm644 "$PKG_DEV/samsung-gtelwifi-efs-mac@.service" "$ROOTFS/etc/systemd/system/samsung-gtelwifi-efs-mac@.service"
sudo install -Dm644 "$PKG_DEV/samsung-gtelwifi-undim-on-exit.service" "$ROOTFS/etc/systemd/user/samsung-gtelwifi-undim-on-exit.service"

# CPU max frequency (1300000 default, or 1612000 for OC)
sudo mkdir -p "$ROOTFS/etc/samsung-gtelwifi"
printf 'CPU_MAX_KHZ=%s\n' "$CPU_MAX_KHZ" | sudo tee "$ROOTFS/etc/samsung-gtelwifi/cpufreq.conf" >/dev/null

# Disable brcmfmac firmware supplicant (fixes 4-way WPA handshake on BCM43430A1)
sudo mkdir -p "$ROOTFS/etc/modprobe.d"
echo 'options brcmfmac feature_disable=0x2000' | sudo tee "$ROOTFS/etc/modprobe.d/brcmfmac.conf" >/dev/null

# eMMC mq-deadline & VM/ZRAM tuning for 1.5 GB RAM
cat <<'EOF' | sudo tee "$ROOTFS/etc/udev/rules.d/60-gtel3g-emmc.rules" >/dev/null
ACTION=="add|change", KERNEL=="mmcblk0", ATTR{queue/scheduler}="mq-deadline", ATTR{queue/read_ahead_kb}="128", ATTR{queue/add_random}="0", ATTR{queue/iostats}="0"
EOF

cat <<'EOF' | sudo tee "$ROOTFS/etc/sysctl.d/99-gtel3g.conf" >/dev/null
vm.swappiness = 100
vm.page-cluster = 0
vm.dirty_background_ratio = 5
vm.dirty_ratio = 15
EOF

# USB NCM fallback network (10.55.0.1/24) so SSH always works over USB
cat <<'EOF' | sudo tee "$ROOTFS/usr/local/sbin/gtel3g-usb-net.sh" >/dev/null
#!/bin/sh
set -e
G=/sys/kernel/config/usb_gadget/g1
[ -d /sys/kernel/config/usb_gadget ] || mount -t configfs none /sys/kernel/config
[ -d "$G" ] && exit 0
mkdir -p "$G"
echo 0x1d6b > "$G/idVendor"
echo 0x0104 > "$G/idProduct"
mkdir -p "$G/strings/0x409"
echo "gtel3g" > "$G/strings/0x409/serialnumber"
echo "Samsung" > "$G/strings/0x409/manufacturer"
echo "Galaxy Tab E Linux" > "$G/strings/0x409/product"
mkdir -p "$G/configs/c.1/strings/0x409"
echo "NCM" > "$G/configs/c.1/strings/0x409/configuration"
mkdir -p "$G/functions/ncm.usb0"
ln -s "$G/functions/ncm.usb0" "$G/configs/c.1/"
echo 20200000.usb > "$G/UDC"
sleep 1
ip link set usb0 up 2>/dev/null || true
ip addr replace 10.55.0.1/24 dev usb0 2>/dev/null || true
EOF
sudo chmod 0755 "$ROOTFS/usr/local/sbin/gtel3g-usb-net.sh"

cat <<'EOF' | sudo tee "$ROOTFS/etc/systemd/system/gtel3g-usb-net.service" >/dev/null
[Unit]
Description=Configure USB NCM network gadget (10.55.0.1)
After=systemd-udevd.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/gtel3g-usb-net.sh

[Install]
WantedBy=multi-user.target
EOF

# Configure apt sources, hostname, fstab, packages and user inside chroot
cat <<EOF | sudo tee "$ROOTFS/etc/apt/sources.list" >/dev/null
deb http://deb.debian.org/debian $DEBIAN_SUITE main contrib non-free non-free-firmware
deb http://deb.debian.org/debian $DEBIAN_SUITE-updates main contrib non-free non-free-firmware
deb http://deb.debian.org/debian-security $DEBIAN_SUITE-security main contrib non-free non-free-firmware
EOF

echo "gtel3g" | sudo tee "$ROOTFS/etc/hostname" >/dev/null
cat <<'EOF' | sudo tee "$ROOTFS/etc/hosts" >/dev/null
127.0.0.1 localhost
127.0.1.1 gtel3g
::1       localhost ip6-localhost ip6-loopback
EOF

cat <<'EOF' | sudo tee "$ROOTFS/etc/fstab" >/dev/null
PARTLABEL=userdata / ext4 defaults,noatime,errors=remount-ro 0 1
EOF

sudo mount --bind /dev "$ROOTFS/dev"
sudo mount --bind /dev/pts "$ROOTFS/dev/pts"
sudo mount --bind /proc "$ROOTFS/proc"
sudo mount --bind /sys "$ROOTFS/sys"

sudo chroot "$ROOTFS" /bin/bash -euo pipefail -c "
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  systemd-sysv systemd-timesyncd libpam-systemd udev dbus dbus-user-session \
  polkitd sudo locales ca-certificates fonts-dejavu-core \
  iproute2 iputils-ping rfkill network-manager bluez openssh-server \
  phosh-core squeekboard phoc phosh-plugins gnome-control-center \
  xdg-desktop-portal-gtk \
  libgl1-mesa-dri libegl-mesa0 libgles2 mesa-utils \
  pipewire pipewire-pulse wireplumber alsa-ucm-conf alsa-utils \
  iio-sensor-proxy power-profiles-daemon upower \
  zram-tools firefox-esr mpv yt-dlp gnome-console nautilus evince loupe

# 9.6-inch 800x1280 panel (~157 ppi): native scale 1.0 looks crisp and fits well
mkdir -p /etc/phosh
cat > /etc/phosh/phoc.ini <<'PEOF'
[output:DSI-1]
scale = 1
PEOF

# ZRAM: 100% RAM with fast LZ4 compression
cat > /etc/default/zramswap <<'ZEOF'
ALGO=lz4
PERCENT=100
PRIORITY=100
ZEOF

# Create default user
if ! id -u '$TAB_USER' >/dev/null 2>&1; then
  useradd -m -s /bin/bash -G sudo,video,audio,render,input,netdev,bluetooth,plugdev '$TAB_USER'
fi
echo '$TAB_USER:$TAB_PASS' | chpasswd
echo 'root:$TAB_PASS' | chpasswd

# Enable services (handle phosh unit name across trixie variants)
systemctl enable NetworkManager bluetooth ssh systemd-timesyncd zramswap \
  samsung-gtelwifi-cpufreq-limit gtel3g-usb-net
systemctl enable phosh 2>/dev/null || true

# Ensure GPU, audio, accelerometer, and Wi-Fi/BT modules load at boot
cat > /etc/modules-load.d/gtel3g.conf <<'MEOF'
lima
brcmfmac
hci_uart
snd-soc-sc2723
snd-soc-sprd-vbc-sc7730
snd-soc-simple-card
st_accel_i2c
MEOF

apt-get clean
rm -rf /var/lib/apt/lists/*
"

cleanup_mounts
trap - EXIT
sudo rm -f "$ROOTFS/usr/bin/qemu-arm-static"

echo "=== [4/4] Packing rootfs tarball ==="
sudo tar --numeric-owner -czpf "$OUT_DIR/debian-gtel3g-rootfs.tar.gz" -C "$ROOTFS" .
sudo chown "$(id -u):$(id -g)" "$OUT_DIR/debian-gtel3g-rootfs.tar.gz"

echo ""
echo "=== DONE! Output files in $OUT_DIR ==="
ls -lh "$OUT_DIR/debian-gtel3g-boot.img" "$OUT_DIR/debian-gtel3g-rootfs.tar.gz"
