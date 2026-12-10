#!/bin/bash
# Enable both SM-T561/SM-T560 cameras (S5K4ECGX 5 MP AF + SR200PC20M 2 MP) in
# Debian 13 (trixie, armhf) GNOME Camera (Snapshot) / PipeWire / libcamera.
#
# Run directly on the tablet as your regular user (NOT root):
#   curl -fsSL https://raw.githubusercontent.com/gadom92/gtelwifi-mainline/gtel3g-optimize/debian/fix-camera-debian.sh -o /tmp/fix-camera.sh
#   bash /tmp/fix-camera.sh
#
# What it builds (~3-5 min on the tablet) and installs:
#   1. Patched libcamera 0.4 (simple pipeline + sc7730-dcam) into /usr/local/lib/arm-linux-gnueabihf/
#   2. Patched PipeWire module-client-node (allows empty PropInfo for YUV ISP sensors)
set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then
	echo "Run this script as your regular user (e.g. 'tab'), not as root." >&2
	exit 1
fi

sudo -v

WORK=$(mktemp -d /tmp/gtel3g-cam-fix.XXXXXX)
cleanup() {
	rm -rf "$WORK"
}
trap cleanup EXIT

echo "=== [1/4] Enabling deb-src and installing minimal build tools ==="
if [ ! -f /etc/apt/sources.list.d/trixie-src.list ]; then
	echo "deb-src http://deb.debian.org/debian trixie main" | sudo tee /etc/apt/sources.list.d/trixie-src.list >/dev/null
fi
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
	build-essential dpkg-dev meson ninja-build pkg-config patchelf patch \
	libyaml-dev libudev-dev libgnutls28-dev libdbus-1-dev libglib2.0-dev \
	python3-yaml python3-jinja2 python3-ply

if [ -e /usr/local/lib/arm-linux-gnueabihf/libcamera.so.0.4 ] && cam --list 2>/dev/null | grep -q 'sc7730\|s5k4\|sr200\|/base/'; then
	echo "=== [2/4] Patched libcamera already installed and detecting cameras, skipping rebuild ==="
else
	echo "=== [2/4] Patching & building libcamera (simple pipeline + sc7730-dcam) ==="
	mkdir -p "$WORK/libcamera"
	cd "$WORK/libcamera"
	apt-get source libcamera
	LC_DIR=$(find "$WORK/libcamera" -maxdepth 1 -mindepth 1 -type d -name 'libcamera-*' | head -n 1)
	cd "$LC_DIR"

	python3 - <<'PYEOF'
import pathlib, re, sys

p = pathlib.Path("src/libcamera/pipeline/simple/simple.cpp")
text = p.read_text()
if '"sc7730-dcam"' in text:
    print("  -> sc7730-dcam already present in simple.cpp")
    sys.exit(0)

m = re.search(r'^([ \t]*\{[ \t]*"sun6i-csi"[^\n]*\n)', text, re.M)
if not m:
    print("ERROR: Could not find sun6i-csi entry in simple.cpp", file=sys.stderr)
    sys.exit(1)

new_line = m.group(1).replace('"sun6i-csi"', '"sc7730-dcam"')
text = text[:m.start()] + new_line + text[m.start():]
p.write_text(text)
print("  -> Added:", new_line.strip())
PYEOF

	meson setup build \
		-Dprefix=/usr \
		-Dlibdir=lib/arm-linux-gnueabihf \
		-Dbuildtype=release \
		-Dwerror=false \
		-Dpipelines=simple \
		-Dipas= \
		-Dcam=disabled \
		-Dqcam=disabled \
		-Dlc-compliance=disabled \
		-Dpycamera=disabled \
		-Dgstreamer=disabled \
		-Ddocumentation=disabled \
		-Dtracing=disabled \
		-Dtest=false

	ninja -C build -j2
	DESTDIR="$WORK/stage-libcamera" meson install -C build --no-rebuild

	sudo mkdir -p /usr/local/lib/arm-linux-gnueabihf
	sudo cp -a "$WORK/stage-libcamera/usr/lib/arm-linux-gnueabihf"/libcamera*.so* /usr/local/lib/arm-linux-gnueabihf/
	sudo ldconfig
fi

echo "=== Testing libcamera detection ==="
cam --list || true

echo "=== [3/4] Patching & building PipeWire module-client-node ==="
mkdir -p "$WORK/pipewire"
cd "$WORK/pipewire"
apt-get source pipewire
PW_DIR=$(find "$WORK/pipewire" -maxdepth 1 -mindepth 1 -type d -name 'pipewire-*' | head -n 1)
cd "$PW_DIR"

