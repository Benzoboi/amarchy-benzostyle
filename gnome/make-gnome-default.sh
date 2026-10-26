#!/bin/bash
# GNOME becomes the desktop the machine boots into, and KDE Plasma goes.
#   sudo bash ~/benzo-desktop/gnome/make-gnome-default.sh
# - takes a snapper snapshot first (bootable from the Limine menu);
# - autologin goes to GNOME (our own drop-in, read after Omarchy's
#   autologin.conf, so an Omarchy update doesn't undo it);
# - the benzo login screen offers GNOME first, then Omarchy;
# - removes the Plasma packages and the dependencies they pulled in on
#   2026-10-24 (nothing else uses them).
# Omarchy (Hyprland) stays installed and can still be picked at the login screen.
# Back to Omarchy at boot: sudo rm /etc/sddm.conf.d/zz-benzo-autologin.conf
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Futtasd sudo-val: sudo bash $0" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd)
test -f /usr/share/wayland-sessions/gnome.desktop || { echo "nincs GNOME munkamenet" >&2; exit 1; }

echo "== 1/4 snapshot"
if command -v snapper >/dev/null; then
  snapper -c root create -t single -c number -d "GNOME alapértelmezett, Plasma törlése előtt" && echo "snapshot kész"
fi

echo "== 2/4 automatikus bejelentkezés: GNOME"
cat > /etc/sddm.conf.d/zz-benzo-autologin.conf <<'CONF'
# benzo: boot straight into GNOME (Omarchy's autologin.conf says omarchy.desktop;
# this file is read after it, so it wins)
[Autologin]
Session=gnome.desktop
CONF

echo "== 3/4 bejelentkező képernyő (benzo): GNOME az első"
theme="$HERE/../plasma/sddm-theme-benzo"
src=/usr/share/sddm/themes/omarchy
dst=/usr/share/sddm/themes/benzo
rm -rf "$dst.new"
cp -r "$src" "$dst.new"
install -m 644 "$theme/Main.qml" "$theme/metadata.desktop" "$theme/theme.conf" "$dst.new/"
rm -rf "$dst"
mv "$dst.new" "$dst"
cat > /etc/sddm.conf.d/zz-benzo-theme.conf <<'CONF'
# benzo: the Omarchy login screen plus a GNOME / Omarchy session switch
[Theme]
Current=benzo
CONF

echo "== 4/4 KDE Plasma törlése"
pacman -Rns --noconfirm plasma-desktop plasma-nm plasma-pa powerdevil bluedevil kscreen xdg-desktop-portal-kde breeze || true
test -f /usr/share/wayland-sessions/plasma.desktop && echo "FIGYELEM: a Plasma munkamenet még megvan" >&2

echo
echo "Kész. Újraindításkor a GNOME indul. A bejelentkező képernyőn (kijelentkezés után)"
echo "a ▴ ▾ nyilakkal az Omarchy is választható."
