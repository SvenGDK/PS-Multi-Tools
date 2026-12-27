#!/bin/sh
#
# Installs the Microsoft C++ runtimes that some Windows programs need in Wine.
# Run it as the normal user, not with sudo.

set -eu

if [ "$(id -u)" -eq 0 ]; then
  echo "Run this script without sudo. Wine keeps its files in the home folder of the user." >&2
  exit 1
fi
if ! command -v winetricks >/dev/null 2>&1; then
  echo "winetricks is not installed. Run the installer for your system first." >&2
  exit 1
fi

winetricks -q vcrun2008 vcrun2010 vcrun2012 vcrun2013 vcrun2022
echo "Finished."
