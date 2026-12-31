#!/usr/bin/env bash
# Builds the app for iPhone and iPad and packs it into an .ipa without a signature. It needs a Mac with Xcode 26 or newer.
#
#   ./Build/iOS.sh [--lists <folder>] [--output <folder>] [--no-tests]
#
#   --lists      folder with ps1ids.txt, ps2ids.txt and dkeydb.html for complete releases, see Docs/Building.md
#   --output     folder for the file, usually artifacts/release
#   --no-tests   does not run the tests of the core
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
app=$root/PSMultiTools.iOS
output=$root/artifacts/release
lists=
tests=1
while [ $# -gt 0 ]; do
	case $1 in
		--lists) lists=$(cd "$2" && pwd); shift 2 ;;
		--output) mkdir -p "$2"; output=$(cd "$2" && pwd); shift 2 ;;
		--no-tests) tests=; shift ;;
		*) echo "Unknown option: $1" >&2; exit 2 ;;
	esac
done

version=$(sed -n 's:.*<Version>\([0-9.]*\)</Version>.*:\1:p' "$root/Directory.Build.props")
work=$root/artifacts/ios
log=$work/build.log
rm -rf "$work/app.xcarchive" "$work/Payload"
mkdir -p "$work" "$output"
[ -f "$root/PSMultiTools.Core/Data/mirror.txt" ] || echo 'PSMultiTools.Core/Data/mirror.txt is missing. Downloads without an official page will not work in this build.' >&2

if [ "$tests" ]; then
	echo 'Testing the core'
	(cd "$app" && swift test --configuration release -Xswiftc -enable-testing --quiet) || { echo 'The tests of the core have failed.' >&2; exit 1; }
fi

echo "Building PS Multi Tools $version for iPhone and iPad"
if ! PSMT_LISTS=$lists xcodebuild archive -project "$app/PSMultiTools.xcodeproj" -scheme PSMultiTools -configuration Release -destination 'generic/platform=iOS' \
	-derivedDataPath "$work/build" -archivePath "$work/app.xcarchive" CODE_SIGNING_ALLOWED=NO COMPILER_INDEX_STORE_ENABLE=NO > "$log" 2>&1; then
	grep -E 'error: ' "$log" | sort -u >&2 || tail -20 "$log" >&2
	exit 1
fi

# An .ipa is a zip archive with the app in the folder Payload.
mkdir "$work/Payload"
ditto "$work/app.xcarchive/Products/Applications/PSMultiTools.app" "$work/Payload/PSMultiTools.app"
if [ -e "$work/Payload/PSMultiTools.app/_CodeSignature" ] || [ -e "$work/Payload/PSMultiTools.app/embedded.mobileprovision" ]; then
	echo 'The app has a signature. A release must not have one.' >&2
	exit 1
fi
ipa=$output/PS-Multi-Tools-$version-ios.ipa
rm -f "$ipa"
(cd "$work" && zip --quiet --recurse-paths --symlinks -X "$ipa" Payload)
rm -rf "$work/Payload"
echo "Finished: $ipa"
