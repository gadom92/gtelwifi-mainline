#!/bin/bash
# Build a fully featured, optimized Debian 13 (trixie, armhf) + Phosh Linux
# system and mainline 7.3.1 boot.img for Samsung Galaxy Tab E 9.6 3G (SM-T561,
# gtel3g) booting directly from internal eMMC (PARTLABEL=userdata).
#
# Runs in Windows 11 WSL2 (Ubuntu 24.04) in ~10-15 min using ~5-6 GB disk.
#
# Usage:
#   ./debian/build-debian.sh [/path/to/T561XXU0APL1.zip|tar.md5|/mnt/stock]
#   ./debian/build-debian.sh --kernel-only   (fast ~1-2 min boot.img + modules.tar.gz only)
#
# Passing your stock Android 4.4 firmware archive (optional) also extracts the
# rear (5 MP AF) and front camera register tables into /lib/firmware/.
#
# Optional env overrides:
#   DTB=sc7730-samsung-gtel3g.dtb   (default: SM-T561; SM-T560: sc7730-samsung-gtelwifi.dtb)
#   DEBIAN_SUITE=trixie
#   TAB_USER=tab
#   TAB_PASS=1234
#   TAB_LOCALE=pl_PL.UTF-8
#   CPU_MAX_KHZ=1612000             (default OC; set 1300000 for stock clock)
#   OUT_DIR=~/gtel3g-debian-out
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/.." && pwd)
KERNEL_ONLY=0
STOCK_ARCHIVE=""
for arg in "$@"; do
	case "$arg" in
		--kernel-only) KERNEL_ONLY=1 ;;
		*) STOCK_ARCHIVE="$arg" ;;
	esac
done
KVER=${KVER:-7.3.1}
DTB=${DTB:-sc7730-samsung-gtel3g.dtb}
DEBIAN_SUITE=${DEBIAN_SUITE:-trixie}
TAB_USER=${TAB_USER:-tab}
TAB_PASS=${TAB_PASS:-1234}
TAB_LOCALE=${TAB_LOCALE:-pl_PL.UTF-8}
CPU_MAX_KHZ=${CPU_MAX_KHZ:-1612000}
WORK_DIR=${WORK_DIR:-$HOME/gtel3g-debian-work}
OUT_DIR=${OUT_DIR:-$HOME/gtel3g-debian-out}

KSRC="$WORK_DIR/linux-$KVER"
KOUT="$WORK_DIR/kout"
ROOTFS="$WORK_DIR/rootfs"
PKG_DEV="$REPO_ROOT/device"
FW_SRC="$REPO_ROOT/firmware/brcm"

need() {
	command -v "$1" >/dev/null 2>&1 || {
		echo "Missing required tool: $1" >&2
		echo "Install prerequisites:" >&2
		echo "  sudo apt-get update && sudo apt-get install -y \\" >&2
		echo "    android-sdk-libsparse-utils bc bison build-essential cpio curl \\" >&2
		echo "    debootstrap flex gcc-arm-linux-gnueabihf git kmod libelf-dev \\" >&2
		echo "    libssl-dev python3 qemu-user-static rsync unzip xz-utils" >&2
		exit 1
	}
}

for cmd in arm-linux-gnueabihf-gcc bc bison cpio curl flex git make python3; do
	need "$cmd"
done
if [ "$KERNEL_ONLY" -eq 0 ]; then
	for cmd in debootstrap qemu-arm-static rsync; do
		need "$cmd"
	done
fi

mkdir -p "$WORK_DIR" "$OUT_DIR"

echo "=== [1/5] Preparing Linux $KVER + patches 0001-0132 ==="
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

echo "=== [2/5] Building optimized Linux $KVER kernel + modules + $DTB ==="
mkdir -p "$KOUT"
MAKE="make -C $KSRC ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- O=$KOUT"
CFG_STAMP=$(cat "$REPO_ROOT/debian/gtelwifi-base.config" "$REPO_ROOT/debian/gtel3g-debian.config" "$KSRC/.patch-stamp" | sha256sum | awk '{print $1}')
if [ ! -f "$KOUT/.cfg-stamp" ] || [ "$(cat "$KOUT/.cfg-stamp")" != "$CFG_STAMP" ] || [ ! -f "$KOUT/arch/arm/boot/zImage" ]; then
	$MAKE allnoconfig
	"$KSRC/scripts/kconfig/merge_config.sh" -m -O "$KOUT" "$KOUT/.config" \
		"$REPO_ROOT/debian/gtelwifi-base.config" \
		"$REPO_ROOT/debian/gtel3g-debian.config"
	$MAKE olddefconfig
	$MAKE -j"$(nproc)" zImage dtbs modules
	echo "$CFG_STAMP" > "$KOUT/.cfg-stamp"
