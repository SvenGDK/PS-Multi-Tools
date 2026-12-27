#!/bin/sh
#
# Builds fwpkg, pkg2zip and rcomage for macOS, for Apple and Intel processors in one file each.
#
#   ./build.sh <output folder>
#
# Needs a Mac with Xcode or its command line tools. The sources are loaded from GitHub. All libraries belong to macOS.

set -eu

OUTPUT=$(mkdir -p "${1:?Name the output folder}" && cd "$1" && pwd)
FILES=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
MINIMUM=11.0

# Loads one version of a repository.
load() {
  git init -q "$WORK/$1"
  git -C "$WORK/$1" fetch -q --depth 1 "https://github.com/$2" "$3"
  git -C "$WORK/$1" checkout -q FETCH_HEAD
}

# Puts the parts for both processors together and signs the result. Without a signature Apple processors do not start a program.
finish() {
  lipo -create -output "$OUTPUT/$1" "$WORK/$1-arm64" "$WORK/$1-x86_64"
  strip "$OUTPUT/$1"
  codesign --force --sign - "$OUTPUT/$1" 2> /dev/null
  echo "$1: $(lipo -archs "$OUTPUT/$1")"
}

# --- fwpkg. aes.c needs functions that OpenSSL does not have any more, and zlib.c leaves out the end of the compressed data. ---
load fwpkg UseAfterMe/fwtool c23897593b68239c890f6defbe3d8fe84489cadf
cp "$FILES/aes.c" "$WORK/fwpkg/aes.c"
patch -s -d "$WORK/fwpkg" -p1 < "$FILES/fwpkg.patch"
for processor in arm64 x86_64; do
  (cd "$WORK/fwpkg" && clang -arch $processor -mmacosx-version-min=$MINIMUM -O2 -w -o "$WORK/fwpkg-$processor" aes.c fwpkg.c utils.c zlib.c -lz)
done
finish fwpkg

# --- pkg2zip. The files with x86 in their name use commands of Intel processors. ---
load pkg2zip lusid1/pkg2zip 6ee3df57eef2521ff38542a70500794937974180
FLAGS="-std=c99 -fvisibility=hidden -DNDEBUG -D_GNU_SOURCE -D_DARWIN_C_SOURCE -O2 -w"
for processor in arm64 x86_64; do
  objects=""
  for file in "$WORK"/pkg2zip/pkg2zip*.c "$WORK/pkg2zip/miniz_tdef.c" "$WORK/pkg2zip/puff.c"; do
    more=""
    case "$file" in
      *_aes_x86.c) [ $processor = x86_64 ] || continue; more="-maes -mssse3" ;;
      *_crc32_x86.c) [ $processor = x86_64 ] || continue; more="-mpclmul -msse4" ;;
    esac
    object="$WORK/$(basename "$file" .c)-$processor.o"
    clang -arch $processor -mmacosx-version-min=$MINIMUM $FLAGS $more -c "$file" -o "$object"
    objects="$objects $object"
  done
  clang -arch $processor -mmacosx-version-min=$MINIMUM -o "$WORK/pkg2zip-$processor" $objects
done
finish pkg2zip

# --- rcomage. One call has no size for its text, which only some compilers accept. ---
load rcomage kakaroto/RCOMage 54ca649a9a6aba150a1fbe423f4c3aec611ee913
patch -s -d "$WORK/rcomage" -p1 < "$FILES/rcomage.patch"
cat > "$WORK/rcomage/config.h" <<'END'
#define PACKAGE "rcomage"
#define PACKAGE_NAME "RCOMage"
#define PACKAGE_STRING "RCOMage 1.1.1"
#define PACKAGE_VERSION "1.1.1"
#define VERSION "1.1.1"
#define HAVE_STDINT_H 1
#define HAVE_STDLIB_H 1
#define HAVE_STRING_H 1
#define HAVE_STRINGS_H 1
#define HAVE_UNISTD_H 1
#define HAVE_WCHAR_H 1
#define HAVE_WCTYPE_H 1
#define HAVE_STRCASECMP 1
#define HAVE_STDBOOL_H 1
#define HAVE__BOOL 1
END
FLAGS="-DHAVE_CONFIG_H -DDATADIR=\"/usr/share/rcomage\" -O2 -w -I$WORK/rcomage -I$WORK/rcomage/src -I$WORK/rcomage/7z -I$(xcrun --show-sdk-path)/usr/include/libxml2"
for processor in arm64 x86_64; do
  objects=""
  for file in "$WORK"/rcomage/src/*.c "$WORK"/rcomage/7z/*.cc; do
    object="$WORK/rcomage-$(basename "$file" | tr . -)-$processor.o"
    case "$file" in
      *.c) clang -arch $processor -mmacosx-version-min=$MINIMUM $FLAGS -std=gnu89 -fcommon -c "$file" -o "$object" ;;
      *) clang++ -arch $processor -mmacosx-version-min=$MINIMUM $FLAGS -std=gnu++98 -fpermissive -c "$file" -o "$object" ;;
    esac
    objects="$objects $object"
  done
  clang++ -arch $processor -mmacosx-version-min=$MINIMUM -o "$WORK/rcomage-$processor" $objects -lxml2 -lz -liconv
done
finish rcomage
