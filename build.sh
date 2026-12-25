#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
stage="$(mktemp -d "$PWD/build/stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
d="$stage/Alice.app/Contents"
mkdir -p "$d/MacOS" "$d/Resources"
swiftc -parse-as-library -swift-version 5 -target arm64-apple-macosx15.0 -module-cache-path "$stage/cache" -O Sources/*.swift -o "$d/MacOS/Alice"
cp Art/Alice.png Persona.txt voice.py "$d/Resources/"
mkdir -p "$d/Resources/Outfits"
for day in monday tuesday wednesday thursday friday saturday sunday morning evening night active; do
    test -s "Art/Outfits/$day.png"
    cp "Art/Outfits/$day.png" "$d/Resources/Outfits/"
done
mkdir -p "$stage/Alice.iconset"
swift -module-cache-path "$stage/cache" Tools/MakeIcon.swift Art/Alice.png "$stage/Alice.iconset"
# Native ICNS container with PNG representations; no external icon tooling needed.
/usr/bin/python3 - "$stage/Alice.iconset" "$d/Resources/Alice.icns" <<'ICON'
import pathlib,struct,sys
src=pathlib.Path(sys.argv[1])
entries=[('icp4','icon_16x16.png'),('icp5','icon_32x32.png'),('ic07','icon_128x128.png'),('ic08','icon_256x256.png'),('ic09','icon_512x512.png'),('ic10','icon_512x512@2x.png')]
chunks=[]
for kind,name in entries:
    png=(src/name).read_bytes()
    assert png[:8]==b'\x89PNG\r\n\x1a\n'
    chunks.append(kind.encode()+struct.pack('>I',len(png)+8)+png)
body=b''.join(chunks)
pathlib.Path(sys.argv[2]).write_bytes(b'icns'+struct.pack('>I',len(body)+8)+body)
ICON
cat > "$d/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Alice</string>
<key>CFBundleExecutable</key><string>Alice</string>
<key>CFBundleIdentifier</key><string>com.alice.desktop-companion</string>
<key>CFBundleVersion</key><string>271</string>
<key>CFBundleShortVersionString</key><string>2.7.1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Alice.icns</string>
<key>CFBundleDisplayName</key><string>Alice</string>
<key>LSUIElement</key><false/>
<key>NSAppleEventsUsageDescription</key><string>Control YouTube Music playback in Brave when you ask.</string>
<key>NSBluetoothAlwaysUsageDescription</key><string>Check Bluetooth status when you ask Alice to control it.</string>
<key>NSMicrophoneUsageDescription</key><string>Listen during your hands-free conversation.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Transcribe your conversation on this Mac.</string>
</dict></plist>
PLIST
codesign --force --sign - "$stage/Alice.app"
codesign --verify --strict "$stage/Alice.app"
ditto "$stage/Alice.app" Alice.app
codesign --verify --strict Alice.app
