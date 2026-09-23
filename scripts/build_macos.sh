#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/native/Laya"
CLANG_MODULE_CACHE_PATH="$ROOT/native/Laya/.build/ModuleCache" swift build -c release --disable-sandbox
APP="$ROOT/dist/Laya.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
ICONSET="$ROOT/dist/Laya.iconset"
mkdir -p "$ICONSET"
swift "$ROOT/scripts/make_icon.swift" "$ROOT/dist/icon-1024.png"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ROOT/dist/icon-1024.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$ROOT/dist/icon-1024.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/Laya.icns"
cp .build/release/Laya "$APP/Contents/MacOS/Laya"
/usr/bin/python3 - "$ROOT" "$APP" <<'PY'
import plistlib,sys
from pathlib import Path
root,app=sys.argv[1:]
info=dict(
    CFBundleName='Laya',
    CFBundleIconFile='Laya',
    CFBundleDisplayName='Laya',
    CFBundleIdentifier='com.laya.mac',
    CFBundleVersion='1',
    CFBundleShortVersionString='0.1.0',
    CFBundleExecutable='Laya',
    CFBundlePackageType='APPL',
    LSMinimumSystemVersion='14.0',
    NSHighResolutionCapable=True,
    NSPrincipalClass='NSApplication',
    LayaProjectPath=root,
    CFBundleURLTypes=[
        dict(
            CFBundleURLName='com.laya.url',
            CFBundleURLSchemes=['laya'],
        ),
    ],
    NSServices=[
        dict(
            NSMenuItem=dict(
                default='Triage with Laya',
            ),
            NSMessage='triageService',
            NSPortName='Laya',
            NSReturnTypes=[],
            NSSendTypes=['NSPasteboardTypeString', 'NSStringPboardType'],
        ),
    ],
)
Path(app,'Contents','Info.plist').write_bytes(plistlib.dumps(info))
PY
codesign --force --deep --sign - "$APP"
echo "Built $APP"
