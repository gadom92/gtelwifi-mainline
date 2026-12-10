#!/bin/bash
# Install the lightweight Mali-400 GLES 2.0 touch camera app (gtel3g-camera)
# and its Phosh launcher icon on Debian 13 (trixie, armhf).
set -euo pipefail

REF=${1:-gtel3g-optimize}
BASE_URL="https://raw.githubusercontent.com/gadom92/gtelwifi-mainline/${REF}/debian"

echo "=== Installing GTK 3 + GStreamer GLES2 dependencies ==="
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
	python3-gi python3-gi-cairo gir1.2-gtk-3.0 gir1.2-gstreamer-1.0 \
	gstreamer1.0-gtk3 gstreamer1.0-gl gstreamer1.0-plugins-good gstreamer1.0-pipewire

echo "=== Installing /usr/local/bin/gtel3g-camera ==="
curl -fsSL "${BASE_URL}/gtel3g-camera" -o /tmp/gtel3g-camera
sudo install -m 0755 /tmp/gtel3g-camera /usr/local/bin/gtel3g-camera
rm -f /tmp/gtel3g-camera

echo "=== Creating Phosh desktop launcher ==="
sudo mkdir -p /usr/local/share/applications
sudo tee /usr/local/share/applications/gtel3g-camera.desktop >/dev/null <<'EOF'
[Desktop Entry]
Name=Aparat (GLES2)
Comment=Szybki aparat z akceleracja Mali-400 GLES 2.0 i autoobrotem
Exec=/usr/local/bin/gtel3g-camera
Icon=camera-photo
Terminal=false
Type=Application
Categories=AudioVideo;Video;Photography;
StartupNotify=true
EOF

sudo update-desktop-database /usr/local/share/applications 2>/dev/null || true

echo "=== DONE! Launch 'Aparat (GLES2)' from the Phosh app grid (or run: gtel3g-camera) ==="
