#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${VERSION:-0.1.0}"
"$ROOT_DIR/scripts/build-app.sh" "$@"

ZIP_PATH="$ROOT_DIR/dist/Tremor-${VERSION}-macos.zip"
rm -f "$ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$ROOT_DIR/dist/Tremor.app" "$ZIP_PATH"

SHA256="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"

echo ""
echo "==> Packaged release archive:"
echo "    Archive: $ZIP_PATH"
echo "    SHA256:  $SHA256"
echo ""
echo "Update Casks/tremor.rb with:"
echo "  version \"$VERSION\""
echo "  sha256 \"$SHA256\""
