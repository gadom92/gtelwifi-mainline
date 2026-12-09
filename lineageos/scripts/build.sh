#!/bin/bash
# Build helper: environment, lunch, then m with the given targets.
# Usage (WSL2 / Linux):
#   DEVICE=gtel3g LINEAGE_DIR=~/lineage ./build.sh bacon
#   DEVICE=gtelwifi LINEAGE_DIR=~/lineage ./build.sh nothing
set -euo pipefail
LINEAGE_DIR=${LINEAGE_DIR:-$PWD}
DEVICE=${DEVICE:-gtel3g}
ulimit -n 65536
cd "$LINEAGE_DIR"
source build/envsetup.sh
lunch "lineage_${DEVICE}-cp2a-userdebug"
m "$@"