else
	echo "  -> Kernel zImage, DTBs and modules already built and up to date"
fi

# Pack Android v0 boot.img with SPRD dt.img (all board revisions) and tiny empty ramdisk for sboot
EMPTY_RD="$WORK_DIR/empty-ramdisk.cpio.gz"
printf '' | cpio -H newc -o --quiet | gzip -9 > "$EMPTY_RD"
python3 "$REPO_ROOT/tools/mkbootimg_sprd.py" \
	--kernel "$KOUT/arch/arm/boot/zImage" \
	--ramdisk "$EMPTY_RD" \
	--sprd_dtb "$KOUT/arch/arm/boot/dts/unisoc/$DTB" \
	--pagesize 2048 --base 0x00000000 \
	--kernel_offset 0x00008000 --ramdisk_offset 0x01000000 \
	--second_offset 0x00f00000 --tags_offset 0x00000100 --header_version 0 \
	-o "$OUT_DIR/debian-gtel3g-boot.img"

echo "  -> Built $OUT_DIR/debian-gtel3g-boot.img ($(stat -c%s "$OUT_DIR/debian-gtel3g-boot.img") bytes)"

if [ "$KERNEL_ONLY" -eq 1 ]; then
	MOD_STAGE=$(mktemp -d)
	$MAKE INSTALL_MOD_PATH="$MOD_STAGE" INSTALL_MOD_STRIP=1 modules_install >/dev/null
	tar -C "$MOD_STAGE" -czf "$OUT_DIR/debian-gtel3g-modules.tar.gz" lib/modules
	rm -rf "$MOD_STAGE"
	echo "  -> Built $OUT_DIR/debian-gtel3g-modules.tar.gz ($(stat -c%s "$OUT_DIR/debian-gtel3g-modules.tar.gz") bytes)"
	echo "Kernel-only build complete!"
	exit 0
fi

echo "=== [3/5] Building Debian $DEBIAN_SUITE (armhf) + Phosh rootfs (requires sudo) ==="
sudo rm -rf "$ROOTFS"
sudo debootstrap --arch=armhf --foreign "$DEBIAN_SUITE" "$ROOTFS" http://deb.debian.org/debian
sudo cp "$(command -v qemu-arm-static)" "$ROOTFS/usr/bin/"

TMP_STOCK=""
cleanup_mounts() {
	for m in dev/pts dev proc sys; do
		sudo umount -lf "$ROOTFS/$m" 2>/dev/null || true
	done
	if [ -n "$TMP_STOCK" ]; then
		sudo umount -lf "$TMP_STOCK/mnt" 2>/dev/null || true
		rm -rf "$TMP_STOCK"
	fi
}
trap cleanup_mounts EXIT

# Ensure qemu-arm binfmt_misc handler is registered (WSL2 resets it on restart)
if [ ! -e /proc/sys/fs/binfmt_misc/qemu-arm ]; then
	sudo mountpoint -q /proc/sys/fs/binfmt_misc || sudo mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc 2>/dev/null || true
	[ -e /proc/sys/fs/binfmt_misc/qemu-arm ] || \
		printf '%s\n' ':qemu-arm:M::\x7fELF\x01\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x28\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:/usr/bin/qemu-arm-static:F' | \
		sudo tee /proc/sys/fs/binfmt_misc/register >/dev/null 2>&1 || true
fi

sudo chroot "$ROOTFS" /debootstrap/debootstrap --second-stage

# Install kernel modules directly into rootfs
sudo $MAKE INSTALL_MOD_PATH="$ROOTFS" INSTALL_MOD_STRIP=1 modules_install

