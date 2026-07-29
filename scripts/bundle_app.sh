#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BIN="$ROOT/.build/P-SFLS"
APP="$ROOT/dist/P-SFLS.app"

if [ ! -x "$BIN" ]; then
    echo "Binary not found at $BIN. Run 'make gui' first." >&2
    exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/examples"

cp "$BIN" "$APP/Contents/MacOS/P-SFLS"
cp "$ROOT/data/stator_24s20p.json" "$APP/Contents/Resources/stator_24s20p.json"
cp "$ROOT/examples/"*.json "$APP/Contents/Resources/examples/"

# Generate a native macOS AppIcon.icns (stator ring + laser crosshair) directly from PNG chunks.
ICON_ENTRY=""
if command -v python3 >/dev/null 2>&1; then
    python3 - "$APP/Contents/Resources/AppIcon.icns" <<'PY'
import math, struct, sys, zlib
from pathlib import Path

def make_png(size: int) -> bytes:
    w = h = size
    cx = cy = size * 0.5
    r_bg = size * 0.44
    r_od = size * 0.34
    r_id = size * 0.21
    rows = bytearray()
    for y in range(h):
        rows.append(0)
        dy = y + 0.5 - cy
        for x in range(w):
            dx = x + 0.5 - cx
            dist = math.hypot(dx, dy)
            ax, ay = abs(dx), abs(dy)
            corner = size * 0.11
            lim = r_bg - corner
            out = math.hypot(max(ax - lim, 0.0), max(ay - lim, 0.0)) - corner
            if out > 0.5:
                rows.extend((0, 0, 0, 0))
                continue
            r, g, b, a = 24, 28, 36, 255
            ang = math.atan2(dy, dx)
            slot_wave = math.cos(12.0 * ang)
            in_ring = (r_id <= dist <= r_od) and not (dist < r_id + size * 0.055 and slot_wave > 0.35)
            if in_ring:
                r, g, b = 78, 146, 228
            if abs(dx) < size * 0.012 and dist < r_od * 1.15:
                r, g, b = 235, 110, 48
            if abs(dy) < size * 0.012 and dist < r_od * 1.15:
                r, g, b = 235, 110, 48
            if dist < size * 0.045:
                r, g, b = 255, 195, 92
            rows.extend((r, g, b, a))

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(rows), 6)) + chunk(b"IEND", b"")

# Standard macOS PNG-backed ICNS type codes
entries = [(b"ic11", 32), (b"ic12", 64), (b"ic07", 128), (b"ic08", 256), (b"ic09", 512)]
body = bytearray()
for code, sz in entries:
    png = make_png(sz)
    body.extend(code)
    body.extend(struct.pack(">I", 8 + len(png)))
    body.extend(png)

icns = b"icns" + struct.pack(">I", 8 + len(body)) + bytes(body)
Path(sys.argv[1]).write_bytes(icns)
PY
    if [ -s "$APP/Contents/Resources/AppIcon.icns" ]; then
        ICON_ENTRY="    <key>CFBundleIconFile</key>
    <string>AppIcon</string>"
    fi
fi

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>P-SFLS</string>
    <key>CFBundleExecutable</key>
    <string>P-SFLS</string>
    <key>CFBundleIdentifier</key>
    <string>com.pgsharma.p-sfls</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>P-SFLS</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
$ICON_ENTRY
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

if command -v codesign >/dev/null 2>&1; then
    codesign --force --deep --sign - "$APP" 2>/dev/null || true
fi

echo "Built $APP"
