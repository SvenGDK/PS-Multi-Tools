#!/usr/bin/env bash
#
# Updates PS Multi Tools on Linux, macOS and FreeBSD.
# Versions before 17 start this script. Version 17 and later update from inside the program (About > Check for updates).
# It can also be started by hand in the folder of the program.

set -euo pipefail

SOURCE="${PSMT_UPDATE_SOURCE:-https://raw.githubusercontent.com/SvenGDK/PS-Multi-Tools/main}"
FOLDER="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROGRAM="$FOLDER/PSMultiTools"

fail() {
  echo "The update failed: $1" >&2
  echo "Load the newest version from https://github.com/SvenGDK/PS-Multi-Tools/releases" >&2
  exit 1
}

case "$(uname -s)" in
  Linux) PACKAGE="LinuxUpdate.zip" ;;
  FreeBSD) PACKAGE="FreeBSDUpdate.zip" ;;
  Darwin) if [ "$(uname -m)" = arm64 ]; then PACKAGE="macOSArm64Update.zip"; else PACKAGE="macOSUpdate.zip"; fi ;;
  *) fail "this system is not supported." ;;
esac

command -v unzip >/dev/null 2>&1 || fail "unzip is not installed."

download() {
  if command -v curl >/dev/null 2>&1; then curl -fL --retry 3 --retry-delay 2 -o "$2" "$1"
  elif command -v wget >/dev/null 2>&1; then wget -O "$2" "$1"
  elif command -v fetch >/dev/null 2>&1; then fetch -o "$2" "$1"
  else fail "curl, wget and fetch are not installed."
  fi
}

checksum() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d ' ' -f 1
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d ' ' -f 1
  else sha256 -q "$1"
  fi
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Loading $PACKAGE"
download "$SOURCE/LatestBuild.json" "$WORK/version.json" || fail "the version information could not be loaded."
download "$SOURCE/$PACKAGE" "$WORK/update.zip" || fail "the package could not be loaded."
grep -qi "$(checksum "$WORK/update.zip")" "$WORK/version.json" || fail "the checksum of the package is wrong. Try again later."

# The old version starts this script and then closes.
for _ in $(seq 1 60); do
  pgrep -f "^$PROGRAM" >/dev/null 2>&1 || break
  sleep 0.5
done

echo "Installing into $FOLDER"
unzip -oq "$WORK/update.zip" -d "$FOLDER" || fail "the package could not be extracted into $FOLDER."
chmod +x "$PROGRAM"
if [ "$(uname -s)" = Darwin ]; then xattr -dr com.apple.quarantine "$FOLDER" 2>/dev/null || true; fi

echo "PS Multi Tools is updated and starts now."
nohup "$PROGRAM" >/dev/null 2>&1 &
