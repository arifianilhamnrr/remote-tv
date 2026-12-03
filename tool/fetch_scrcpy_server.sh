#!/usr/bin/env bash
set -euo pipefail

VERSION="5.0.1"
EXPECTED_SHA256="764eb6f79811d5211fe9df341120882ba9994c7a61b897d7bf3fb662e53bc536"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="$ROOT_DIR/app/assets/scrcpy/scrcpy-server-v${VERSION}.jar"

mkdir -p "$(dirname "$TARGET")"

if [[ -f "$TARGET" ]]; then
  ACTUAL="$(sha256sum "$TARGET" | awk '{print $1}')"
  if [[ "$ACTUAL" == "$EXPECTED_SHA256" ]]; then
    echo "scrcpy-server v${VERSION} verified: $TARGET"
    exit 0
  fi
fi

if [[ -f "/usr/share/scrcpy/scrcpy-server" ]]; then
  ACTUAL="$(sha256sum /usr/share/scrcpy/scrcpy-server | awk '{print $1}')"
  if [[ "$ACTUAL" == "$EXPECTED_SHA256" ]]; then
    cp /usr/share/scrcpy/scrcpy-server "$TARGET"
    echo "Copied local scrcpy-server v${VERSION} -> $TARGET"
    exit 0
  fi
fi

URL="https://github.com/Genymobile/scrcpy/releases/download/v${VERSION}/scrcpy-server-v${VERSION}"
echo "Downloading $URL ..."
curl -fsSL "$URL" -o "$TARGET"
ACTUAL="$(sha256sum "$TARGET" | awk '{print $1}')"
if [[ "$ACTUAL" != "$EXPECTED_SHA256" ]]; then
  echo "SHA-256 mismatch! expected $EXPECTED_SHA256 got $ACTUAL" >&2
  rm -f "$TARGET"
  exit 1
fi
echo "Downloaded and verified scrcpy-server v${VERSION}"
