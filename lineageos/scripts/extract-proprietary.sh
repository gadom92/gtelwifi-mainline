#!/bin/bash
# Extract and patch Samsung proprietary blobs for SM-T560 / SM-T561 LineageOS 24.0
# from a mounted stock Android 4.4 /system directory (or from a running device via --adb).
#
# Usage:
#   ./extract-proprietary.sh /mnt/stock [OUT_DIR]
#   ./extract-proprietary.sh --adb [OUT_DIR]
#
# Default OUT_DIR:
#   ${LINEAGE_DIR:-$HOME/lineage}/device/samsung/gtelwifi/proprietary
#
# Extracted layout:
#   vsp/      libomx_{avcdec,vpxdec,m4vh263dec}_hw_sprd.so  (HW video decode, YouTube 720p)
#   camera/   {s5k4ecgx,sr200pc20m}/*.bin                   (sensor tables via camtables.py)
#   gps/      gpsd, gps.default.so, libsprd_agps_agent.so, gps.xml (patched per gnss/README)
#   gtel3g/   bin/nvitemd, lib/libstdc++.so                 (optional SM-T561 3G modem NV)
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC=${1:-}
DEFAULT_OUT="${LINEAGE_DIR:-$HOME/lineage}/device/samsung/gtelwifi/proprietary"
OUT=${2:-$DEFAULT_OUT}

if [ -z "$SRC" ] || [ "$SRC" = "-h" ] || [ "$SRC" = "--help" ]; then
	sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
	exit 0
fi

mkdir -p "$OUT"

if [ "$SRC" = "--adb" ]; then
	echo "[*] Pulling already-prepared camera & GPS blobs from connected tablet via adb..."
	mkdir -p "$OUT/camera/s5k4ecgx" "$OUT/camera/sr200pc20m" "$OUT/gps"
	adb root >/dev/null 2>&1 || true
	adb wait-for-device
	adb pull /vendor/firmware/s5k4ecgx/. "$OUT/camera/s5k4ecgx/" || echo "[!] No s5k4ecgx tables on device"
	adb pull /vendor/firmware/sr200pc20m/. "$OUT/camera/sr200pc20m/" || echo "[!] No sr200pc20m tables on device"
	adb pull /vendor/lib/gpsblobs/. "$OUT/gps/" || echo "[!] No gpsblobs on device"
	echo "[+] Done. Now run again with your mounted stock system.img for the 3 VSP video blobs:"
	echo "    $0 /mnt/stock \"$OUT\""
	exit 0
fi

# Accept either /mnt/stock (containing lib/, bin/, etc/) or /mnt/stock/system
SYS=$SRC
[ -d "$SYS/system/lib" ] && SYS="$SYS/system"
if [ ! -d "$SYS/lib" ]; then
	echo "Error: '$SRC' does not look like an Android /system directory (missing lib/)." >&2
	exit 1
fi

echo "[*] Source /system: $SYS"
echo "[*] Destination:    $OUT"

# 1. Hardware video decoder (SC7730 VSP) — enables smooth 720p H.264/VP8 in YouTube/Jellyfin
echo "[1/4] Extracting SC7730 VSP video decoder libraries..."
mkdir -p "$OUT/vsp"
vsp_ok=0
for f in libomx_avcdec_hw_sprd.so libomx_vpxdec_hw_sprd.so libomx_m4vh263dec_hw_sprd.so; do
	if [ -f "$SYS/lib/$f" ]; then
		cp -f "$SYS/lib/$f" "$OUT/vsp/$f"
		chmod 0644 "$OUT/vsp/$f"
		vsp_ok=$((vsp_ok + 1))
	else
		echo "  [!] Missing $SYS/lib/$f"
	fi
done
echo "  -> $vsp_ok/3 VSP libraries copied (codec2/product.mk auto-enables VSP when all 3 exist)"

# 2. Camera sensor register tables (S5K4ECGX rear + SR200PC20M front)
echo "[2/4] Extracting camera sensor register tables..."
if [ -f "$SYS/lib/hw/camera.sc8830.so" ]; then
	mkdir -p "$OUT/camera"
	if python3 "$REPO_ROOT/tools/camtables.py" --firmware "$SYS/lib/hw/camera.sc8830.so" "$OUT/camera"; then
		echo "  -> Camera firmware tables extracted to $OUT/camera"
	else
		echo "  [!] camtables.py failed (offsets match KTU84P.T560XXU0APL1; try T560 stock or --adb mode)" >&2
	fi
