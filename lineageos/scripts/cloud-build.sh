#!/bin/bash
# End-to-end resumable LineageOS 24.0 builder for SM-T561 (gtel3g) on a fresh
# Ubuntu 24.04 cloud VM (Hetzner CCX43 / Google Cloud n2-standard-16 / etc.
# with >= 32 GB RAM and >= 400 GB SSD).
#
# Usage:
#   ./lineageos/scripts/cloud-build.sh [/path/to/T561XXU0APL1.tar.md5|zip]
#
# Optional environment variables:
#   DEVICE=gtel3g                 (default: gtel3g; use gtelwifi for SM-T560)
#   LINEAGE_DIR=$HOME/lineage
#   SRC_DIR=$HOME/gtelwifi-src
#   TARGET_GTELWIFI_OVERLAY=false (set true to test DISPC hardware overlay)
#   JOBS=$(nproc)
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/../.." && pwd)
STOCK_ARCHIVE=${1:-}
DEVICE=${DEVICE:-gtel3g}
LINEAGE_DIR=${LINEAGE_DIR:-$HOME/lineage}
SRC_DIR=${SRC_DIR:-$HOME/gtelwifi-src}
KVER=${KVER:-7.3.1}
JOBS=${JOBS:-$(nproc)}
TAG=${TAG:-$(date +%Y%m%d)}

echo "=== SM-T561 ($DEVICE) LineageOS 24.0 cloud build ==="
echo "  REPO_ROOT:     $REPO_ROOT"
echo "  LINEAGE_DIR:   $LINEAGE_DIR"
echo "  SRC_DIR:       $SRC_DIR"
echo "  STOCK_ARCHIVE: ${STOCK_ARCHIVE:-<none>}"
echo "  JOBS:          $JOBS"
free -h
df -h "$HOME"

echo "=== [1/7] Installing build prerequisites ==="
sudo apt-get update
sudo apt-get install -y \
	android-sdk-libsparse-utils bc bison build-essential ccache curl flex \
	g++-multilib gcc-multilib gcc-arm-linux-gnueabihf git git-lfs gnupg \
	gperf imagemagick lib32ncurses-dev lib32readline-dev lib32z1-dev \
	libelf-dev liblz4-tool libncurses-dev libssl-dev libxml2 libxml2-utils \
	lzop patchelf pngcrush python3 repo rsync schedtool squashfs-tools \
	tmux unzip xsltproc zip zlib1g-dev

git config --global user.name >/dev/null 2>&1 || git config --global user.name "gtel3g-builder"
git config --global user.email >/dev/null 2>&1 || git config --global user.email "builder@localhost"
git lfs install >/dev/null 2>&1 || true

echo "=== [2/7] Preparing local kernel (Linux $KVER + patches 0001-0131) & device repos ==="
mkdir -p "$SRC_DIR"
TARBALL="$SRC_DIR/linux-$KVER.tar.xz"
if [ ! -f "$TARBALL" ]; then
	curl -fL -o "$TARBALL" "https://cdn.kernel.org/pub/linux/kernel/v${KVER%%.*}.x/linux-$KVER.tar.xz"
fi
KSHA512=$(sha512sum "$TARBALL" | awk '{print $1}')
"$REPO_ROOT/lineageos/scripts/mkrepos.sh" "$SRC_DIR" "$KVER" "$KSHA512"

echo "=== [3/7] Syncing LineageOS 24.0 (--depth=1) ==="
mkdir -p "$LINEAGE_DIR/.repo/local_manifests"
cd "$LINEAGE_DIR"
if [ ! -d "$LINEAGE_DIR/.repo/manifests" ]; then
	repo init -u https://github.com/LineageOS/android.git -b lineage-24.0 --git-lfs --depth=1
fi
sed "s|file:///path/to/gtelwifi-src|file://$SRC_DIR|g" \
	"$REPO_ROOT/lineageos/local_manifests/gtelwifi.xml" \
	> "$LINEAGE_DIR/.repo/local_manifests/gtelwifi.xml"

repo sync -c --no-clone-bundle --no-tags -j"$JOBS"

