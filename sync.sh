#!/bin/bash
# Copy the live desktop setup from $HOME into this repo (home/ mirrors $HOME).
# Run it after changing anything, then commit:  ./sync.sh && git add -A && git commit
set -euo pipefail
cd "$(dirname "$0")"
REPO=$PWD
H=$HOME

files=(
  # Hyprland: window management, title bars, snapping, Alt+Tab, GPU fix, monitors
  .config/hypr/hyprland.lua
  .config/hypr/autostart.lua
  .config/hypr/bindings.lua
  .config/hypr/input.lua
  .config/hypr/looknfeel.lua
  .config/hypr/monitors.lua
  .config/hypr/gpu.lua
  .config/hypr/titlebars.lua
  .config/hypr/windows-style.lua
  .config/hypr/window-memory.lua
  .config/hypr/gestures.lua
  .config/hypr/minimize-anim.lua
  .config/hypr/winsnap.lua
  .config/hypr/alttab.lua
  .config/hypr/windows-keys.lua
  # Omarchy shell: bar layout, plugins list, idle
  .config/omarchy/shell.json
  .config/omarchy/shell.toml               # shell font size
  # hooks: Material You GTK colors, rebuild plugins after updates
  .config/omarchy/hooks/theme-set.d/material-you-gtk
  .config/omarchy/hooks/post-update.d/rebuild-hyprland-plugins
  # browsers, GTK, desktop folder, wallpaper watcher
  .config/brave-flags.conf
  .config/chromium-flags.conf
  .config/gtk-3.0/gtk.css
  .config/gtk-4.0/gtk.css
  .config/gtk-3.0/settings.ini
  .config/gtk-4.0/settings.ini
  .config/mimeapps.list
  .config/user-dirs.dirs
  .config/xdg-terminals.list               # Ghostty is the default terminal
  .config/systemd/user/material-you-watch.service
  # second desktop (KDE Plasma, see plasma/): keep secrets in the GNOME keyring,
  # no file indexers, Omarchy's sleep lock only in Hyprland
  .config/kwalletrc
  .config/baloofilerc
  .config/autostart/localsearch-3.desktop
  .config/autostart/org.fcitx.Fcitx5.desktop        # valid Hidden overrides: GNOME ignored the bare ones
  .config/autostart/limine-snapper-notify.desktop
  .config/autostart/print-applet.desktop
  .config/systemd/user/omarchy-sleep-lock.service.d/benzo-hyprland-only.conf
  .config/systemd/user/omarchy-fcitx5.service.d/benzo-hyprland-only.conf
  # KDE Plasma made to look like Omarchy (plasma/benzo-plasma-setup, -layout)
  .config/plasma-workspace/env/50-benzo-gpu.sh   # Plasma on the RTX 3060 too
  .config/kwinrc
  .config/kglobalshortcutsrc
  .config/kdeglobals
  .config/kxkbrc                                 # Hungarian keyboard in Plasma
  .config/fcitx5/profile
  .config/kcminputrc
  .config/kscreenlockerrc
  .config/plasmashellrc
  .config/plasma-org.kde.plasma.desktop-appletsrc
  .local/share/color-schemes/Benzo.colors
  # scripts
  .local/bin/material-you
  .local/bin/material-you-watch
  .local/bin/benzo-files
  .local/bin/benzo-smb                      # network place widget (Samba)
  .local/bin/benzo-gpu                      # desktop GPU switch (nvidia / intel)
  .local/bin/benzo-wallpaper                # desktop menu: wallpaper picker that applies
  .local/bin/benzo-theme                    # desktop menu: theme picker that applies
  .config/uwsm/env.d/50-benzo-gpu           # runs Hyprland on the RTX 3060
  .config/benzo/gpu                         # the chosen desktop GPU
  .local/bin/benzo-app-update
  .local/bin/nvidia-run                     # games on the RTX 3060
  .local/share/applications/steam.desktop   # Steam through nvidia-run
  .local/share/applications/tlauncher.desktop
  # Files (nautilus) right-click entries
  .local/share/nautilus-python/extensions/benzo_menu.py
  # winsnap plugin source (window snapping)
  .local/src/winsnap/main.cpp
  .local/src/winsnap/Makefile
  # dock pins and desktop icon positions
  .local/state/benzo-dock/pins.json
  .local/state/benzo-dock/desktop.json
  .local/state/benzo-dock/folder-colors.json
  .local/state/benzo-dock/widgets.json
)

# whole directories (backups like *.bak*, *.orig are left out)
dirs=(
  .config/omarchy/plugins/benzo.dock   # dock, desktop, Alt+Tab, snap assist/layouts, quick settings
  .config/omarchy/plugins/benzo.bar    # corner tray bar (clone of omarchy.bar)
  .config/omarchy/themes/material-you  # generated Material You theme
  .config/omarchy/backgrounds          # own wallpapers
  .local/state/benzo-dock/notes        # note widgets' text
  .config/omarchy/plugins/benzo.taskbar # first taskbar attempt (disabled, replaced by benzo.dock)
  .config/ghostty                      # terminal settings
)

rm -rf "$REPO/home"
mkdir -p "$REPO/home"

for f in "${files[@]}"; do
  [[ -e $H/$f ]] || { echo "missing: $f" >&2; continue; }
  mkdir -p "$REPO/home/$(dirname "$f")"
  cp -a "$H/$f" "$REPO/home/$f"
done

for d in "${dirs[@]}"; do
  [[ -d $H/$d ]] || { echo "missing: $d" >&2; continue; }
  mkdir -p "$REPO/home/$d"
  rsync -a --exclude '*.bak*' --exclude '*.orig' --exclude '*.new' "$H/$d/" "$REPO/home/$d/"
done

# desktop shortcuts (app icons on the desktop), not the user's files
mkdir -p "$REPO/home/Asztal"
find "$H/Asztal" -maxdepth 1 -name '*.desktop' -exec cp -a {} "$REPO/home/Asztal/" \;

# hyprbars: our changes as a patch on top of the upstream commit
HB=$H/.local/src/hyprland-plugins
mkdir -p "$REPO/patches/hyprbars-new"
git -C "$HB" rev-parse HEAD >"$REPO/patches/hyprbars.base"
git -C "$HB" diff -- hyprbars >"$REPO/patches/hyprbars.patch"
cp -a "$HB/hyprbars/csd.cpp" "$HB/hyprbars/csd.hpp" "$REPO/patches/hyprbars-new/"

# settings that live outside files
{
  echo "gtk-theme=$(gsettings get org.gnome.desktop.interface gtk-theme)"
  echo "icon-theme=$(gsettings get org.gnome.desktop.interface icon-theme)"
  echo "color-scheme=$(gsettings get org.gnome.desktop.interface color-scheme)"
  echo "button-layout=$(gsettings get org.gnome.desktop.wm.preferences button-layout)"
  echo "text-editor=$(xdg-mime query default text/plain)"
  echo "omarchy-theme=$(cat "$H/.local/state/omarchy/current/theme.name" 2>/dev/null)"
} >"$REPO/settings.txt"

echo "synced into $REPO"
