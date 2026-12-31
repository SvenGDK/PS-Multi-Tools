#!/bin/sh
#
# Updates PS Multi Tools on Linux, macOS and FreeBSD.
# Versions before 17 load this script and start it. Version 17 and later update from inside the program (About > Check for updates).
# It can also be started by hand in the folder of the program.
#
# LatestBuild.json names the newest version with the address and the SHA-256 value of its packages.
# FreeBSD may have no bash. Versions before 17 use sh then, so the script does without the additions of bash.

set -eu

SOURCE="${PSMT_UPDATE_SOURCE:-https://raw.githubusercontent.com/SvenGDK/PS-Multi-Tools/main}"
FOLDER="$(cd "$(dirname "$0")" && pwd)"
PROGRAM="$FOLDER/PSMultiTools"

fail() {
  echo "The update failed: $1" >&2
  echo "Load the newest version from https://github.com/SvenGDK/PS-Multi-Tools/releases" >&2
  exit 1
}

# FreeBSD runs the program for Linux.
case "$(uname -s)" in
  Linux | FreeBSD) SYSTEM="linux-x64" ;;
  Darwin) if [ "$(uname -m)" = arm64 ]; then SYSTEM="osx-arm64"; else SYSTEM="osx-x64"; fi ;;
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

# Reads a value of this system from LatestBuild.json, for example "url".
value() {
  tr -d '\r\n' < "$WORK/version.json" | sed -n "s/.*\"$SYSTEM\"[^{]*{\([^}]*\)}.*/\1/p" | sed -n "s/.*\"$1\"[^\"]*\"\([^\"]*\)\".*/\1/p"
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

echo "Looking for the newest version"
download "$SOURCE/LatestBuild.json" "$WORK/version.json" || fail "the version information could not be loaded."
PACKAGE="$(value url)"
SHA256="$(value sha256)"
if [ -z "$PACKAGE" ] || [ -z "$SHA256" ]; then fail "the version information has no package for this system."; fi

echo "Loading $PACKAGE"
download "$PACKAGE" "$WORK/update.zip" || fail "the package could not be loaded."
[ "$(checksum "$WORK/update.zip")" = "$SHA256" ] || fail "the checksum of the package is wrong. Try again later."

# The old version starts this script and then closes.
for i in $(seq 1 60); do
  pgrep -f "^$PROGRAM" >/dev/null 2>&1 || break
  sleep 0.5
done

echo "Installing into $FOLDER"
unzip -oq "$WORK/update.zip" -d "$FOLDER" || fail "the package could not be extracted into $FOLDER."
chmod +x "$PROGRAM"
if [ "$(uname -s)" = Darwin ]; then xattr -dr com.apple.quarantine "$FOLDER" 2>/dev/null || true; fi

echo "PS Multi Tools is updated and starts now."
nohup "$PROGRAM" >/dev/null 2>&1 &