# Copy Wi-Fi/BT firmware and NVRAM (both gtel3g and gtelwifi compatible names)
sudo mkdir -p "$ROOTFS/lib/firmware/brcm"
sudo cp -f "$FW_SRC/brcmfmac43430-sdio.bin" "$ROOTFS/lib/firmware/brcm/"
sudo cp -f "$FW_SRC/brcmfmac43430-sdio.clm_blob" "$ROOTFS/lib/firmware/brcm/"
sudo cp -f "$FW_SRC/BCM43430A1.hcd" "$ROOTFS/lib/firmware/brcm/"
sudo cp -f "$FW_SRC/nvram_net.txt" "$ROOTFS/lib/firmware/brcm/brcmfmac43430-sdio.samsung,gtel3g.txt"
sudo cp -f "$FW_SRC/nvram_net.txt" "$ROOTFS/lib/firmware/brcm/brcmfmac43430-sdio.samsung,gtelwifi.txt"
sudo cp -f "$FW_SRC/nvram_net.txt" "$ROOTFS/lib/firmware/brcm/brcmfmac43430-sdio.txt"

# Optional: extract rear (5 MP AF) & front camera sensor tables from stock firmware
if [ -n "$STOCK_ARCHIVE" ]; then
	echo "=== [3b/5] Extracting camera firmware tables from $STOCK_ARCHIVE ==="
	CAM_SO=""
	if [ -d "$STOCK_ARCHIVE" ]; then
		for c in "$STOCK_ARCHIVE/lib/hw/camera.sc8830.so" "$STOCK_ARCHIVE/system/lib/hw/camera.sc8830.so"; do
			[ -f "$c" ] && CAM_SO="$c" && break
		done
	elif [ -f "$STOCK_ARCHIVE" ]; then
		need simg2img
		TMP_STOCK=$(mktemp -d)
		case "$STOCK_ARCHIVE" in
			*.zip)
				need unzip
				unzip -o -j "$STOCK_ARCHIVE" "AP_*.tar*" -d "$TMP_STOCK" \
					|| unzip -o -j "$STOCK_ARCHIVE" "*.tar.md5" -d "$TMP_STOCK" \
					|| unzip -o -j "$STOCK_ARCHIVE" "*.tar" -d "$TMP_STOCK"
				TAR_IN=$(find "$TMP_STOCK" -maxdepth 1 \( -name "AP_*.tar*" -o -name "*.tar.md5" -o -name "*.tar" \) | head -n 1)
				tar -xf "$TAR_IN" -C "$TMP_STOCK" system.img
				;;
			*.tar|*.tar.md5)
				tar -xf "$STOCK_ARCHIVE" -C "$TMP_STOCK" system.img
				;;
			*.img)
				cp "$STOCK_ARCHIVE" "$TMP_STOCK/system.img"
				;;
		esac
		simg2img "$TMP_STOCK/system.img" "$TMP_STOCK/system.raw"
		DEBUGFS=$(command -v debugfs 2>/dev/null || echo /usr/sbin/debugfs)
		if [ -x "$DEBUGFS" ]; then
			for p in /lib/hw/camera.sc8830.so /system/lib/hw/camera.sc8830.so; do
				"$DEBUGFS" -R "dump $p $TMP_STOCK/camera.sc8830.so" "$TMP_STOCK/system.raw" >/dev/null 2>&1 || true
				if [ -s "$TMP_STOCK/camera.sc8830.so" ]; then
					CAM_SO="$TMP_STOCK/camera.sc8830.so"
					break
				fi
			done
		fi
		if [ -z "$CAM_SO" ]; then
			mkdir -p "$TMP_STOCK/mnt"
			sudo mount -o ro,loop "$TMP_STOCK/system.raw" "$TMP_STOCK/mnt"
			[ -f "$TMP_STOCK/mnt/lib/hw/camera.sc8830.so" ] && CAM_SO="$TMP_STOCK/mnt/lib/hw/camera.sc8830.so"
		fi
	fi
	if [ -n "$CAM_SO" ]; then
		sudo python3 "$REPO_ROOT/tools/camtables.py" --firmware "$CAM_SO" "$ROOTFS/lib/firmware" || \
			echo "  [!] camtables.py failed on $CAM_SO (offsets match KTU84P.T560XXU0APL1); continuing without camera tables." >&2
	else
		echo "  [!] camera.sc8830.so not found in $STOCK_ARCHIVE; continuing without camera tables." >&2
	fi
