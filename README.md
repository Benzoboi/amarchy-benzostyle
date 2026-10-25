# benzo-desktop

Windows-szerű asztal Omarchy (Hyprland) alatt: tálca, kis tálca a sarokban,
asztali ikonok, Windows-os ablakkezelés és Material You téma. Ez a tároló
mindent tartalmaz, ami ehhez a beállításhoz kell.

- `home/`: a fájlok pontosan azon a helyen, ahol a `$HOME`-ban vannak
- `patches/`: a hyprbars (címsor plugin) módosításai az eredeti verzióhoz képest
- `sync.sh`: a gépen lévő aktuális állapotot bemásolja ide
- `restore.sh`: mindent visszaállít egy (új) Omarchy rendszeren
- `packages.txt`: a szükséges extra csomagok
- `settings.txt`: a fájlokon kívüli beállítások (GTK-téma, ikonok, Omarchy téma)

## Mentés és visszaállítás

Változtatás után a mentés:

```
cd ~/benzo-desktop
./sync.sh
git add -A && git commit -m "leírás a változásról"
```

Visszaállítás (például újratelepítés után, friss Omarchy-n):

```
git clone git@github.com:Wexemm/amarchy-benzostyle.git ~/benzo-desktop
cd ~/benzo-desktop && ./restore.sh
```

majd ki- és bejelentkezés. A script telepíti a csomagokat (`packages.txt`,
AUR: `packages-aur.txt`), visszamásolja a fájlokat, lefordítja a két Hyprland
plugint, beállítja a GTK-témát, az ikonokat, a Material You témát és a
NordVPN-t. Kézzel kell utána:
- TLauncher: a `.deb` újratelepítése (a program maga nincs a tárolóban)
- `nordvpn login`, és bejelentkezés a `claude` parancsba (Claude widget)
- Steam → CS2 → Tulajdonságok → Indítási beállítások:
  `SDL_VIDEO_DRIVER=wayland gamemoderun %command%` (natív Wayland: X11-módban
  a játékban nem mozdul a nézet az egérrel; GameMode)
- a hálózati hely widget jelszava (a kulcstartóban van, nem a tárolóban)
- a saját fájlok (képek, dokumentumok az Asztalon): ezek nincsenek benne

Egy korábbi állapothoz így térhetsz vissza: `git log`, majd
`git checkout <commit> -- home && ./restore.sh`.

## Mi micsoda

### Ablakkezelés (Hyprland, `~/.config/hypr/`)
- `windows-style.lua`: minden ablak lebegő, átméretezhető a széleken és a
  sarkokon, az új ablakok középen nyílnak; a fókusz kattintásra vált, nem
  ugrik az egér; a rákattintott és az új ablak legfelülre kerül; a
  minimalizált ablakok munkaterülete soha nem nyílik ki (a fókuszt kapó
  minimalizált ablak visszajön)
- `titlebars.lua`: Windows-os címsor (– □ ×) animált hoverrel, a színek a
  témából jönnek; a □ fölött megállva Snap elrendezések
- `winsnap.lua` + `~/.local/src/winsnap/`: a winsnap plugin (2.0). Ablak a
  szélre húzva fél képernyőre, sarokba húzva negyedre, felülre húzva teljes
  méretre ugrik, előnézettel; két monitor közös szélén is (ott a kurzor
  megáll egy kicsit, tovább tolva átmegy). Super+nyilak, Super+Shift+Bal/Jobb
  (másik monitorra, megtartja a teljes méretet / félképernyőt); Snap Assist.
  A teljes méret eltakar mindent, szögletes sarokkal, és a széleinél nem
  méretezhető. Mint Windows 11-en: a nem snappelt ablak megfogva soha nem
  változik; a snappelt / teljes méretű ablak elhúzva visszakapja a régi
  méretét (a címsor ugyanott marad az egér alatt). Ha a régi méret nem
  használható (300×250-nél kisebb maradvány, vagy húzásnál majdnem a teljes
  képernyő), a képernyő 70%×75%-át kapja; csak 5 px elmozdulás után indul a húzás (a dupla
  kattintás remegéssel sem húzás). Az appok saját – és □ gombja is ezt
  használja; teljes képernyőből (F11, videó) kilépve megmarad az előző állapot.
  Ablakmemória: minden app ott és akkora méretben nyílik, ahol bezárták
  (maximalizálva, ha úgy zárták), már megjelenéskor, ugrás nélkül; a
  párbeszédablakok a saját méretükön nyílnak.
  A plugin mindig a valódi méretből tudja, hogy egy ablak snappelt-e, így az
  állapota sosem avul el. Az appoknak is megmondja, maximalizáltak-e (a
  Hyprland magától mindenkinek azt mondja, hogy igen, és ettől a Brave
  maximalizálás gombja és dupla kattintása csak minden második-harmadik
  alkalommal működött).
- `alttab.lua`: Alt+Tab a legutóbb használt ablakok élő előnézetével
- `windows-keys.lua`: Win+Tab feladatnézet, Win+N értesítések + naptár, Win (önmagában) Start menü, Win+V vágólap, Win+Shift+S
  képkivágás, Win+E fájlkezelő, Ctrl+Shift+Esc feladatkezelő
