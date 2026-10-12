#!/bin/bash
# Put this desktop setup back onto an Omarchy system (fresh install or after a
# reset). Existing files are kept as <file>.pre-restore. Log out and back in
# when it is done.
set -euo pipefail
cd "$(dirname "$0")"
REPO=$PWD
H=$HOME

echo "==> packages"
sudo pacman -S --needed --noconfirm $(grep -v '^#' packages.txt | xargs)

echo "==> files"
cd "$REPO/home"
find . -type f | while read -r f; do
  f=${f#./}
  if [[ -e $H/$f ]] && ! cmp -s "$f" "$H/$f"; then
    cp -a "$H/$f" "$H/$f.pre-restore"
  fi
  mkdir -p "$H/$(dirname "$f")"
  cp -a "$f" "$H/$f"
done
cd "$REPO"
mkdir -p "$H/Asztal"
xdg-user-dirs-update --set DESKTOP "$H/Asztal"

echo "==> winsnap plugin"
make -C "$H/.local/src/winsnap" -B
mkdir -p "$H/.local/lib/hyprland"
make -C "$H/.local/src/winsnap" install

echo "==> hyprbars plugin (upstream + our patch)"
HB=$H/.local/src/hyprland-plugins
if [[ ! -d $HB/.git ]]; then
  git clone https://github.com/hyprwm/hyprland-plugins "$HB"
fi
git -C "$HB" checkout --quiet -- hyprbars          # drop old local changes
git -C "$HB" checkout --quiet "$(cat patches/hyprbars.base)"
git -C "$HB" apply "$REPO/patches/hyprbars.patch"
cp -a patches/hyprbars-new/* "$HB/hyprbars/"
make -C "$HB/hyprbars"
cp "$HB/hyprbars/hyprbars.so" "$H/.local/lib/hyprland/hyprbars.so.new"
mv -f "$H/.local/lib/hyprland/hyprbars.so.new" "$H/.local/lib/hyprland/hyprbars.so"
echo "$(pkg-config --modversion hyprland)-$(stat -c %Y /usr/include/hyprland/src/version.h)" >"$H/.local/state/hyprland-plugins.version"

echo "==> desktop settings"
gsettings set org.gnome.desktop.wm.preferences button-layout 'appmenu:minimize,maximize,close'
xdg-mime default omawrite.desktop text/plain text/markdown text/x-markdown

echo "==> services and theme"
chmod +x "$H"/.local/bin/{material-you,material-you-watch,benzo-files,benzo-app-update,nvidia-run}
systemctl --user daemon-reload
systemctl --user enable --now material-you-watch.service
material-you || omarchy theme set material-you

echo
echo "Done. Log out and back in so Hyprland loads the plugins."
