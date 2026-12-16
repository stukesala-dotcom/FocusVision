#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift Icon.swift
iconutil -c icns Focus.iconset
swiftc -O -target arm64-apple-macos14 helper.swift -o Review
./Review selftest
n=专注守护
mode=share
 b="$n.app/Contents"
 mkdir -p "$b/MacOS" "$b/Resources"
 cp Focus.icns "$b/Resources/"
 python3 - "$b" "$n" "$mode" <<'PY'
import plistlib,sys
p,n,m=sys.argv[1:]
plistlib.dump(dict(CFBundleIdentifier='app.focusvision.'+m,CFBundleVersion='2',CFBundleShortVersionString='2.0',CFBundleName=n,CFBundleDisplayName=n,CFBundleExecutable='Focus',CFBundleIconFile='Focus.icns',CFBundlePackageType='APPL',LSMinimumSystemVersion='14.0',NSAppleEventsUsageDescription='开启关机选项且两次明确命中后请求正常关机。',NSScreenCaptureUsageDescription='在授权的审核期间每 2 分钟发送主屏截图到 OpenAI。',NSAppTransportSecurity=dict(NSAllowsLocalNetworking=True)),open(p+'/Info.plist','wb'))
PY
 swiftc -parse-as-library -swift-version 5 -target arm64-apple-macos14 -O App.swift -o "$b/MacOS/Focus"
 cp Review "$b/MacOS/"; codesign -fs - "$b/MacOS/Review"
 codesign -fs - "$n.app"
 codesign --verify --deep --strict "$n.app"