- `bindings.lua`: Super+A, a gyorsbeállítások panel
- `monitors.lua`: a HDMI-s monitor balra, a laptop kijelzője jobbra
- `~/.config/uwsm/env.d/50-benzo-gpu` + `~/.local/bin/benzo-gpu`: az egész asztal
  az RTX 3060-on fut (a HDMI is arra van kötve, így a játékoknál nincs
  Intel↔NVIDIA másolás). Visszaváltás: `benzo-gpu intel`, majd ki- és
  bejelentkezés. Ha bejelentkezés után fekete a kép: Ctrl+Alt+F3, belépés,
  `benzo-gpu intel`, újraindítás.
- `gpu.lua`: hibrid Intel+NVIDIA laptop, az Intel végzi a videódekódolást
  (javítja a YouTube-akadást)
- `looknfeel.lua`: 16 px-es lekerekítés, vékony keret
- `autostart.lua`: a hyprbars és a winsnap betöltése induláskor

### Omarchy shell (`~/.config/omarchy/`)
- `plugins/benzo.dock/`
  - `Dock.qml`: tálca középen; nem foglal le sávot, az ablakok mögé is
    mehetnek a kijelző aljáig (a tálca fölöttük látszik), rögzített appokkal (fájlok és mappák is),
    átrendezés húzással, jobb klikkes menü (Új ablak, Rögzítés, Parancsikon az
    asztalra, Bezárás), ablak-előnézet hoverre, fájlok rádobása az ikonokra;
    csak teljes méretű ablaknál bújik el; ilyenkor az egeret a képernyő
    aljához víve a tálca, a bal alsó gombsor és a jobb alsó sáv együtt jön
    elő (`Peek.js` köti össze a `benzo.bar`-ral), és amíg az egér valamelyiken
    van, kint maradnak
  - `Desktop.qml`: asztali ikonok a `~/Asztal` mappából, dupla kattintás,
    húzás (a tálcára húzva rögzít), kijelölés kerettel, tömeges műveletek a
    kijelölésen, Delete, F2, Enter, Ctrl+A/C/V, jobb klikkes menük (Új mappa,
    Új szöveges dokumentum, Frissítés), mappák színezése, kép beállítása
    háttérképként, fájlok fogadása a fájlkezelőből
  - `Switcher.qml`: az Alt+Tab felülete
  - `SnapLayouts.qml`: a Snap elrendezések panel
  - widgetek: `MediaWidget` (Spotify), `ClockWidget`, `DiscordWidget`, `NordVpnWidget`,
    `WeatherWidget`, `SystemWidget` (gépterhelés), `CalendarWidget`, `NotesWidget`,
    `ClaudeWidget` (asszisztens: Claude Code a háttérben, teljes joggal – a felhasználó kérésére),
    `NetworkWidget` (hálózati hely: Samba-megosztás böngészése, megnyitás, feltöltés ráhúzással,
    másolás az asztalra, új mappa, törlés; a jelszó a GNOME kulcstartóban van, nem fájlban);
    elrendezés: `WidgetGrid.js` (cellák, ütközésmentes); hozzáadás az asztal jobb klikkes menüjéből, húzással
    mozgathatók, jobb klikkel eltávolíthatók (`~/.local/state/benzo-dock/widgets.json`)
  - `StartMenu.qml`, `AppsBlock.qml`: Start menü – a tálca felfelé kinyílik
  - `TaskView.qml`: feladatnézet (Win+Tab) – ablakok, asztalok, áthúzás
  - `PowerBar.qml`: kis tálca bal lent (zárolás, alvó mód, kijelentkezés,
    újraindítás, kikapcsolás; a kockázatos műveletek második kattintásra futnak)
  - `QuickSettings.qml`: gyorsbeállítások (Wi-Fi, Bluetooth, Ne zavarjanak,
    Éjszakai fény, Ébren tartás, Energiamód, hangerő, fényerő, akkumulátor)
  - `MenuRow.qml`: közös menüsor
- `plugins/benzo.bar/`: az Omarchy sávjának másolata. Alul, a jobb sarokban
  kis tálcaként jelenik meg, a végén gyorsbeállítások gombbal
- `shell.json`: a sáv elrendezése, a pluginok listája, a tétlenségi idők
- `themes/material-you/`: a háttérképből generált Material You téma
- `backgrounds/`: saját háttérképek
- `hooks/theme-set.d/material-you-gtk`: a GTK appok Material színei
- `hooks/post-update.d/rebuild-hyprland-plugins`: Hyprland-frissítés után
  újrafordítja a két plugint

### Egyéb
- `~/.local/bin/material-you`: Material You téma generálása a háttérképből
  (matugen)
- `~/.local/bin/material-you-watch` és
  `~/.config/systemd/user/material-you-watch.service`: háttérképváltáskor
  újragenerálja a színeket
