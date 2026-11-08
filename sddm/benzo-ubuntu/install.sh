#!/bin/bash
# Ubuntu-style SDDM login screen. Run: sudo bash ~/benzo-desktop/sddm/benzo-ubuntu/install.sh
# Back to the Omarchy look: sudo sed -i 's/^Current=.*/Current=benzo/' /etc/sddm.conf.d/zz-benzo-theme.conf
set -e
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
rm -rf /usr/share/sddm/themes/benzo-ubuntu
cp -r "$HERE" /usr/share/sddm/themes/benzo-ubuntu
rm -f /usr/share/sddm/themes/benzo-ubuntu/install.sh
cat > /etc/sddm.conf.d/zz-benzo-theme.conf <<'CONF'
# benzo: clean Ubuntu-style login with a GNOME / Omarchy session switch
[Theme]
Current=benzo-ubuntu
CONF
echo "kész. Próba: sddm-greeter-qt6 --test-mode --theme /usr/share/sddm/themes/benzo-ubuntu"
