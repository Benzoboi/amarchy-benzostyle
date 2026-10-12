# Windows-style right-click entries for Files (nautilus-python):
#   Send to desktop (shortcut), Pin to taskbar, Open in terminal, Compress to
#   ZIP, Extract here, Set as wallpaper, New text document.
import os
import shutil
import subprocess
from urllib.parse import unquote, urlparse

import gi

gi.require_version("Nautilus", "4.1")
from gi.repository import GObject, Nautilus  # noqa: E402

HOME = os.path.expanduser("~")
DESKTOP = os.path.join(HOME, "Asztal")
ARCHIVES = (".zip", ".tar", ".tar.gz", ".tgz", ".tar.xz", ".txz", ".tar.bz2", ".tbz2", ".tar.zst", ".7z", ".rar", ".gz", ".xz")
IMAGES = (".png", ".jpg", ".jpeg", ".webp", ".bmp", ".gif")


def path_of(item):
    uri = item.get_uri()
    return unquote(urlparse(uri).path) if uri.startswith("file://") else None


def free_name(path):
    if not os.path.lexists(path):
        return path
    root, ext = os.path.splitext(path)
    if root.endswith(".tar"):
        root, ext = root[:-4], ".tar" + ext
    n = 2
    while os.path.lexists(f"{root} ({n}){ext}"):
        n += 1
    return f"{root} ({n}){ext}"


def run(argv, cwd=None):
    subprocess.Popen(argv, cwd=cwd, start_new_session=True)


def item(name, label, icon, callback, *args):
    menu = Nautilus.MenuItem(name=name, label=label, icon=icon)
    menu.connect("activate", lambda *_: callback(*args))
    return menu


class BenzoMenu(GObject.GObject, Nautilus.MenuProvider):
    # ---- actions ----

    def send_to_desktop(self, paths):
        os.makedirs(DESKTOP, exist_ok=True)
        for p in paths:
            if os.path.dirname(os.path.abspath(p)) == DESKTOP:
                continue
            os.symlink(p, free_name(os.path.join(DESKTOP, os.path.basename(p))))

    def pin(self, paths):
        for p in paths:
            run(["omarchy-shell", "-q", "benzodock", "pinPath", p, "true" if os.path.isdir(p) else "false"])

    def open_terminal(self, folder):
        run(["uwsm-app", "--", "xdg-terminal-exec"], cwd=folder)

    def compress(self, paths):
        folder = os.path.dirname(paths[0])
        if len(paths) == 1:
            base = os.path.basename(paths[0])
            if os.path.isfile(paths[0]):
                base = os.path.splitext(base)[0]
        else:
            base = "Archívum"
        target = free_name(os.path.join(folder, base + ".zip"))
        run(["zip", "-r", "-q", target] + [os.path.basename(p) for p in paths], cwd=folder)

    def extract(self, paths):
        for p in paths:
            name = os.path.basename(p)
            for ext in sorted(ARCHIVES, key=len, reverse=True):
                if name.lower().endswith(ext):
                    name = name[: -len(ext)]
                    break
            target = free_name(os.path.join(os.path.dirname(p), name))
            os.makedirs(target)
            # an archive holding a single folder doesn't get a folder in a folder
            script = (
                'bsdtar -xf "$1" -C "$2" || exit; set -- "$2"/* "$2"/.[!.]*; '
                '[ -e "$2" ] || [ ! -d "$1" ] && exit; '
                'inner="$1"; tmp="$(dirname "$inner")/.benzo-extract-$$"; mv "$inner" "$tmp" && '
                'find "$tmp" -mindepth 1 -maxdepth 1 -exec mv -t "$(dirname "$tmp")" {} + && rmdir "$tmp"'
            )
            run(["sh", "-c", script, "sh", p, target])

    def set_wallpaper(self, path):
        theme = open(os.path.join(HOME, ".local/state/omarchy/current/theme.name")).read().strip() or "material-you"
        folder = os.path.join(HOME, ".config/omarchy/backgrounds", theme)
        os.makedirs(folder, exist_ok=True)
        target = os.path.join(folder, os.path.basename(path))
        shutil.copy2(path, target)
        run(["omarchy", "theme", "bg", "set", target])

    def new_text(self, folder):
        target = free_name(os.path.join(folder, "Új szöveges dokumentum.txt"))
        open(target, "w").close()
        run(["uwsm-app", "--", "omawrite", target])

    # ---- menus ----

    def get_file_items(self, files):
        paths = [p for p in (path_of(f) for f in files) if p]
        if not paths:
            return []
        items = [
            item("Benzo::desktop", "Küldés az asztalra (parancsikon)", "user-desktop", self.send_to_desktop, paths),
            item("Benzo::pin", "Rögzítés a tálcán", "view-pin", self.pin, paths),
            item("Benzo::zip", "Tömörítés ZIP-be", "package-x-generic", self.compress, paths),
        ]
        if len(paths) == 1 and os.path.isdir(paths[0]):
            items.insert(0, item("Benzo::terminal", "Megnyitás terminálban", "utilities-terminal", self.open_terminal, paths[0]))
        if all(p.lower().endswith(ARCHIVES) for p in paths):
            items.append(item("Benzo::extract", "Kicsomagolás ide", "extract-archive", self.extract, paths))
        if len(paths) == 1 and paths[0].lower().endswith(IMAGES):
            items.append(item("Benzo::wallpaper", "Beállítás háttérképként", "preferences-desktop-wallpaper", self.set_wallpaper, paths[0]))
        return items

    def get_background_items(self, folder):
        path = path_of(folder)
        if not path:
            return []
        return [
            item("Benzo::bg-terminal", "Megnyitás terminálban", "utilities-terminal", self.open_terminal, path),
            item("Benzo::bg-text", "Új szöveges dokumentum", "text-x-generic", self.new_text, path),
        ]
