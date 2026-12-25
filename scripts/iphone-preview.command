#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
device="$(xcrun simctl list devices available --json | /usr/bin/python3 -c '
import sys, json
phones=[d for group in json.load(sys.stdin)["devices"].values() for d in group if d["name"].startswith("iPhone")]
if not phones: sys.exit("Install an iPhone simulator runtime in Xcode first.")
phones.sort(key=lambda d: (d["state"]!="Booted",d["name"]!="iPhone 17 Pro"))
print(phones[0]["udid"])
')"
xcrun simctl bootstatus "$device" -b
if [[ -d "$(xcode-select -p)/../Applications/DeviceHub.app" ]]; then
  open "devices://device/open?id=$device"
else
  open -a Simulator --args -CurrentDeviceUDID "$device"
fi
xcodebuild -quiet -project Knots.xcodeproj -scheme Knots -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/ios CODE_SIGNING_ALLOWED=NO build
app=.build/ios/Build/Products/Debug-iphonesimulator/Knots.app
bundle="$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")"
if xcrun simctl spawn "$device" launchctl list | grep -F "UIKitApplication:$bundle[" >/dev/null; then
  echo "Knots is already running. Save your changes and close it before installing a newer build."
else
  xcrun simctl install "$device" "$app"
fi
xcrun simctl launch "$device" "$bundle"
