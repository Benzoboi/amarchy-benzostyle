#!/bin/bash
# Remove the second desktop again: the Omarchy login screen comes back and the
# Plasma packages go (with the dependencies nothing else needs).
#   sudo bash ~/benzo-desktop/plasma/remove-plasma.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Futtasd sudo-val: sudo bash $0" >&2; exit 1; }
rm -f /etc/sddm.conf.d/zz-benzo-theme.conf
rm -rf /usr/share/sddm/themes/benzo
pacman -Rns --noconfirm plasma-desktop plasma-nm plasma-pa powerdevil bluedevil kscreen xdg-desktop-portal-kde breeze || true
echo "Kész: csak az Omarchy maradt."
