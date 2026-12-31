#!/bin/sh
#
# Installs what PS Multi Tools needs on FreeBSD and adds it to the program menu.
#
#   sudo ./FreeBSD_Installer.sh              everything
#   sudo ./FreeBSD_Installer.sh --minimal    only what the program needs to start
#   ./FreeBSD_Installer.sh --dry-run         shows the commands and changes nothing
#
# It belongs into the folder of PS Multi Tools or into its subfolder "Installers".
# The .NET runtime is part of the program and does not have to be installed.

set -eu

# Shows a text in the language of the system. Texts.sh finds the translation in Texts.tsv. Without these files everything is in English.
VALUE="{0}"
own() { printf '%s' "$1"; }
[ ! -f "$(dirname "$0")/Texts.sh" ] || . "$(dirname "$0")/Texts.sh"
t() {
  text=$(own "$1")
  case "$text" in *"$VALUE"*) text="${text%%"$VALUE"*}$2${text#*"$VALUE"}" ;; esac
  printf '%s\n' "$text"
}

show_help() {
  t "Installs what PS Multi Tools needs on {0} and adds it to the program menu." "FreeBSD"
  t "Without an option it installs everything."
  t "--minimal: installs only what the program needs to start"
  t "--dry-run: shows the commands and changes nothing"
}

MINIMAL=no
DRY_RUN=no
for option in "$@"; do
  case "$option" in
    --minimal) MINIMAL=yes ;;
    --dry-run) DRY_RUN=yes ;;
    -h|--help) show_help; exit 0 ;;
    *) t "Unknown option: {0}" "$option" >&2; exit 2 ;;
  esac
done

FOLDER=$(cd "$(dirname "$0")" && pwd)
[ -f "$FOLDER/PSMultiTools" ] || FOLDER=$(dirname "$FOLDER")
FAILED=""

run() {
  if [ "$DRY_RUN" = yes ]; then echo "  $*"; else "$@"; fi
}

if [ "$DRY_RUN" = no ] && [ "$(id -u)" -ne 0 ]; then
  t "Run this script with sudo or as root." >&2
  exit 1
fi

# Packages of one kind. A package that does not exist in this release must not stop the others. Installed packages stay as they
# are: a newer one can be made for a newer release of FreeBSD and would not start on this one.
packages() {
  t "$1"
  shift
  for package in "$@"; do
    if [ "$DRY_RUN" = no ] && pkg info -e "$package"; then
      echo "  $(t "{0} is installed already" "$package")"
      continue
    fi
    run pkg install -y "$package" || FAILED="$FAILED $package"
  done
}

if [ "$(uname -s)" != FreeBSD ]; then
  t "This script is for {0}. See the folder Installers for others." "FreeBSD" >&2
  exit 1
fi

# PS Multi Tools for FreeBSD is the Linux build. It runs in the Linux compatibility layer.
t "Turning on the Linux compatibility layer"
run sysrc linux_enable=YES
run service linux start
t "Loading the list of packages"
t "If pkg asks about a newer version of FreeBSD, its packages may not start on this one. Answer n and update FreeBSD first."
if ! run pkg update; then
  echo
  t "The list of packages could not be loaded." >&2
  t "If pkg names another version of FreeBSD above, its packages are made for a newer release than yours, and some of them would not start. Update FreeBSD with freebsd-update, then run this script again." >&2
  exit 1
fi

packages "Needed to start" linux_base-rl9 linux-rl9-icu linux-rl9-xorg-libs linux-rl9-fontconfig linux-rl9-freetype linux-rl9-dri linux-rl9-dbus-libs xdg-utils
if [ "$MINIMAL" = no ]; then
  packages "Sound" ffmpeg
  packages "Burning discs" xorriso
  packages "Writing to USB drives" polkit
  packages "Decrypting content of the PS Vita" linux-rl9-curl linux-rl9-libevent
  packages "Windows programs such as at9tool and the publishing tools" wine winetricks
fi

# The program menu entry and the rights belong to the user who started sudo or doas. After su it is the owner of the folder.
if [ -f "$FOLDER/PSMultiTools" ]; then
  t "Preparing the program folder"
  OWNER=${SUDO_USER:-${DOAS_USER:-$(stat -L -f %Su "$FOLDER")}}
  id "$OWNER" >/dev/null 2>&1 || OWNER=$(id -un)
  run chown -R "$OWNER" "$FOLDER"
  run chmod -R u+rwX "$FOLDER"
  run chmod +x "$FOLDER/PSMultiTools"
  if [ -d "$FOLDER/Tools" ]; then
    # Only programs get the execute permission: ELF files and scripts.
    find "$FOLDER/Tools" -type f | while IFS= read -r file; do
      case "$(head -c 4 "$file" | od -An -tx1 | tr -d ' \n')" in
        7f454c46|2321*) run chmod +x "$file" ;;
      esac
    done
  fi

  HOME_FOLDER=$(getent passwd "$OWNER" | cut -d: -f6)
  if [ -n "$HOME_FOLDER" ] && [ -f "$FOLDER/ps-multi-tools.desktop" ]; then
    t "Adding PS Multi Tools to the program menu"
    DATA="$HOME_FOLDER/.local/share"
    ENTRY="$DATA/applications/ps-multi-tools.desktop"
    if [ "$DRY_RUN" = yes ]; then
      echo "  $(t "Creates {0}" "$ENTRY")"
    else
      for part in "$HOME_FOLDER/.local" "$DATA" "$DATA/applications" "$DATA/icons" "$DATA/icons/hicolor" "$DATA/icons/hicolor/256x256" "$DATA/icons/hicolor/256x256/apps"; do
        [ -d "$part" ] || { mkdir "$part"; chown "$OWNER" "$part"; }
      done
      [ -f "$FOLDER/ps-multi-tools.png" ] && cp "$FOLDER/ps-multi-tools.png" "$DATA/icons/hicolor/256x256/apps/ps-multi-tools.png"
      # The entry of the package has its description in all languages and a mark at the place of the folder.
      sed "s|@FOLDER@|$(printf '%s' "$FOLDER" | sed 's/[&|\\]/\\&/g')|" "$FOLDER/ps-multi-tools.desktop" > "$ENTRY"
      chown "$OWNER" "$ENTRY"
    fi
  fi
else
  t "The program PSMultiTools was not found. Copy this script into its folder and run it again to add the menu entry."
fi

if [ -n "$FAILED" ]; then
  echo
  t "Not installed: {0}" "${FAILED# }"
  t "PS Multi Tools starts without them. Only the functions named above are not available."
fi
echo
if [ -f "$FOLDER/PSMultiTools" ]; then t "Finished. Start the program with: {0}" "$FOLDER/PSMultiTools"; else t "Finished."; fi
