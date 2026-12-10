#!/bin/bash
# Install the curated touch-friendly GTK 3 App Store (gtel3g-apps) for
# Samsung Galaxy Tab E 9.6 on Debian 13 (trixie, armhf) + Phosh.
set -euo pipefail

REF=${1:-gtel3g-optimize}
BASE_URL="https://raw.githubusercontent.com/gadom92/gtelwifi-mainline/${REF}/debian"

sudo apt-get install -y --no-install-recommends python3-gi gir1.2-gtk-3.0 pkexec

curl -fsSL "${BASE_URL}/gtel3g-apps" -o /tmp/gtel3g-apps
sudo install -m 0755 /tmp/gtel3g-apps /usr/local/bin/gtel3g-apps
rm -f /tmp/gtel3g-apps

sudo mkdir -p /usr/local/share/applications
sudo tee /usr/local/share/applications/gtel3g-apps.desktop >/dev/null <<'EOF'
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

sudo update-desktop-database /usr/local/share/applications 2>/dev/null || true

echo "=== GOTOWE! Otworz 'Aplikacje Tab E' z menu Phosh (albo wpisz: gtel3g-apps) ==="
