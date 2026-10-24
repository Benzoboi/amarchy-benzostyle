#!/bin/bash
# Install KDE Plasma as a second desktop next to Omarchy.
#   sudo bash ~/benzo-desktop/plasma/install-plasma.sh
# - takes a snapper snapshot first (bootable from the Limine menu);
# - installs a lean Plasma (no Discover, no KDE GTK-settings sync, no KWallet PAM);
# - puts the "benzo" login screen in place: the Omarchy one plus an
#   Omarchy / KDE Plasma switch (Up/Down or a click). Omarchy stays the default,
#   and boot still logs straight into Omarchy (autologin is untouched).
# Undo: sudo bash ~/benzo-desktop/plasma/remove-plasma.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Futtasd sudo-val: sudo bash $0" >&2; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd)

PKGS=(plasma-desktop plasma-nm plasma-pa powerdevil bluedevil kscreen xdg-desktop-portal-kde breeze)

# Arch only installs new packages on an up-to-date system: with an old package
# list the mirror answers 404 (and pacman -Sy alone would be a partial upgrade).
url=$(pacman -Sp plasma-desktop 2>/dev/null | tail -1)
if [ -n "$url" ] && ! curl -fsIL --max-time 15 "$url" >/dev/null; then
  echo "A rendszer nincs frissítve (a tükörszerveren már újabb csomagok vannak)." >&2
  echo "Előbb: omarchy update, újraindítás, aztán futtasd újra ezt a szkriptet." >&2
  exit 1
fi

echo "== 1/3 snapshot"
if command -v snapper >/dev/null; then
  snapper -c root create -t single -c number -d "Plasma telepítés előtt" && echo "snapshot kész"
fi

echo "== 2/3 Plasma csomagok"
pacman -S --needed --noconfirm "${PKGS[@]}"
test -f /usr/share/wayland-sessions/plasma.desktop || { echo "nincs plasma.desktop munkamenet" >&2; exit 1; }

echo "== 3/3 bejelentkező képernyő (benzo)"
src=/usr/share/sddm/themes/omarchy
dst=/usr/share/sddm/themes/benzo
rm -rf "$dst.new"
cp -r "$src" "$dst.new"
install -m 644 "$HERE/sddm-theme-benzo/Main.qml" "$HERE/sddm-theme-benzo/metadata.desktop" "$HERE/sddm-theme-benzo/theme.conf" "$dst.new/"
rm -rf "$dst"
mv "$dst.new" "$dst"
# read after 99-omarchy-login.conf and autologin.conf, so it wins
cat > /etc/sddm.conf.d/zz-benzo-theme.conf <<'EOF'
# benzo: the Omarchy login screen plus an Omarchy / KDE Plasma session switch
[Theme]
Current=benzo
EOF

echo
echo "Kész. Kijelentkezés után a jelszómező alatt a ▴ ▾ nyilakkal vagy kattintással"
echo "választhatsz: Omarchy vagy KDE Plasma. Újraindításkor mindig Omarchy indul."