fi

# Copy hardware integration files from device/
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

# Tablet form-factor metadata for Phosh/GNOME
cat <<'EOF' | sudo tee "$ROOTFS/etc/machine-info" >/dev/null
CHASSIS=tablet
PRETTY_HOSTNAME="Galaxy Tab E 9.6"
EOF

# CPU max frequency (1300000 default, or 1612000 for OC)
sudo mkdir -p "$ROOTFS/etc/samsung-gtelwifi"
printf 'CPU_MAX_KHZ=%s\n' "$CPU_MAX_KHZ" | sudo tee "$ROOTFS/etc/samsung-gtelwifi/cpufreq.conf" >/dev/null

# Kernel module options:
# - brcmfmac: disable firmware supplicant (fixes 4-way WPA handshake on BCM43430A1)
# - s5k4ecgx: automatic autofocus 1.5 s after preview start (keep still_modes=0 so
#   GNOME Snapshot picks fast 800x480 instead of 1600x1200/5MP on CPU-rendered GTK4)
sudo mkdir -p "$ROOTFS/etc/modprobe.d"
echo 'options brcmfmac feature_disable=0x2000' | sudo tee "$ROOTFS/etc/modprobe.d/brcmfmac.conf" >/dev/null
echo 'options s5k4ecgx preview_af_ms=1500' | sudo tee "$ROOTFS/etc/modprobe.d/s5k4ecgx.conf" >/dev/null

# Disable Wi-Fi power save in NetworkManager + dispatcher (fixes BCM43430A1 SDIO stalls)
sudo mkdir -p "$ROOTFS/etc/NetworkManager/conf.d" "$ROOTFS/etc/NetworkManager/dispatcher.d"
printf '[connection]\nwifi.powersave = 2\n' | sudo tee "$ROOTFS/etc/NetworkManager/conf.d/wifi-powersave-off.conf" >/dev/null
cat <<'EOF' | sudo tee "$ROOTFS/etc/NetworkManager/dispatcher.d/99-wlan0-fast" >/dev/null
#!/bin/sh
[ "$1" = "wlan0" ] && [ "$2" = "up" ] || exit 0
/usr/sbin/iw reg set PL 2>/dev/null || true
/usr/sbin/iw dev wlan0 set power_save off 2>/dev/null || true
EOF
sudo chmod 0755 "$ROOTFS/etc/NetworkManager/dispatcher.d/99-wlan0-fast"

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

# USB NCM fallback network (10.55.0.1/24) with fixed host MAC so SSH always works over USB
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
echo "02:00:00:73:56:02" > "$G/functions/ncm.usb0/host_addr"
echo "02:00:00:73:56:01" > "$G/functions/ncm.usb0/dev_addr"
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

# Optional SM-T561 3G modem loader helper (run manually if you want /dev/stty_w0)
cat <<'EOF' | sudo tee "$ROOTFS/usr/local/sbin/gtel3g-modem-load.sh" >/dev/null
#!/bin/sh
set -e
[ -e /proc/cpw/start ] || { echo "No /proc/cpw (SPRD_CPROC)" >&2; exit 1; }
dd if=/dev/disk/by-partlabel/MODEM of=/proc/cpw/modem bs=65536
dd if=/dev/disk/by-partlabel/WDSP of=/proc/cpw/dsp bs=65536
echo 1 > /proc/cpw/start
echo "CP started: $(cat /proc/cpw/status)"
EOF
sudo chmod 0755 "$ROOTFS/usr/local/sbin/gtel3g-modem-load.sh"

# Smooth 720p H.264 playback defaults for mpv & Firefox ESR (steer YouTube away from AV1/VP9)
sudo mkdir -p "$ROOTFS/etc/mpv" "$ROOTFS/etc/firefox-esr"
cat <<'EOF' | sudo tee "$ROOTFS/etc/mpv/mpv.conf" >/dev/null
vo=gpu
gpu-api=opengl
gpu-context=wayland
hwdec=no
vd-lavc-threads=4
vd-lavc-fast=yes
vd-lavc-skiploopfilter=nonref
profile=fast
ytdl-format=bestvideo[height<=720][fps<=30][vcodec^=avc1]+bestaudio/best[height<=720]
EOF

