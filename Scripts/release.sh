#!/bin/bash
#
# Builds KitGrip, signs it for distribution, and has Apple notarize it.
# The result is build/release/KitGrip-<version>.zip, which opens on any Mac.
#
# It needs a "Developer ID Application" certificate in the keychain, and a notarization login saved with:
#   xcrun notarytool store-credentials KitGrip
#
# IDENTITY names another certificate, and PROFILE another saved login.
# IDENTITY=- makes an unsigned build to test this script. macOS refuses it on other Macs.

set -euo pipefail
cd "$(dirname "$0")/.."

identity="${IDENTITY:-Developer ID Application}"
profile="${PROFILE:-KitGrip}"
output=build/release
app="$output/KitGrip.app"

if [[ "$identity" != - ]] && ! security find-identity -v -p codesigning | grep -qF "$identity"; then
	echo "There is no \"$identity\" certificate in the keychain." >&2
	echo "Create one in Xcode: Settings > Accounts > Manage Certificates." >&2
	exit 1
fi

xcodebuild build -quiet \
	-project KitGrip.xcodeproj \
	-scheme KitGrip \
	-configuration Release \
	-destination 'generic/platform=macOS' \
	-derivedDataPath build/DerivedData

rm -rf "$output"
mkdir -p "$output"
ditto build/DerivedData/Build/Products/Release/KitGrip.app "$app"

sign() {
	if [[ "$identity" == - ]]; then
		codesign --force --options runtime --sign - "$@"
	else
		codesign --force --options runtime --timestamp --sign "$identity" "$@"
	fi
}
# The app's signature covers the command, so the command comes first.
sign --identifier com.belisoful.KitGrip.command "$app/Contents/Helpers/kitgrip"
sign "$app"
codesign --verify --strict --deep "$app"

zip="$output/KitGrip-$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist").zip"
if [[ "$identity" != - ]]; then
	ditto -c -k --keepParent "$app" "$zip"
	xcrun notarytool submit "$zip" --keychain-profile "$profile" --wait
	xcrun stapler staple "$app"
	spctl --assess --type execute --verbose "$app"
	rm "$zip"
fi
ditto -c -k --keepParent "$app" "$zip"
echo "$zip"
