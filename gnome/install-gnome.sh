#!/bin/bash
# Install GNOME as a third desktop next to Omarchy (and Plasma).
#   sudo bash ~/benzo-desktop/gnome/install-gnome.sh
# - takes a snapper snapshot first (bootable from the Limine menu);
# - installs GNOME without GDM (SDDM stays) and without the GNOME app bundle,
#   plus Extension Manager, Dash to Panel, ArcMenu and AppIndicator for a
#   Windows-style taskbar and start menu;
# - puts the "benzo" login screen in place with an Omarchy / KDE Plasma / GNOME
#   switch. Omarchy stays the default, and boot still autologins into Omarchy.
# Undo: sudo bash ~/benzo-desktop/gnome/remove-gnome.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Futtasd sudo-val: sudo bash $0" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd)

PKGS=(gnome-shell gnome-session gnome-control-center xdg-desktop-portal-gnome
      gnome-tweaks gnome-shell-extensions extension-manager
      gnome-shell-extension-dash-to-panel gnome-shell-extension-arc-menu
      gnome-shell-extension-appindicator)

# Arch only installs new packages on an up-to-date system: with an old package
# list the mirror answers 404 (and pacman -Sy alone would be a partial upgrade).
url=$(pacman -Sp gnome-shell 2>/dev/null | tail -1)
if [ -n "$url" ] && ! curl -fsIL --max-time 15 "$url" >/dev/null; then
  echo "A rendszer nincs frissítve (a tükörszerveren már újabb csomagok vannak)." >&2
  echo "Előbb: omarchy update, újraindítás, aztán futtasd újra ezt a szkriptet." >&2
  exit 1
fi

echo "== 1/3 snapshot"
if command -v snapper >/dev/null; then
  snapper -c root create -t single -c number -d "GNOME telepítés előtt" && echo "snapshot kész"
fi

echo "== 2/3 GNOME csomagok"
pacman -S --needed --noconfirm "${PKGS[@]}"
test -f /usr/share/wayland-sessions/gnome.desktop || { echo "nincs gnome.desktop munkamenet" >&2; exit 1; }

echo "== 3/3 bejelentkező képernyő (benzo)"
theme="$HERE/../plasma/sddm-theme-benzo"
src=/usr/share/sddm/themes/omarchy
dst=/usr/share/sddm/themes/benzo
rm -rf "$dst.new"
cp -r "$src" "$dst.new"
install -m 644 "$theme/Main.qml" "$theme/metadata.desktop" "$theme/theme.conf" "$dst.new/"
rm -rf "$dst"
mv "$dst.new" "$dst"
# read after 99-omarchy-login.conf and autologin.conf, so it wins
cat > /etc/sddm.conf.d/zz-benzo-theme.conf <<'CONF'
# benzo: the Omarchy login screen plus an Omarchy / KDE Plasma / GNOME session switch
[Theme]
Current=benzo
CONF

echo
echo "Kész. Kijelentkezés után a jelszómező alatt a ▴ ▾ nyilakkal vagy kattintással"
echo "választhatsz: Omarchy, KDE Plasma vagy GNOME. Újraindításkor mindig Omarchy indul."