cat <<'EOF' | sudo tee "$ROOTFS/etc/firefox-esr/gtel3g.js" >/dev/null
// Steer YouTube in Firefox to H.264 instead of heavy software AV1/VP9 on Cortex-A7
pref("media.av1.enabled", false);
pref("media.mediasource.vp9.enabled", false);
pref("media.hardware-video-decoding.enabled", false);
// Keep memory footprint and eMMC writes lean on 1.5 GB RAM / 8 GB eMMC
pref("dom.ipc.processCount", 2);
pref("browser.cache.disk.enable", false);
pref("browser.cache.memory.capacity", 32768);
pref("browser.tabs.unloadOnLowMemory", true);
pref("toolkit.cosmeticAnimations.enabled", false);
pref("network.prefetch-next", false);
pref("network.dns.disablePrefetch", true);
EOF

# Native Wayland for Firefox, Qt5/Qt6, and SDL2 (with X11 fallback for legacy games)
sudo mkdir -p "$ROOTFS/etc/environment.d" "$ROOTFS/etc/systemd/journald.conf.d" "$ROOTFS/etc/apt/apt.conf.d"
cat <<'EOF' | sudo tee "$ROOTFS/etc/environment.d/90-wayland.conf" >/dev/null
MOZ_ENABLE_WAYLAND=1
QT_QPA_PLATFORM=wayland;xcb
SDL_VIDEODRIVER=wayland,x11
EOF

# Keep journald in RAM (reduces small random writes on old eMMC)
cat <<'EOF' | sudo tee "$ROOTFS/etc/systemd/journald.conf.d/99-volatile.conf" >/dev/null
[Journal]
Storage=volatile
RuntimeMaxUse=24M
EOF

# Force IPv4 in apt (avoids slow/broken IPv6 paths on some home routers)
echo 'Acquire::ForceIPv4 "true";' | sudo tee "$ROOTFS/etc/apt/apt.conf.d/99force-ipv4" >/dev/null

# Install custom Tab E tools: Mali-400 GLES2 camera app, curated App Store,
# hardware navigation keys mapper (Home/Back/Recents), and on-device camera patcher
sudo install -Dm755 "$REPO_ROOT/debian/gtel3g-camera" "$ROOTFS/usr/local/bin/gtel3g-camera"
sudo install -Dm755 "$REPO_ROOT/debian/gtel3g-apps" "$ROOTFS/usr/local/bin/gtel3g-apps"
sudo install -Dm755 "$REPO_ROOT/debian/gtel3g-navkeys" "$ROOTFS/usr/local/sbin/gtel3g-navkeys"
sudo install -Dm755 "$REPO_ROOT/debian/fix-camera-debian.sh" "$ROOTFS/usr/local/bin/gtel3g-fix-camera"

sudo mkdir -p "$ROOTFS/usr/local/share/applications"
cat <<'EOF' | sudo tee "$ROOTFS/usr/local/share/applications/gtel3g-camera.desktop" >/dev/null
[Desktop Entry]
Name=Aparat (GLES2)
Comment=Szybki aparat z akceleracja Mali-400 GLES 2.0 i autoobrotem
Exec=/usr/local/bin/gtel3g-camera
Icon=camera-photo
Terminal=false
Type=Application
Categories=AudioVideo;Video;Photography;
X-Purism-FormFactor=Workstation;Mobile;
StartupNotify=true
EOF

cat <<'EOF' | sudo tee "$ROOTFS/usr/local/share/applications/gtel3g-apps.desktop" >/dev/null
[Desktop Entry]
Name=Aplikacje Tab E
Comment=Prosty sklep z polecanymi, lekkimi aplikacjami dla Galaxy Tab E
Exec=/usr/local/bin/gtel3g-apps
Icon=system-software-install
Terminal=false
Type=Application
Categories=System;PackageManager;
X-Purism-FormFactor=Workstation;Mobile;
StartupNotify=true
EOF

cat <<EOF | sudo tee "$ROOTFS/etc/systemd/system/gtel3g-navkeys.service" >/dev/null
[Unit]
Description=Samsung Galaxy Tab E hardware navigation keys mapper for Phosh
After=systemd-udevd.service phosh.service

