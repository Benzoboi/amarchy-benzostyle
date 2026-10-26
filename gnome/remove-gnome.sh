#!/bin/bash
# Remove GNOME again (with the dependencies nothing else needs). The login
# screen keeps its switch; GNOME simply drops out of it.
#   sudo bash ~/benzo-desktop/gnome/remove-gnome.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Futtasd sudo-val: sudo bash $0" >&2; exit 1; }
pacman -Rns --noconfirm gnome-shell-extension-dash-to-panel gnome-shell-extension-arc-menu \
  gnome-shell-extension-appindicator extension-manager gnome-shell-extensions gnome-tweaks \
  xdg-desktop-portal-gnome gnome-control-center gnome-session gnome-shell || true
echo "Kész: a GNOME eltávolítva."
