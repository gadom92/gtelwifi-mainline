#!/bin/bash
# Flash bundle and TWRP zips from a finished build.
# Usage:
#   DEVICE=gtel3g LINEAGE_DIR=~/lineage ./mkflash.sh <tag>   e.g. 20261209
set -euo pipefail
T=${1:?usage: mkflash.sh <tag>}
DEVICE=${DEVICE:-gtel3g}
LINEAGE_DIR=${LINEAGE_DIR:-$PWD}
REPO_ROOT=$(cd "$(dirname "$0")/../.." && pwd)
INSTALLER_DIR=${INSTALLER_DIR:-$REPO_ROOT/lineageos/installer}
cd "$LINEAGE_DIR"
P=out/target/product/$DEVICE; B=out/host/linux-x86/bin; export PATH=$PWD/$B:$PATH
# super_split.info: misc_info.txt plus the image paths
{ cat "$P/misc_info.txt"; for p in system system_ext product vendor; do echo "${p}_image=$P/$p.img"; done; } > "$P/super_split.info"
rm -rf "$P/super_split"; mkdir -p "$P/super_split"; build_super_image "$P/super_split.info" "$P/super_split" >/dev/null 2>&1
simg2img "$P/super_split/super_SYSTEM.img" "$P/super_split/super_SYSTEM.raw"
F=flash-$DEVICE-$T; mkdir -p "$F"; cp "$P/boot.img" "$F/"; gzip -1 -c "$P/super_split/super_SYSTEM.raw" > "$F/super_SYSTEM.raw.gz"
{ (cd "$F" && sha256sum boot.img); (cd "$P/super_split" && sha256sum super_SYSTEM.raw); } > "$F/SHA256SUMS"
cat "$F/SHA256SUMS"
# empty ext4 for HIDDEN (/metadata) in the install zip; the installer puts
# the encryption choice (gtelwifi/noencrypt) on it
MKE2FS=$PWD/$B/mke2fs python3 "$INSTALLER_DIR/mkmetadata.py" "$P/metadata.img" >/dev/null
UB=$INSTALLER_DIR/update-binary
[ -x "$UB" ] || UB=$PWD/update-binary
python3 "$INSTALLER_DIR/mkzip.py" "$UB" "$F/boot.img" "$P/super_split/super_SYSTEM.img" "$F" "lineage-24.0-$T-$DEVICE" "$P/metadata.img" > "$F/twrp.sha256"
cat "$F/twrp.sha256"