echo "=== [4/7] Applying LineageOS project patches (idempotent) ==="
for d in "$REPO_ROOT"/lineageos/patches/*; do
	[ -d "$d" ] || continue
	base=$(basename "$d")
	case "$base" in
		external_drm_hwcomposer) proj="external/drm_hwcomposer-upstream" ;;
		external_libdisplay-info) proj="external/libdisplay-info-upstream" ;;
		external_minigbm-upstream) proj="external/minigbm-upstream" ;;
		packages_modules_Connectivity) proj="packages/modules/Connectivity" ;;
		system_memory_libmeminfo) proj="system/memory/libmeminfo" ;;
		*) proj=$(echo "$base" | tr '_' '/') ;;
	esac
	if [ ! -d "$LINEAGE_DIR/$proj" ]; then
		echo "  [!] Skipping missing project $proj"
		continue
	fi
	marker="$LINEAGE_DIR/$proj/.gtelwifi_patches_applied"
	stamp=$(cat "$d"/*.patch | sha256sum | awk '{print $1}')
	if [ -f "$marker" ] && [ "$(cat "$marker")" = "$stamp" ]; then
		echo "  -> $proj: already patched"
		continue
	fi
	echo "  -> Patching $proj..."
	git -C "$LINEAGE_DIR/$proj" am --abort 2>/dev/null || true
	git -C "$LINEAGE_DIR/$proj" am "$d"/*.patch
	echo "$stamp" > "$marker"
done

echo "=== [5/7] Extracting proprietary blobs (VSP, camera, GPS, nvitemd) ==="
PROP_OUT="$LINEAGE_DIR/device/samsung/gtelwifi/proprietary"
if [ -n "$STOCK_ARCHIVE" ]; then
	if [ -d "$STOCK_ARCHIVE" ]; then
		"$REPO_ROOT/lineageos/scripts/extract-proprietary.sh" "$STOCK_ARCHIVE" "$PROP_OUT"
	elif [ -f "$STOCK_ARCHIVE" ]; then
		TMP_STOCK=$(mktemp -d)
		cleanup_stock() {
			sudo umount -lf "$TMP_STOCK/mnt" 2>/dev/null || true
			rm -rf "$TMP_STOCK"
		}
		trap cleanup_stock EXIT
		case "$STOCK_ARCHIVE" in
			*.zip)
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
			*)
				echo "Unsupported stock archive format: $STOCK_ARCHIVE" >&2
				exit 1
				;;
		esac
		simg2img "$TMP_STOCK/system.img" "$TMP_STOCK/system.raw"
		mkdir -p "$TMP_STOCK/mnt"
		sudo mount -o ro,loop "$TMP_STOCK/system.raw" "$TMP_STOCK/mnt"
		"$REPO_ROOT/lineageos/scripts/extract-proprietary.sh" "$TMP_STOCK/mnt" "$PROP_OUT"
		cleanup_stock
		trap - EXIT
	else
		echo "Error: stock archive '$STOCK_ARCHIVE' not found" >&2
		exit 1
	fi
else
	echo "  [!] No stock firmware passed; building without VSP/camera/GPS blobs."
fi

echo "=== [6/7] Compiling LineageOS 24.0 for $DEVICE ==="
export USE_CCACHE=1
export CCACHE_EXEC=/usr/bin/ccache
ccache -M 30G >/dev/null 2>&1 || true

DEVICE="$DEVICE" LINEAGE_DIR="$LINEAGE_DIR" \
	"$REPO_ROOT/lineageos/scripts/build.sh" -j"$JOBS"

echo "=== [7/7] Building static TWRP update-binary and flashing ZIPs ==="
arm-linux-gnueabihf-gcc -static -O2 -Wall \
	-o "$REPO_ROOT/lineageos/installer/update-binary" \
	"$REPO_ROOT/lineageos/installer/update-binary.c"

DEVICE="$DEVICE" LINEAGE_DIR="$LINEAGE_DIR" \
	"$REPO_ROOT/lineageos/scripts/mkflash.sh" "$TAG"

echo ""
echo "=== BUILD COMPLETE ==="
ls -lh "$LINEAGE_DIR/flash-$DEVICE-$TAG/"
