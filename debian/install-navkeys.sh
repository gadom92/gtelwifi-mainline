#!/bin/bash
# Install and enable the SM-T561/SM-T560 physical navigation keys service
# (Home, Back, Recents) for Phosh on Debian 13 (trixie, armhf).
set -euo pipefail

REF=${1:-gtel3g-optimize}
BASE_URL="https://raw.githubusercontent.com/gadom92/gtelwifi-mainline/${REF}/debian"

curl -fsSL "${BASE_URL}/gtel3g-navkeys" -o /tmp/gtel3g-navkeys
sudo install -m 0755 /tmp/gtel3g-navkeys /usr/local/sbin/gtel3g-navkeys
rm -f /tmp/gtel3g-navkeys

sudo tee /etc/systemd/system/gtel3g-navkeys.service >/dev/null <<'EOF'
[Unit]
Description=Samsung Galaxy Tab E hardware navigation keys mapper for Phosh
After=systemd-udevd.service

[Service]
Type=simple
ExecStart=/usr/local/sbin/gtel3g-navkeys
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now gtel3g-navkeys.service
sudo systemctl --no-pager -l status gtel3g-navkeys.service | tail -n 15