[Service]
Type=simple
User=$TAB_USER
SupplementaryGroups=input
Environment=XDG_RUNTIME_DIR=/run/user/1000
Environment=DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
ExecStart=/usr/local/sbin/gtel3g-navkeys
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF

# Configure apt sources, hostname, fstab, packages and user inside chroot
cat <<EOF | sudo tee "$ROOTFS/etc/apt/sources.list" >/dev/null
deb http://deb.debian.org/debian $DEBIAN_SUITE main contrib non-free non-free-firmware
deb http://deb.debian.org/debian $DEBIAN_SUITE-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security $DEBIAN_SUITE-security main contrib non-free non-free-firmware
EOF

echo "gtel3g" | sudo tee "$ROOTFS/etc/hostname" >/dev/null
cat <<'EOF' | sudo tee "$ROOTFS/etc/hosts" >/dev/null
127.0.0.1 localhost
127.0.1.1 gtel3g
::1       localhost ip6-localhost ip6-loopback
EOF

cat <<'EOF' | sudo tee "$ROOTFS/etc/fstab" >/dev/null
PARTLABEL=userdata / ext4 defaults,noatime,nodiratime,lazytime,commit=60,errors=remount-ro 0 1
LABEL=debian-home /home ext4 defaults,noatime,nodiratime,lazytime,commit=60,nofail,x-systemd.device-timeout=3 0 2
tmpfs /tmp tmpfs defaults,noatime,nosuid,nodev,size=256M 0 0
EOF

# If SYSTEM (1.5 GiB) is formatted with label "debian-home", initialize /home/$TAB_USER on first boot
cat <<EOF | sudo tee "$ROOTFS/etc/systemd/system/gtel3g-init-home.service" >/dev/null
[Unit]
Description=Initialize user home directory on external /home partition
After=local-fs.target
Before=systemd-user-sessions.service phosh.service

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'if [ ! -d /home/$TAB_USER ]; then mkdir -p /home/$TAB_USER && cp -a /etc/skel/. /home/$TAB_USER/ && chown -R $TAB_USER:$TAB_USER /home/$TAB_USER; fi'

[Install]
WantedBy=multi-user.target
EOF

sudo mount --bind /dev "$ROOTFS/dev"
sudo mount --bind /dev/pts "$ROOTFS/dev/pts"
sudo mount --bind /proc "$ROOTFS/proc"
sudo mount --bind /sys "$ROOTFS/sys"

echo "=== [4/5] Installing Phosh, PipeWire+BT, Mesa lima, camera & apps inside chroot ==="
sudo chroot "$ROOTFS" /bin/bash -euo pipefail -c "
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  systemd-sysv systemd-timesyncd libpam-systemd udev dbus dbus-user-session \
  polkitd pkexec sudo locales ca-certificates curl fonts-dejavu-core fonts-noto-color-emoji \
  libcap2-bin kbd dconf-cli \
  iproute2 iputils-ping iw rfkill network-manager wpasupplicant wireless-regdb bluez openssh-server \
  phosh-core squeekboard phoc phosh-plugins gnome-control-center \
  xwayland wtype qtwayland5 qt6-wayland \
  switcheroo-control xdg-desktop-portal-gtk gvfs-backends udisks2 \
  dosfstools exfatprogs \
  libgl1-mesa-dri libegl-mesa0 libgles2 mesa-utils \
  pipewire pipewire-pulse pipewire-alsa wireplumber libspa-0.2-bluetooth \
  libspa-0.2-libcamera gstreamer1.0-pipewire \
  alsa-ucm-conf alsa-utils \
  iio-sensor-proxy power-profiles-daemon upower \
  libcamera-tools gstreamer1.0-libcamera gstreamer1.0-libav \
  gstreamer1.0-plugins-good gstreamer1.0-plugins-bad gstreamer1.0-gl \
  gstreamer1.0-gtk3 gstreamer1.0-tools v4l-utils \
  python3-gi python3-gi-cairo gir1.2-gtk-3.0 gir1.2-gstreamer-1.0 \
  zram-tools earlyoom usbutils \
  firefox-esr mpv yt-dlp gnome-console nautilus evince loupe