- `~/.local/share/nautilus-python/extensions/benzo_menu.py`: fájlkezelő jobb
  klikk – Küldés az asztalra, Rögzítés a tálcán, Megnyitás terminálban,
  Tömörítés ZIP-be, Kicsomagolás ide, Beállítás háttérképként, Új szöveges dokumentum
- `~/.local/bin/nvidia-run`: programot az RTX 3060-on futtat (PRIME); a Steam és a
  TLauncher indítója ezt használja, így a játékok az NVIDIA kártyán futnak
- `~/.local/bin/benzo-smb`: a hálózati hely widget csatlakozása (gvfs) és fájlműveletei
- `~/.local/bin/benzo-files`: az asztal fájlműveletei (áthúzás, másolás,
  beillesztés), Windows-os szabályokkal, felülírás nélkül
- `~/.local/state/benzo-dock/`: a rögzített appok és az ikonpozíciók
- `~/.config/brave-flags.conf`: a Brave Wayland- és videóbeállításai
- `~/.config/gtk-3.0/gtk.css`, `gtk-4.0/gtk.css`: GTK Material színek
- `~/.config/user-dirs.dirs`: az Asztal mappa
- `~/.config/gtk-3.0/settings.ini`, `gtk-4.0/settings.ini` és a
  `button-layout` gsetting: minden appon – □ × gomb
- `~/.config/mimeapps.list`: a szöveges fájlokat az Omawrite nyitja meg
- `~/.local/state/benzo-dock/folder-colors.json`: a mappák színei
- `home/Asztal/*.desktop`: az asztali parancsikonok

### Második asztal: KDE Plasma (`plasma/`)
A Plasma az Omarchy mellett, második munkamenetként fut. Bootoláskor mindig
az Omarchy indul (az automatikus bejelentkezés marad). Kijelentkezés után a
bejelentkező képernyőn, a jelszómező alatt lehet választani a ▴ ▾ nyilakkal
vagy kattintással: **Omarchy** vagy **KDE Plasma**.
- `plasma/prepare-user.sh`: sudo nélkül fut, és az Omarchyban semmit nem
  változtat. A KWallet ki van kapcsolva, így a jelszavak a GNOME kulcstartóban
  maradnak (Samba, Brave). Plasmában nincs fájlindexelő (Baloo, localsearch).
  Az Omarchy alvás előtti zárolása csak Hyprlandben fut.
- `plasma/install-plasma.sh` (`sudo bash …`):
  - először snapper pillanatképet készít, ez a Limine menüből bootolható;
  - utána feltelepít egy karcsú Plasmát;
  - végül berakja a `benzo` bejelentkező témát
    (`/usr/share/sddm/themes/benzo`, `/etc/sddm.conf.d/zz-benzo-theme.conf`).
- `plasma/remove-plasma.sh`: mindent visszaállít.
- `plasma/sddm-theme-benzo/`: az Omarchy bejelentkező témája, kiegészítve a
  munkamenet-választóval.
- A `kde-gtk-config` szándékosan nincs feltelepítve, így a Plasma nem írja
  át a GTK beállításokat.
- Az első Plasma-bejelentkezés előtti `~/.config` mentés a
  `~/.local/state/benzo/pre-plasma-config.tar.gz` fájlban van, a fájllista a
  `pre-plasma-manifest.txt` fájlban.

## Fontos tudnivalók
- A Hyprland pluginokat működés közben **nem szabad újratölteni** (`hyprctl
  plugin unload/load`), mert összeomolhat tőle a Hyprland. Új verzió
  telepítése után jelentkezz ki és be.
- A betöltött `.so` fájlt soha ne írd felül helyben (`cp`): új fájlba kell
  másolni, és átnevezéssel cserélni (a winsnapnél erre van a `make install`).
- A `benzo.dock` és a `benzo.bar` módosításai csak `omarchy restart shell`
  után lépnek életbe.

## Tesztek

- `tests/wm/wm-e2e.sh`: az ablakkezelés teljes tesztje (129 ellenőrzés:
  megnyitás, fókusz, húzás, snap, gombok, Super+nyilak, monitorváltás,
  letálcázás, Alt+Tab, ablakmemória, párbeszédablakok, saját címsoros appok,
  Chromium, Brave, X11). Egy külön, beágyazott Hyprlandben fut két 1920x1080-as
  monitorral; a valódi asztalt és a dockot nem érinti, közben lehet dolgozni.
  `tests/wm/wm-e2e.sh snap max` csak a nevükben ezt tartalmazó teszteket
  futtatja. A frissen fordított pluginokat teszteli (`WMTEST_INSTALLED=1`: a
  telepítetteket); a `tests/wm/stage/hypr/` mappába tett Lua fájlok élesítés
  előtt kipróbálhatók (ezek felülírják a `~/.config/hypr/` megfelelőit).

- `node tests/widgetgrid.test.js`: a widget-elrendezés szabályai (17 teszt)
- `tests/widgets-e2e.sh`: valódi egérrel (virtuális pointer, `tests/vptr`)
  végigpróbálja a widgetek húzását és átméretezését egy üres munkaterületen,
  majd mindent visszaállít. Futás közben ~40 mp-ig ne nyúlj az egérhez.
