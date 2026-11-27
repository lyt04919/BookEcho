#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"

APP_NAME="BookEcho"
VERSION="1.0.0"
ARCH="$(uname -m)"
DMG_PATH="$DIST_DIR/${APP_NAME}-${VERSION}-Swift-${ARCH}.dmg"

"$SCRIPT_DIR/package_app.sh"

APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Error: App bundle not found at $APP_BUNDLE"
  exit 1
fi

STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bookecho_dmg.XXXXXX")"
cleanup() {
  rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

cp -R "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"

rm -f "$DMG_PATH"
echo "==> Creating DMG at $DMG_PATH..."
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

echo "==> DMG packaged successfully!"
ls -lh "$DMG_PATH"