else
	echo "  [!] Missing $SYS/lib/hw/camera.sc8830.so (skipping camera tables)"
fi

# 3. GPS (Broadcom glgps + patchelf DT_NEEDED edits per gnss/README)
echo "[3/4] Extracting and patching GPS blobs..."
if [ -f "$SYS/bin/gpsd" ] && [ -f "$SYS/lib/hw/gps.default.so" ] && [ -f "$SYS/lib/libsprd_agps_agent.so" ]; then
	if ! command -v patchelf >/dev/null 2>&1; then
		echo "  [!] 'patchelf' not installed. Install with: sudo apt-get install -y patchelf" >&2
		exit 1
	fi
	mkdir -p "$OUT/gps"
	cp -f "$SYS/bin/gpsd" "$OUT/gps/gpsd"
	cp -f "$SYS/lib/hw/gps.default.so" "$OUT/gps/gps.default.so"
	cp -f "$SYS/lib/libsprd_agps_agent.so" "$OUT/gps/libsprd_agps_agent.so"
	chmod 0755 "$OUT/gps/gpsd"
	chmod 0644 "$OUT/gps/gps.default.so" "$OUT/gps/libsprd_agps_agent.so"

	# DT_NEEDED fixes documented in lineageos/device/samsung/gtelwifi/gnss/README
	patchelf \
		--replace-needed libgui.so libgpsd_shim.so \
		--remove-needed libstlport.so \
		--remove-needed libicuuc.so \
		--set-rpath '$ORIGIN' \
		"$OUT/gps/gpsd"
	patchelf \
		--replace-needed libstlport.so libgpsd_shim.so \
		--replace-needed libstdc++.so libc++.so \
		"$OUT/gps/gps.default.so"

	if [ -f "$SYS/etc/gps.xml" ]; then
		python3 - "$SYS/etc/gps.xml" "$OUT/gps/gps.xml" <<'PY'
import re, sys

src, dst = sys.argv[1], sys.argv[2]
text = open(src, "r", encoding="utf-8", errors="replace").read()

replacements = {
    "PortName": "/dev/ttyS3",
    "GpioNStdbyPath": "/sys/devices/platform/gps-power/state",
    "LbsEnable": "false",
    "HttpSyncLto": "false",
    "NvStorageDir": "/data/system/gps/",
    "LtoDir": "/data/system/gps/",
    "LogDirectory": "/data/system/gps/",
}
for attr, val in replacements.items():
    text = re.sub(rf'({attr}\s*=\s*")[^"]*(")', rf'\g<1>{val}\2', text)

open(dst, "w", encoding="utf-8").write(text)
PY
		chmod 0644 "$OUT/gps/gps.xml"
		echo "  -> GPS blobs patched and gps.xml updated in $OUT/gps"
	else
		echo "  [!] Missing $SYS/etc/gps.xml (blobs patched, copy gps.xml manually)"
	fi
else
	echo "  [!] Stock GPS files not found in $SYS (skipping GPS)"
fi

# 4. Optional SM-T561 3G modem NV daemon (nvitemd)
echo "[4/4] Checking optional SM-T561 3G nvitemd blobs..."
if [ -f "$SYS/bin/nvitemd" ]; then
	mkdir -p "$OUT/gtel3g/bin" "$OUT/gtel3g/lib"
	cp -f "$SYS/bin/nvitemd" "$OUT/gtel3g/bin/nvitemd"
	chmod 0755 "$OUT/gtel3g/bin/nvitemd"
	if [ -f "$SYS/lib/libstdc++.so" ]; then
		cp -f "$SYS/lib/libstdc++.so" "$OUT/gtel3g/lib/libstdc++.so"
		chmod 0644 "$OUT/gtel3g/lib/libstdc++.so"
	fi
	echo "  -> SM-T561 nvitemd copied to $OUT/gtel3g"
else
	echo "  -> nvitemd not present in $SYS (optional; only needed for SM-T561 3G SIM)"
fi

echo ""
echo "[+] Extraction complete. Summary:"
find "$OUT" -maxdepth 3 -type f | sort
