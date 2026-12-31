#!/bin/sh
#
# Installs the Microsoft C++ runtimes that some Windows programs need in Wine.
# Run it as the normal user, not with sudo.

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

if [ "$(id -u)" -eq 0 ]; then
  t "Run this script without sudo. Wine keeps its files in the home folder of the user." >&2
  exit 1
fi
if ! command -v winetricks >/dev/null 2>&1; then
  t "winetricks is not installed. Run the installer for your system first." >&2
  exit 1
fi

winetricks -q vcrun2008 vcrun2010 vcrun2012 vcrun2013 vcrun2022
t "Finished."
