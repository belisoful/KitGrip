#!/bin/bash
#
# Builds KitGrip for release, with an ad hoc signature that names nobody.
# The result is build/release/KitGrip-<version>.zip.
#
# IDENTITY names a certificate in your keychain to sign with instead. That build is for your own Macs:
# its signature carries your name, so the script makes no zip of it to upload.

set -euo pipefail
cd "$(dirname "$0")/.."

identity="${IDENTITY:--}"
output=build/release
app="$output/KitGrip.app"

xcodebuild build -quiet \
	-project KitGrip.xcodeproj \
	-scheme KitGrip \
	-configuration Release \
	-destination 'generic/platform=macOS' \
	-derivedDataPath build/DerivedData

rm -rf "$output"
mkdir -p "$output"
ditto build/DerivedData/Build/Products/Release/KitGrip.app "$app"

# The debugging symbols name folders on this Mac.
strip -S -x "$app/Contents/MacOS/KitGrip" "$app/Contents/Helpers/kitgrip" 2> /dev/null

# The app's signature covers the command, so the command comes first.
codesign --force --options runtime --sign "$identity" \
	--identifier com.belisoful.KitGrip.command "$app/Contents/Helpers/kitgrip"
codesign --force --options runtime --sign "$identity" "$app"
codesign --verify --strict --deep "$app"

if [[ "$identity" != - ]]; then
	echo "$app is signed as $identity. Do not upload it."
	exit
fi

if grep -rqF "$HOME" "$app"; then
	echo "The app contains the path of your home folder. Do not upload it." >&2
	exit 1
fi
zip="$output/KitGrip-$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist").zip"
ditto -c -k --norsrc --keepParent "$app" "$zip"
shasum -a 256 "$zip"
