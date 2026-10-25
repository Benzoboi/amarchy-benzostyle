#!/bin/bash
# Make the user setup safe for a second desktop (KDE Plasma) next to Omarchy.
# Runs without root; safe to run again. Everything here is a no-op for the
# Omarchy (Hyprland) session, it only pins today's behaviour so Plasma cannot
# change it:
#  - secrets stay in the GNOME keyring (Samba password, Brave logins): KWallet
#    is off. Brave and Chromium already force libsecret in their *-flags.conf;
#    other Electron apps are left alone (forcing a store could cost them their
#    saved login in Omarchy too);
#  - no file indexers (Baloo, GNOME localsearch) start in Plasma;
#  - the Omarchy sleep-lock and Fcitx services only run in the Hyprland
#    session (in Plasma KWin starts Fcitx).
set -euo pipefail
C=${XDG_CONFIG_HOME:-$HOME/.config}

# key=value under [group] in an ini file (creates both if missing)
ini_set() { # ini_set FILE GROUP KEY VALUE
  python3 - "$@" <<'EOF'
import sys
path, group, key, value = sys.argv[1:]
try:
    lines = open(path).read().splitlines()
except FileNotFoundError:
    lines = []
out, cur, done, seen = [], None, False, False
for line in lines:
    s = line.strip()
    if s.startswith("[") and s.endswith("]"):
        if cur == group and not done:
            out.append(f"{key}={value}"); done = True
        cur = s[1:-1]; seen = seen or cur == group
    elif cur == group and s.split("=", 1)[0].strip() == key:
        if not done:
            out.append(f"{key}={value}"); done = True
        continue
    out.append(line)
if not done:
    if not seen:
        if out and out[-1].strip():
            out.append("")
        out.append(f"[{group}]")
    out.append(f"{key}={value}")
open(path, "w").write("\n".join(out) + "\n")
EOF
}

ini_set "$C/kwalletrc" Wallet Enabled false
ini_set "$C/kwalletrc" org.freedesktop.secrets apiEnabled false
ini_set "$C/baloofilerc" "Basic Settings" Indexing-Enabled false

# GNOME's file indexer autostarts on KDE (OnlyShowIn=...KDE...), not on Hyprland
if [ -f /etc/xdg/autostart/localsearch-3.desktop ]; then
  mkdir -p "$C/autostart"
  printf '[Desktop Entry]\nType=Application\nName=localsearch (off)\nExec=/usr/lib/localsearch-3\nHidden=true\n' > "$C/autostart/localsearch-3.desktop"
fi

mkdir -p "$C/systemd/user/omarchy-sleep-lock.service.d"
cat > "$C/systemd/user/omarchy-sleep-lock.service.d/benzo-hyprland-only.conf" <<'EOF'
# benzo: Omarchy's lock-before-suspend talks to the Omarchy shell, which only
# runs in the Hyprland session (Plasma locks the screen itself).
[Unit]
ConditionEnvironment=XDG_CURRENT_DESKTOP=Hyprland
EOF
mkdir -p "$C/systemd/user/omarchy-fcitx5.service.d"
cat > "$C/systemd/user/omarchy-fcitx5.service.d/benzo-hyprland-only.conf" <<'EOF'
# benzo: in KDE Plasma, KWin starts Fcitx itself (kwinrc [Wayland] InputMethod),
# which gives it the Wayland input method frontend; this service is for Hyprland.
[Unit]
ConditionEnvironment=XDG_CURRENT_DESKTOP=Hyprland
EOF
systemctl --user daemon-reload

echo "ok: user setup ready for Plasma"