# Locales (Polish + English)
sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/; s/^# *pl_PL.UTF-8/pl_PL.UTF-8/' /etc/locale.gen
locale-gen
update-locale LANG=$TAB_LOCALE

# 9.6-inch 800x1280 panel (~157 ppi): native scale 1.0 + XWayland for legacy X11 apps/games
mkdir -p /etc/phosh
cat > /etc/phosh/phoc.ini <<'PEOF'
[core]
xwayland = true

[output:DSI-1]
scale = 1
PEOF

# System-wide Phosh/GTK defaults: snappy UI (no animations), touch-friendly 1.15 text scale, OSK enabled
# Lock screen-keyboard-enabled=true so Phosh docked mode does not hide OSK when a USB OTG mouse is plugged in
mkdir -p /etc/dconf/profile /etc/dconf/db/local.d/locks
cat > /etc/dconf/profile/user <<'DEOF'
user-db:user
system-db:local
DEOF
cat > /etc/dconf/db/local.d/00-gtel3g <<'DEOF'
[org/gnome/desktop/interface]
enable-animations=false
text-scaling-factor=1.15

[org/gnome/desktop/a11y/applications]
screen-keyboard-enabled=true
DEOF
cat > /etc/dconf/db/local.d/locks/00-gtel3g-osk <<'DEOF'
/org/gnome/desktop/a11y/applications/screen-keyboard-enabled
DEOF
dconf update 2>/dev/null || true

# ZRAM: 150% RAM with zstd compression (fits more Firefox tabs in 1.5 GB RAM)
cat > /etc/default/zramswap <<'ZEOF'
ALGO=zstd
PERCENT=150
PRIORITY=100
ZEOF

# Create default user
if ! id -u '$TAB_USER' >/dev/null 2>&1; then
  useradd -m -s /bin/bash -G sudo,video,audio,render,input,netdev,bluetooth,plugdev '$TAB_USER'
fi
echo '$TAB_USER:$TAB_PASS' | chpasswd
echo 'root:$TAB_PASS' | chpasswd

# Samsung sboot passes init=/init on its cmdline; symlink to systemd
ln -sf /sbin/init /init

# Ensure phosh.service launches phosh-session directly on tty1 with chosen locale
mkdir -p /etc/systemd/system/phosh.service.d
cat > /etc/systemd/system/phosh.service.d/override.conf <<'OEOF'
[Service]
Environment=LANG=$TAB_LOCALE
TTYPath=/dev/tty1
UtmpIdentifier=tty1
ExecStart=
ExecStart=/usr/bin/phosh-session
ExecStartPost=
OEOF

# Enable services
systemctl enable NetworkManager bluetooth ssh systemd-timesyncd zramswap earlyoom \
  fstrim.timer switcheroo-control samsung-gtelwifi-cpufreq-limit gtel3g-usb-net gtel3g-navkeys gtel3g-init-home
systemctl enable phosh 2>/dev/null || true
systemctl --global enable samsung-gtelwifi-undim-on-exit.service 2>/dev/null || true
update-desktop-database /usr/local/share/applications 2>/dev/null || true

# Ensure GPU, audio, accelerometer, cameras, and Wi-Fi/BT modules load at boot
cat > /etc/modules-load.d/gtel3g.conf <<'MEOF'
lima
brcmfmac
hci_uart
snd-soc-sc2723
snd-soc-sprd-vbc-sc7730
snd-soc-simple-card
st_accel_i2c
sc7730_dcam
s5k4ecgx
sr200pc20m
MEOF

apt-get clean
rm -rf /var/lib/apt/lists/*
"

cleanup_mounts
trap - EXIT
sudo rm -f "$ROOTFS/usr/bin/qemu-arm-static"

echo "=== [5/5] Packing rootfs tarball ==="
sudo tar --numeric-owner -czpf "$OUT_DIR/debian-gtel3g-rootfs.tar.gz" -C "$ROOTFS" .
sudo chown "$(id -u):$(id -g)" "$OUT_DIR/debian-gtel3g-rootfs.tar.gz"

echo ""
echo "=== DONE! Output files in $OUT_DIR ==="
ls -lh "$OUT_DIR/debian-gtel3g-boot.img" "$OUT_DIR/debian-gtel3g-rootfs.tar.gz"