cat > "$WORK/pw-client-node.patch" <<'PATCHEOF'
--- a/src/modules/module-client-node/client-node.c
+++ b/src/modules/module-client-node/client-node.c
@@ -61,6 +61,8 @@ struct mix {
 struct params {
 	uint32_t n_params;
 	struct spa_pod **params;
+	uint32_t n_info;
+	struct spa_param_info info[MAX_PARAMS];
 };
 
 struct port {
@@ -180,6 +182,26 @@ static int update_params(struct params *p, uint32_t n_params, const struct spa_p
 	return 0;
 }
 
+static void update_param_info(struct params *p, uint32_t n_info,
+		const struct spa_param_info *info)
+{
+	p->n_info = SPA_MIN(n_info, SPA_N_ELEMENTS(p->info));
+	if (p->n_info > 0)
+		memcpy(p->info, info, p->n_info * sizeof(p->info[0]));
+}
+
+/* A param that is announced as readable can still have no values, like
+ * the PropInfo of a node without controls. Enumerating it is not an error. */
+static bool param_is_readable(const struct params *p, uint32_t id)
+{
+	uint32_t i;
+	for (i = 0; i < p->n_info; i++) {
+		if (p->info[i].id == id)
+			return SPA_FLAG_IS_SET(p->info[i].flags, SPA_PARAM_INFO_READ);
+	}
+	return false;
+}
+
 static int
 do_port_use_buffers(struct impl *impl,
 		    enum spa_direction direction,
@@ -367,6 +389,8 @@ static int impl_node_enum_params(void *object, int seq,
 		if (count == num)
 			break;
 	}
+	if (!found && param_is_readable(&impl->params, id))
+		return 0;
 	return found ? 0 : -ENOENT;
 }
 
@@ -528,7 +552,11 @@ do_update_port(struct impl *impl,
 			}
 			port->info.n_params = 0;
 			port->info.params = NULL;
+			if (info->change_mask & SPA_PORT_CHANGE_MASK_PARAMS)
+				update_param_info(&port->params, info->n_params, info->params);
 			spa_node_emit_port_info(&impl->hooks, port->direction, port->id, info);
+		} else {
+			update_param_info(&port->params, 0, NULL);
 		}
 	}
 }
@@ -641,6 +669,8 @@ node_port_enum_params(struct impl *impl, int seq,
 		if (count == num)
 			break;
 	}
+	if (!found && param_is_readable(&port->params, id))
+		return 0;
 	return found ? 0 : -ENOENT;
 }
 
@@ -994,6 +1024,8 @@ client_node_update(void *data,
 		update_params(&impl->params, n_params, params);
 	}
 	if (change_mask & PW_CLIENT_NODE_UPDATE_INFO) {
+		if (info != NULL && (info->change_mask & SPA_NODE_CHANGE_MASK_PARAMS))
+			update_param_info(&impl->params, info->n_params, info->params);
 		spa_node_emit_info(&impl->hooks, info);
 	}
 	pw_log_debug("%p: got node update", impl);
PATCHEOF

patch -p1 --fuzz=3 < "$WORK/pw-client-node.patch"

meson setup build \
	-Dprefix=/usr \
	-Dlibdir=lib/arm-linux-gnueabihf \
	-Dbuildtype=release \
	-Dauto_features=disabled \
	-Dflatpak=disabled \
	-Dsession-managers=[]

ninja -C build -j2 src/modules/libpipewire-module-client-node.so
patchelf --remove-rpath build/src/modules/libpipewire-module-client-node.so

MOD_TARGET=/usr/lib/arm-linux-gnueabihf/pipewire-0.3/libpipewire-module-client-node.so
if ! dpkg-divert --list "$MOD_TARGET" | grep -q "$MOD_TARGET"; then
	sudo dpkg-divert --add --rename --divert "${MOD_TARGET}.orig" "$MOD_TARGET"
fi
sudo install -m 0644 build/src/modules/libpipewire-module-client-node.so "$MOD_TARGET"
sudo apt-mark hold libcamera0.4 libpipewire-0.3-modules

echo "=== [4/4] Restarting PipeWire & WirePlumber ==="
systemctl --user restart pipewire pipewire-pulse wireplumber || true
sleep 2

echo "=== DONE! Cameras visible to libcamera: ==="
cam --list || true
echo "=== PipeWire video sources: ==="
wpctl status 2>/dev/null | sed -n '/^Video/,/^Settings/p' || true
