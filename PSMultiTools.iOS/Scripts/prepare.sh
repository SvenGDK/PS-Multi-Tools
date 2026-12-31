#!/bin/sh
# Takes texts, icons, colors, pictures, licenses and data from the files of the desktop program. Xcode runs this before it compiles the app.
# The setting PSMT_LISTS is a folder with ps1ids.txt, ps2ids.txt and dkeydb.html, see Docs/Building.md.
set -e
cd "$(dirname "$0")/.."
OUT="${DERIVED_FILE_DIR:-$PWD/Generated}"
mkdir -p "$OUT" Generated
# The settings of the build are for the iPhone, but this program runs on the Mac.
if [ ! -x "$OUT/Prepare" ] || [ Scripts/Prepare.swift -nt "$OUT/Prepare" ]; then
	env -u SDKROOT -u IPHONEOS_DEPLOYMENT_TARGET -u SWIFT_ACTIVE_COMPILATION_CONDITIONS xcrun --sdk macosx swiftc -O -o "$OUT/Prepare" Scripts/Prepare.swift
fi
"$OUT/Prepare" "$PWD/.." "$PWD/Generated" "$OUT/Resources" ${PSMT_LISTS:+"$PSMT_LISTS"}
