#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"

SOURCE_USER_DIR="$SCRIPT_DIR/home/user"
DEST_HOME="$HOME"

[ -d "$SOURCE_USER_DIR" ] || {
  echo "Source directory not found: $SOURCE_USER_DIR" >&2
  exit 1
}

echo "Copying configs from $SOURCE_USER_DIR to $DEST_HOME..."
mkdir -p "$DEST_HOME/.config"
cp -r "$SOURCE_USER_DIR/." "$DEST_HOME/"
echo "Setup script finished."
