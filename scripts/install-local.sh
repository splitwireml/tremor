#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [ ! -d "$ROOT_DIR/dist/Tremor.app" ]; then
  "$ROOT_DIR/scripts/build-app.sh"
fi

TARGET_APP="/Applications/Tremor.app"
rm -rf "$TARGET_APP"
ditto "$ROOT_DIR/dist/Tremor.app" "$TARGET_APP"
echo "Installed $TARGET_APP"
echo "Launch with: open -a Tremor"
