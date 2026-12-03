#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_ID="dev.remotetv.remote_tv"
BINARY_NAME="remote_tv"
BUNDLE_SRC="$ROOT_DIR/app/build/linux/x64/release/bundle"
ICON_SRC="$ROOT_DIR/app/linux/${APP_ID}.svg"

INSTALL_DIR="$HOME/.local/opt/remote-tv"
BIN_DIR="$HOME/.local/bin"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}"
DESKTOP_DIR="$DATA_DIR/applications"
ICON_DIR="$DATA_DIR/icons/hicolor/scalable/apps"

DESKTOP_FILE="$DESKTOP_DIR/${APP_ID}.desktop"
ICON_FILE="$ICON_DIR/${APP_ID}.svg"
BIN_LINK="$BIN_DIR/${BINARY_NAME}"

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -rf "$INSTALL_DIR"
  rm -f "$BIN_LINK" "$DESKTOP_FILE" "$ICON_FILE"
  if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$DESKTOP_DIR" || true
  fi
  echo "Uninstalled Remote TV from $INSTALL_DIR"
  exit 0
fi

if [[ ! -x "$BUNDLE_SRC/$BINARY_NAME" ]]; then
  echo "Error: Release bundle not found at $BUNDLE_SRC/$BINARY_NAME" >&2
  echo "Run 'flutter build linux --release' inside app/ first." >&2
  exit 1
fi

mkdir -p "$HOME/.local/opt" "$BIN_DIR" "$DESKTOP_DIR" "$ICON_DIR"

rm -rf "$INSTALL_DIR"
cp -a "$BUNDLE_SRC" "$INSTALL_DIR"
chmod +x "$INSTALL_DIR/$BINARY_NAME"

ln -sf "$INSTALL_DIR/$BINARY_NAME" "$BIN_LINK"
cp -f "$ICON_SRC" "$ICON_FILE"

cat >"$DESKTOP_FILE" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=Remote TV
GenericName=Android TV Remote & Mirroring
Comment=Control Android TV and mirror its screen over Wi-Fi via Android TV Remote v2, ADB, and scrcpy
Exec="$INSTALL_DIR/$BINARY_NAME"
Icon=$APP_ID
Terminal=false
Categories=Network;RemoteAccess;
StartupNotify=true
StartupWMClass=$APP_ID
EOF

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$DESKTOP_FILE"
fi

if command -v update-desktop-database >/dev/null 2>&1; then
  update-desktop-database "$DESKTOP_DIR" || true
fi

if command -v gtk-update-icon-cache >/dev/null 2>&1; then
  gtk-update-icon-cache -q -t -f "$DATA_DIR/icons/hicolor" || true
fi

echo "Installed Remote TV Linux bundle to: $INSTALL_DIR"
echo "Binary symlink: $BIN_LINK"
echo "Desktop entry:  $DESKTOP_FILE"
echo "Icon:           $ICON_FILE"
