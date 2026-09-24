#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT/native/Axon"
CLANG_MODULE_CACHE_PATH="$ROOT/native/Axon/.build/ModuleCache" swift build -c release --disable-sandbox
GIT_HASH=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo "dev")
APP="$ROOT/dist/AXON.app"
ICONSET="$ROOT/dist/AXON.iconset"
rm -rf "$APP" "$ROOT/dist/Axon.app" "$ICONSET"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mkdir -p "$ICONSET"
swift "$ROOT/scripts/make_icon.swift" "$ROOT/dist/icon-1024.png"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$ROOT/dist/icon-1024.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$ROOT/dist/icon-1024.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AXON.icns"
cp .build/release/AXON "$APP/Contents/MacOS/AXON"
/usr/bin/python3 - "$ROOT" "$APP" "$GIT_HASH" <<'PY'
import plistlib,sys
from pathlib import Path
root,app,git_hash=sys.argv[1:]
info=dict(
    CFBundleName='AXON',
    CFBundleIconFile='AXON',
    CFBundleDisplayName='AXON',
    CFBundleIdentifier='com.axon.mac',
    CFBundleVersion=git_hash,
    CFBundleShortVersionString='0.1.0',
    CFBundleExecutable='AXON',
    CFBundlePackageType='APPL',
    LSMinimumSystemVersion='14.0',
    NSHighResolutionCapable=True,
    NSPrincipalClass='NSApplication',
    AxonProjectPath=root,
    LayaProjectPath=root,
    CFBundleURLTypes=[
        dict(
            CFBundleURLName='com.axon.url',
            CFBundleURLSchemes=['axon', 'laya'],
        ),
    ],
    NSServices=[
        dict(
            NSMenuItem=dict(
                default='Triage with AXON',
            ),
            NSMessage='triageService',
            NSPortName='Axon',
            NSReturnTypes=[],
            NSSendTypes=['NSPasteboardTypeString', 'NSStringPboardType'],
        ),
    ],
)
Path(app,'Contents','Info.plist').write_bytes(plistlib.dumps(info))
PY
codesign --force --deep --sign - "$APP"
BUILD_TIME=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
echo "Built $APP at $BUILD_TIME (build $GIT_HASH)"

