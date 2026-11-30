#!/bin/bash
# =============================================================================
# [MAC RELEASE]: builds Room Config Builder.app for macOS and packages it as a DMG.
#
#   tool/macos_release.sh            signed with Developer ID and notarized -
#                                    opens on any Mac without warnings
#   tool/macos_release.sh --local    no Developer ID / notarization: for this
#                                    Mac only (others get "can't be opened")
#
# Signing and notarization use the App Store Connect API key the iOS uploads
# use (~/.appstoreconnect/private_keys/AuthKey_<id>.p8). Xcode signs with the
# team's Developer ID Application certificate, made on the first run with
# -allowProvisioningUpdates when the key's role allows it (Admin), or made
# once by an Account Holder/Admin in Xcode > Settings > Accounts.
#
# Output: build/macos/dist/Room-Config-Builder-<version>.dmg
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

KEY_ID="${ASC_KEY_ID:-3QB6YC2FVM}"
ISSUER_ID="${ASC_ISSUER_ID:-7bc8d2e1-7ff3-4bbd-9865-f368acfd8921}"
KEY_PATH="${ASC_KEY_PATH:-$HOME/.appstoreconnect/private_keys/AuthKey_${KEY_ID}.p8}"

LOCAL=0
[[ "${1:-}" == "--local" ]] && LOCAL=1

VERSION=$(grep -m1 '^version:' pubspec.yaml | sed 's/version: *//; s/+.*//')
APP_NAME="Room Config Builder"
DIST=build/macos/dist
ARCHIVE=build/macos/Runner.xcarchive
rm -rf "$DIST" "$ARCHIVE"
mkdir -p "$DIST"

DEFINES=()
[[ -f secrets.json ]] && DEFINES=(--dart-define-from-file=secrets.json)

echo "==> flutter build macos --release ($VERSION)"
flutter build macos --release ${DEFINES[@]+"${DEFINES[@]}"}

if [[ $LOCAL == 1 ]]; then
  cp -R "build/macos/Build/Products/Release/$APP_NAME.app" "$DIST/"
else
  [[ -f "$KEY_PATH" ]] || { echo "API key not found: $KEY_PATH" >&2; exit 1; }
  AUTH=(-allowProvisioningUpdates
        -authenticationKeyPath "$KEY_PATH"
        -authenticationKeyID "$KEY_ID"
        -authenticationKeyIssuerID "$ISSUER_ID")

  echo "==> archive"
  xcodebuild -workspace macos/Runner.xcworkspace -scheme Runner \
    -configuration Release -archivePath "$ARCHIVE" archive \
    "${AUTH[@]}" -quiet

  echo "==> export (Developer ID)"
  xcodebuild -exportArchive -archivePath "$ARCHIVE" \
    -exportOptionsPlist macos/ExportOptions.plist -exportPath "$DIST" \
    "${AUTH[@]}"

  echo "==> notarize the app"
  ditto -c -k --keepParent "$DIST/$APP_NAME.app" "$DIST/notarize.zip"
  xcrun notarytool submit "$DIST/notarize.zip" --wait \
    --key "$KEY_PATH" --key-id "$KEY_ID" --issuer "$ISSUER_ID"
  xcrun stapler staple "$DIST/$APP_NAME.app"
  rm -f "$DIST/notarize.zip"
fi

echo "==> DMG"
STAGE="$DIST/dmg"
mkdir -p "$STAGE"
cp -R "$DIST/$APP_NAME.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
DMG="$DIST/Room-Config-Builder-$VERSION.dmg"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGE" \
  -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"

if [[ $LOCAL == 0 ]]; then
  # The DMG needs its own Developer ID signature: notarizing and stapling an
  # unsigned DMG works, but Gatekeeper then rejects it ("no usable signature").
  echo "==> sign the DMG"
  codesign --sign "${SIGN_IDENTITY:-Developer ID Application}" \
    --timestamp "$DMG"
  echo "==> notarize the DMG"
  xcrun notarytool submit "$DMG" --wait \
    --key "$KEY_PATH" --key-id "$KEY_ID" --issuer "$ISSUER_ID"
  xcrun stapler staple "$DMG"
  spctl -a -t open --context context:primary-signature -v "$DMG"
fi

echo "Done: $DMG"
