#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${VERSION:-0.1.0}"
"$ROOT_DIR/scripts/build-app.sh" "$@"

APP_BUNDLE="$ROOT_DIR/dist/Tremor.app"
ZIP_PATH="$ROOT_DIR/dist/Tremor-${VERSION}-macos.zip"
xattr -cr "$APP_BUNDLE" 2>/dev/null || true
rm -f "$ZIP_PATH"
ditto -c -k --norsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

if [ "${CODESIGN_IDENTITY:--}" != "-" ]; then
  NOTARY_ARGS=()
  if [ -n "${NOTARYTOOL_PROFILE:-}" ]; then
    NOTARY_ARGS=(--keychain-profile "$NOTARYTOOL_PROFILE")
  elif [ -n "${APPLE_API_KEY_PATH:-}" ] && [ -n "${APPLE_API_KEY_ID:-}" ] && [ -n "${APPLE_API_ISSUER_ID:-}" ]; then
    NOTARY_ARGS=(--key "$APPLE_API_KEY_PATH" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER_ID")
  elif [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ] && [ -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]; then
    NOTARY_ARGS=(--apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_SPECIFIC_PASSWORD")
  fi

  if [ "${#NOTARY_ARGS[@]}" -gt 0 ]; then
    echo "==> Submitting archive to Apple Notary service..."
    xcrun notarytool submit "$ZIP_PATH" "${NOTARY_ARGS[@]}" --wait
    echo "==> Stapling notarization ticket to $APP_BUNDLE..."
    xcrun stapler staple "$APP_BUNDLE"
    spctl --assess --type execute --verbose "$APP_BUNDLE"
    rm -f "$ZIP_PATH"
    ditto -c -k --norsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"
  fi
fi

SHA256="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"

echo ""
echo "==> Packaged release archive:"
echo "    Archive: $ZIP_PATH"
echo "    SHA256:  $SHA256"
echo ""
echo "Update Casks/tremor.rb with:"
echo "  version \"$VERSION\""
echo "  sha256 \"$SHA256\""
