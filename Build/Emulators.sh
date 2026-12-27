#!/bin/bash
# Packs the newest emulators for macOS, one archive for each processor. Build/Emulators.ps1 does the same for Windows and Linux.
#
#   ./Build/Emulators.sh [osx-arm64] [osx-x64]
#
# Every emulator comes from the page of its project and is checked with the SHA-256 value of GitHub. The archives are created in the folder
# artifacts/release. The apps are packed without changes. DuckStation is not part of it, because its license does not allow others to pass it on.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
work="$root/artifacts/emulators"
release="$root/artifacts/release"
version="$(sed -n 's:.*<Version>\(.*\)</Version>.*:\1:p' "$root/Directory.Build.props" | head -1)"
mkdir -p "$work/downloads" "$release"

# Name | app or folder | consoles | license | page | project with the source code | project with the files | file for Apple processors | file for Intel processors
emulators=(
  "PCSX2|PCSX2|PS2|GPL-3.0|https://pcsx2.net|PCSX2/pcsx2|PCSX2/pcsx2||pcsx2-.*-macos-Qt\.tar\.xz"
  "RPCS3|RPCS3|PS3|GPL-2.0|https://rpcs3.net|RPCS3/rpcs3|RPCS3/rpcs3-binaries-mac-arm64|rpcs3-.*_macos_aarch64\.7z|"
  "RPCS3|RPCS3|PS3|GPL-2.0|https://rpcs3.net|RPCS3/rpcs3|RPCS3/rpcs3-binaries-mac||rpcs3-.*_macos\.7z"
  "shadPS4|shadPS4|PS4|GPL-2.0|https://shadps4.net|shadps4-emu/shadPS4|shadps4-emu/shadPS4||shadps4-macos-sdl-.*\.zip"
  "PPSSPP|PPSSPPSDL|PSP|GPL-2.0|https://www.ppsspp.org|hrydgard/ppsspp|hrydgard/ppsspp|PPSSPPSDL-macOS-.*\.zip|"
  "Vita3K|Vita3K|PS Vita|GPL-2.0|https://vita3k.org|Vita3K/Vita3K|Vita3K/Vita3K|macos-arm64-latest\.dmg|macos-latest\.dmg"
)

# Reads one value of a JSON file: json <file> <Python expression with "d">
json() { /usr/bin/python3 -c 'import json, re, sys; d = json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$1" "$2"; }

extract() {
  case "$1" in
    *.dmg)
      mkdir -p "$work/disc"
      hdiutil attach "$1" -nobrowse -readonly -quiet -mountpoint "$work/disc"
      cp -R "$work/disc"/*.app "$2/"
      hdiutil detach "$work/disc" -quiet
      ;;
    *.zip) ditto -xk "$1" "$2" ;;
    *) tar -xf "$1" -C "$2" ;;
  esac
}

targets=("$@")
[ $# -gt 0 ] || targets=(osx-arm64 osx-x64)
for target in "${targets[@]}"; do
  echo "Emulators for $target"
  folder="$work/$target/Emulators"
  rm -rf "${work:?}/$target"
  mkdir -p "$folder"
  list=""
  for line in "${emulators[@]}"; do
    IFS='|' read -r name place consoles license page source project arm intel <<< "$line"
    pattern="$intel"
    [ "$target" = osx-arm64 ] && pattern="$arm"
    [ -n "$pattern" ] || continue

    answer="$work/answer.json"
    curl -fsSL -H 'Accept: application/vnd.github+json' ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} "https://api.github.com/repos/$project/releases/latest" -o "$answer"
    asset="next(a for a in d['assets'] if re.fullmatch(r'$pattern', a['name']))"
    file="$(json "$answer" "$asset['name']")"
    sum="$(json "$answer" "$asset['digest'][7:]")"
    commit="$(json "$answer" "(re.findall(r'\b[0-9a-f]{40}\b', d['tag_name'] + ' ' + (d['body'] or '')) or [''])[0]")"
    if [ -n "$commit" ]; then
      number="$(json "$answer" "(d['name'] if re.search(r'\d', d['name']) else d['published_at'][:10])") (${commit:0:8})"
      tag="$commit"
    else
      tag="$(json "$answer" "d['tag_name']")"
      number="$(echo "$tag" | sed 's/^v\.*//')"
    fi

    download="$work/downloads/$file"
    if [ ! -f "$download" ] || [ "$(shasum -a 256 "$download" | cut -d' ' -f1)" != "$sum" ]; then
      echo "  Loading $file"
      curl -fsSL "$(json "$answer" "$asset['browser_download_url']")" -o "$download"
      [ "$(shasum -a 256 "$download" | cut -d' ' -f1)" = "$sum" ] || { echo "$file has a wrong SHA-256 value." >&2; exit 1; }
    fi

    inside="$work/inside"
    rm -rf "$inside"
    mkdir -p "$inside"
    extract "$download" "$inside"
    app="$(find "$inside" -maxdepth 2 -name '*.app' | head -1)"
    # PS Multi Tools looks for these names in the Applications folder. A folder with a plain program keeps the name of its emulator.
    if [ -n "$app" ]; then mv "$app" "$folder/$place.app"; else mv "$inside" "$folder/$place"; fi
    echo "  $name $number"
    list+=$'\n'"$name $number, $consoles"$'\n'"  License: $license"$'\n'"  Page: $page"$'\n'"  Source code: https://github.com/$source/tree/$tag"$'\n'
  done

  only="PCSX2 needs the BIOS of your own console, RPCS3 and Vita3K the firmware from the page of Sony. PS Multi Tools helps you with both."
  [ "$target" = osx-x64 ] || only="RPCS3 and Vita3K need the firmware from the page of Sony. PS Multi Tools helps you with it.

PCSX2 and shadPS4 only exist for Intel processors. They need Rosetta on your Mac, so they are not part of this archive."
  cat > "$folder/README.txt" <<TEXT
Emulators for PS Multi Tools

Move the emulators that you want to use into the Applications folder. PS Multi Tools finds them there by itself. Its page "Emulators" shows them.

macOS asks the first time you start one of them: open System Settings, Privacy & Security, scroll down and press Open Anyway.

$only

DuckStation for PS1 games is on its own page, https://www.duckstation.org. Its license does not allow others to pass it on.

These programs belong to their projects and are packed without changes:
$list
TEXT
  archive="$release/PS-Multi-Tools-$version-Emulators-$target.zip"
  rm -f "$archive"
  (cd "$work/$target" && ditto -c -k --norsrc --keepParent Emulators "$archive")
  echo "  $(basename "$archive"): $(($(stat -f %z "$archive") / 1048576)) MB"
done
