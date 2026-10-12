import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Io
import qs.Commons
import "WidgetGrid.js" as WidgetGrid

// Windows-style desktop, on a layer above the wallpaper and below every window:
//  - icons for everything in ~/Asztal (apps from .desktop files, folders, files);
//    double click opens, drag rearranges, drag onto the dock pins it
//  - right click on an icon: open, pin, rename, delete
//  - right click on the desktop: the basics (apps, terminal, new folder, ...)
//  - select with a frame or Ctrl+click; the selection drags, pins, deletes and
//    opens together (right click on it acts on all); Delete, F2, Enter,
//    Ctrl+A, Ctrl+C, Ctrl+V
//  - folders can be colored (right click on a folder)
//  - widgets (media, clock, Discord, NordVPN, weather, system, calendar, notes): "Widget hozzáadása" in the
//    desktop menu; drag to move, corner grip to resize (both snap to the icon
//    grid and never overlap another widget), right click to remove; kept in
//    widgets.json
//  - files dragged in from the file manager land here (or in a folder icon);
//    file operations go through ~/.local/bin/benzo-files
// Icon positions are kept in ~/.local/state/benzo-dock/desktop.json.
Item {
  id: desk

  required property var dock // Dock.qml root: pinning and file helpers

  readonly property string folder: Quickshell.env("HOME") + "/Asztal"
  // about 96 px wide, stretched so the columns fill the screen edge to edge
  // (the same margin on the right as on the left, no unusable strip)
  readonly property real cellW: {
    var span = (desk.mainScreen ? desk.mainScreen.width : 1920) - desk.margin * 2 + 6
    return span / Math.max(1, Math.round(span / 96))
  }
  readonly property int cellH: 106
  readonly property int margin: 14
  readonly property int iconSize: 48

  // icons live on the leftmost screen (the main one here)
  readonly property var mainScreen: {
    var list = Quickshell.screens
    var best = list.length > 0 ? list[0] : null
    for (var i = 1; i < list.length; i++) {
      if (list[i].x < best.x) best = list[i]
    }
    return best
  }

  property var positions: ({}) // file name -> { c, r }
  property var selection: ({}) // file name -> true

  // true for a moment after a window became active: the desktop layer drops
  // keyboard access so the compositor hands the keyboard to that window
  property bool releasing: false

  // a widget's text field has focus (Claude, notes): keep the keyboard even
  // when the pointer leaves the desktop
  property bool textEntry: false

  Timer {
    id: releaseTimer
    interval: 60
    onTriggered: desk.releasing = false
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      // "activewindowv2>>ADDRESS" (empty when nothing is focused)
      if (event.name === "activewindowv2" && event.data && event.data !== "," && event.data.length > 1) {
        if (desk.renaming !== "") desk.renaming = ""
        desk.textEntry = false
        desk.releasing = true
        releaseTimer.restart()
      }
    }
  }

  function isSelected(name) {
    return !!desk.selection[name]
  }

  function selectOnly(names) {
    var next = {}
    names.forEach(function(n) { next[n] = true })
    desk.selection = next
  }

  function toggleSelected(name) {
    var next = {}
    for (var k in desk.selection) next[k] = true
    if (next[name]) delete next[name]
    else next[name] = true
    desk.selection = next
  }

  // [{ name, path, isDir }] for the selected icons
  function selectedItems() {
    var out = []
    for (var i = 0; i < files.count; i++) {
      var name = files.get(i, "fileName")
      if (desk.selection[name]) out.push({ name: name, path: files.get(i, "filePath"), isDir: files.get(i, "fileIsDir") })
    }
    return out
  }

  function allNames() {
    var out = []
    for (var i = 0; i < files.count; i++) out.push(files.get(i, "fileName"))
    return out
  }

  // the folder icon a dragged icon is over (it receives the drop), "" if none
  property string dropFolder: ""

  function folderAt(cell, exclude) {
    for (var i = 0; i < files.count; i++) {
      var name = files.get(i, "fileName")
      if (exclude[name] || !files.get(i, "fileIsDir")) continue
      var c = desk.cells[name]
      if (c && c.c === cell.c && c.r === cell.r) return name
    }
    return ""
  }

  function pathOf(name) {
    for (var i = 0; i < files.count; i++) {
      if (files.get(i, "fileName") === name) return files.get(i, "filePath")
    }
    return ""
  }

  function fileOp(argv) {
    Util.execArgv(["benzo-files"].concat(argv))
  }

  function dropUrls(dir, urls) {
    var list = []
    for (var i = 0; i < urls.length; i++) list.push(String(urls[i]))
    if (list.length > 0) desk.fileOp(["drop", dir].concat(list))
  }

  function handleKey(event) {
    var ctrl = event.modifiers & Qt.ControlModifier
    var items = desk.selectedItems()
    if (event.key === Qt.Key_Delete) {
      items.forEach(function(it) { desk.trash(it.path) })
    } else if (event.key === Qt.Key_F2 && items.length === 1) {
      desk.renaming = items[0].name
    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
      items.forEach(function(it) { desk.open(it.name, it.path, it.isDir) })
    } else if (ctrl && event.key === Qt.Key_A) {
      desk.selectOnly(desk.allNames())
    } else if (ctrl && event.key === Qt.Key_C && items.length > 0) {
      desk.fileOp(["copy"].concat(items.map(function(it) { return it.path })))
    } else if (ctrl && event.key === Qt.Key_V) {
      desk.fileOp(["paste", desk.folder])
    } else if (event.key === Qt.Key_Escape) {
      desk.selection = {}
    } else {
      return
    }
    event.accepted = true
  }
  property string renaming: ""
  property string pendingRename: "" // new folder: rename once it shows up
  property string pendingSelect: "" // new file: select once it shows up

  readonly property var desktopActions: [
    { label: "Alkalmazások", glyph: "󰀻", cmd: "omarchy-menu toggle apps" },
    { label: "Terminál megnyitása", glyph: "", cmd: "uwsm-app -- xdg-terminal-exec" },
    { label: "Fájlkezelő", glyph: "󰉋", cmd: "uwsm-app -- nautilus --new-window" },
    { label: "Feladatkezelő", glyph: "󰍛", cmd: "uwsm-app -- missioncenter" },
    { separator: true },
    { label: "Új mappa", glyph: "󰉗", run: function() { desk.newFolder() } },
    { label: "Új szöveges dokumentum", glyph: "󰈙", run: function() { desk.newTextDocument() } },
    { label: "Frissítés", glyph: "󰑐", run: function() { desk.refresh() } },
    { label: "Widget hozzáadása", glyph: "󰕮", submenu: "widgets" },
    { label: "Asztal megnyitása", glyph: "󰇄", run: function() { desk.dock.openPath(desk.folder, true) } },
    { separator: true },
    { label: "Háttérkép módosítása", glyph: "󰸉", cmd: "benzo-wallpaper" },
    { label: "Téma", glyph: "󰏘", cmd: "benzo-theme" },
    { label: "Kijelző beállításai", glyph: "󰍹", cmd: "omarchy-shell omarchy.monitor open" },
    { separator: true },
    { label: "Beállítások", glyph: "󰒓", cmd: "omarchy-menu toggle root" }
  ]

  // ---- files ------------------------------------------------------------------

  // bumps on any change in the folder (renames keep the count the same)
  property int revision: 0

  Connections {
    target: files
    function onRowsInserted() { desk.revision++ }
    function onRowsRemoved() { desk.revision++ }
    function onDataChanged() { desk.revision++ }
    function onModelReset() { desk.revision++ }
  }

  FolderListModel {
    id: files
    folder: "file://" + desk.folder
    showDirsFirst: true
    showHidden: false
    sortField: FolderListModel.Name
  }

  FileView {
    id: positionsFile
    path: Quickshell.env("HOME") + "/.local/state/benzo-dock/desktop.json"
    printErrors: false
    onLoaded: {
      try {
        desk.positions = JSON.parse(text())
      } catch (e) {
        desk.positions = {}
      }
    }
  }

  function savePositions() {
    positionsFile.setText(JSON.stringify(desk.positions, null, 2) + "\n")
  }

  function entryIdOf(name) {
    return /\.desktop$/.test(name) ? name.replace(/\.desktop$/, "") : ""
  }

  function labelOf(name) {
    var id = desk.entryIdOf(name)
    var entry = id ? DesktopEntries.byId(id) : null
    return entry && entry.name ? entry.name : (id || name)
  }

  function iconOf(name, path, isDir) {
    var id = desk.entryIdOf(name)
    if (id) {
      var entry = DesktopEntries.byId(id)
      var icon = Quickshell.iconPath(entry && entry.icon ? entry.icon : id, true)
      return icon.length > 0 ? icon : Quickshell.iconPath("application-x-executable", true)
    }
    return desk.dock.fileIcon(path, isDir)
  }

  function open(name, path, isDir) {
    var id = desk.entryIdOf(name)
    if (id && DesktopEntries.byId(id)) Util.execArgv(["uwsm-app", "--", "gtk-launch", id])
    else if (id) Util.execArgv(["gio", "launch", path])
    else desk.dock.openPath(path, isDir)
  }

  function pin(name, path, isDir) {
    var id = desk.entryIdOf(name)
    if (id && DesktopEntries.byId(id)) desk.dock.pinEntry(id)
    else desk.dock.pinPath(path, isDir)
  }

  function rows() {
    var h = desk.mainScreen ? desk.mainScreen.height : 1080
    return Math.max(1, Math.floor((h - desk.margin * 2 - 64) / desk.cellH))
  }

  // Saved positions first, then the rest top-down, left to right (like Windows).
  // grid cells covered by widgets ("c,r" -> true): icons stay out of them
  readonly property var widgetCells: WidgetGrid.widgetCells(desk.widgets, "")

  readonly property var cells: {
    var count = files.count
    var rev = desk.revision
    var saved = desk.positions
    var rows = desk.rows()
    var taken = {}
    for (var wc in desk.widgetCells) taken[wc] = true
    var out = {}
    var i, name
    for (i = 0; i < count; i++) {
      name = files.get(i, "fileName")
      var p = saved[name]
      if (p && p.r < rows && !taken[p.c + "," + p.r]) {
        out[name] = p
        taken[p.c + "," + p.r] = true
      }
    }
    var c = 0, r = 0
    for (i = 0; i < count; i++) {
      name = files.get(i, "fileName")
      if (out[name]) continue
      while (taken[c + "," + r]) {
        r++
        if (r >= rows) { r = 0; c++ }
      }
      out[name] = { c: c, r: r }
      taken[c + "," + r] = true
    }
    return out
  }

  function cellAt(x, y) {
    return {
      c: Math.max(0, Math.min(desk.grid.cols - 1, Math.round((x - desk.margin) / desk.cellW))),
      r: Math.max(0, Math.min(desk.rows() - 1, Math.round((y - desk.margin) / desk.cellH)))
    }
  }

  // Move an icon to a cell; an icon already there swaps places.
  function moveTo(name, cell) {
    if (desk.widgetCells[cell.c + "," + cell.r]) return // a widget is there
    var next = {}
    for (var k in desk.cells) next[k] = desk.cells[k]
    var from = next[name]
    for (var other in next) {
      if (other !== name && next[other].c === cell.c && next[other].r === cell.r) next[other] = from
    }
    next[name] = cell
    desk.positions = next
    desk.savePositions()
  }

  // dragging one of several selected icons moves the whole selection
  property bool groupDrag: false
  property real groupDx: 0
  property real groupDy: 0
  // right after a group drop: the followers jump straight to their new cells
  // (no slide back from the old ones)
  property bool groupSettling: false

  Timer {
    id: settleTimer
    interval: 30
    onTriggered: desk.groupSettling = false
  }

  function selectionCount() {
    return Object.keys(desk.selection).length
  }

  // Shift the selected icons by (dc, dr) cells; icons in the way move to free cells.
  function moveGroup(names, dc, dr) {
    if (dc === 0 && dr === 0) return
    for (var i = 0; i < names.length; i++) {
      var from = desk.cells[names[i]]
      if (from && desk.widgetCells[(from.c + dc) + "," + (from.r + dr)]) return // a widget is in the way
    }
    var rows = desk.rows()
    var cur = desk.cells
    var moving = {}
    names.forEach(function(n) { moving[n] = true })
    var next = {}
    var taken = {}
    names.forEach(function(n) {
      var c = cur[n] || { c: 0, r: 0 }
      var cell = { c: Math.max(0, c.c + dc), r: Math.max(0, Math.min(rows - 1, c.r + dr)) }
      next[n] = cell
      taken[cell.c + "," + cell.r] = true
    })
    var bumped = []
    for (var k in cur) {
      if (moving[k]) continue
      if (taken[cur[k].c + "," + cur[k].r]) bumped.push(k)
      else {
        next[k] = cur[k]
        taken[cur[k].c + "," + cur[k].r] = true
      }
    }
    var c = 0, r = 0
    bumped.forEach(function(k) {
      while (taken[c + "," + r]) {
        r++
        if (r >= rows) { r = 0; c++ }
      }
      next[k] = { c: c, r: r }
      taken[c + "," + r] = true
    })
    desk.positions = next
    desk.savePositions()
  }

  function rename(oldName, newName) {
    desk.renaming = ""
    newName = String(newName).trim()
    if (newName === "" || newName === oldName || newName.indexOf("/") !== -1) return
    var next = {}
    for (var k in desk.cells) next[k] = desk.cells[k]
    next[newName] = next[oldName]
    delete next[oldName]
    desk.positions = next
    desk.savePositions()
    if (desk.colors[oldName]) {
      var color = desk.colors[oldName]
      desk.setFolderColor([oldName], "")
      desk.setFolderColor([newName], color)
    }
    Util.execArgv(["mv", "-n", "--", desk.folder + "/" + oldName, desk.folder + "/" + newName])
  }

  function newFolder() {
    var names = {}
    for (var i = 0; i < files.count; i++) names[files.get(i, "fileName")] = true
    var name = "Új mappa"
    for (var n = 2; names[name]; n++) name = "Új mappa (" + n + ")"
    desk.pendingRename = name
    Util.execArgv(["mkdir", "-p", "--", desk.folder + "/" + name])
  }

  function isImage(path) {
    return /\.(png|jpe?g|webp|bmp|gif)$/i.test(path)
  }

  // Copy the image next to the theme's backgrounds first, so the wallpaper
  // survives deleting the file from the desktop; the Material You colors follow.
  function setWallpaper(path) {
    var dir = Quickshell.env("HOME") + "/.config/omarchy/backgrounds/" + (desk.themeName || "material-you")
    var target = dir + "/" + path.split("/").pop()
    Util.execArgv(["sh", "-c", 'mkdir -p "$1" && cp -f -- "$2" "$3" && omarchy theme bg set "$3"', "sh", dir, path, target])
  }

  property string themeName: ""

  FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/current/theme.name"
    watchChanges: true
    printErrors: false
    onLoaded: desk.themeName = text().trim()
    onFileChanged: reload()
  }

  function uniqueName(base, ext) {
    var names = {}
    for (var i = 0; i < files.count; i++) names[files.get(i, "fileName")] = true
    var name = base + ext
    for (var n = 2; names[name]; n++) name = base + " (" + n + ")" + ext
    return name
  }

  // Like Windows: a new empty text file on the desktop, opened in Omawrite.
  function newTextDocument() {
    var name = desk.uniqueName("Új szöveges dokumentum", ".txt")
    var path = desk.folder + "/" + name
    desk.pendingSelect = name
    Util.execArgv(["sh", "-c", ': > "$1" && exec uwsm-app -- omawrite "$1"', "sh", path])
  }

  // Re-read the folder, positions and folder colors.
  function refresh() {
    files.folder = ""
    files.folder = "file://" + desk.folder
    positionsFile.reload()
    colorsFile.reload()
    desk.revision++
  }

  // ---- widgets ----
  // Widgets sit on the icon grid, stored in cells: { id, type, c, r, cols,
  // rows, config? }. The layout rules live in WidgetGrid.js (unit tested):
  // a widget dropped on a taken spot goes back where it was, a resize stops
  // at the first neighbour, and nothing ever changes another widget.

  readonly property var widgetTypes: [
    { type: "media", label: "Zenelejátszó (Spotify)", glyph: "󰎆" },
    { type: "clock", label: "Óra", glyph: "󰥔" },
    { type: "discord", label: "Discord szerver", glyph: "󰙯" },
    { type: "nordvpn", label: "NordVPN", glyph: "󰖂" },
    { type: "weather", label: "Időjárás", glyph: "󰖐" },
    { type: "system", label: "Gépterhelés", glyph: "󰍛" },
    { type: "calendar", label: "Naptár", glyph: "󰃭" },
    { type: "notes", label: "Jegyzet", glyph: "󰎚" },
    { type: "claude", label: "Claude asszisztens", glyph: "✳" },
    { type: "smb", label: "Hálózati hely (Samba)", glyph: "󰒍" },
    { type: "search", label: "Google keresés", glyph: "󰍉" }
  ]
  readonly property var widgetFiles: ({
    media: "MediaWidget.qml", clock: "ClockWidget.qml", discord: "DiscordWidget.qml", nordvpn: "NordVpnWidget.qml",
    weather: "WeatherWidget.qml", system: "SystemWidget.qml", calendar: "CalendarWidget.qml", notes: "NotesWidget.qml",
    claude: "ClaudeWidget.qml", smb: "NetworkWidget.qml", search: "SearchWidget.qml"
  })
  readonly property var widgetMinCells: ({ media: [3, 2], clock: [2, 1], discord: [3, 3], nordvpn: [3, 2],
    weather: [3, 2], system: [3, 2], calendar: [3, 3], notes: [2, 2], claude: [3, 3], smb: [3, 3], search: [3, 1] })
  readonly property var widgetDefaultCells: ({ media: [4, 2], clock: [3, 1], discord: [3, 4], nordvpn: [3, 3],
    weather: [3, 2], system: [3, 2], calendar: [3, 3], notes: [3, 3], claude: [4, 5], smb: [4, 4], search: [4, 2] })

  property var widgets: []

  // the usable grid: full columns of the main screen, rows above the dock
  readonly property var grid: ({
    cols: Math.round(((desk.mainScreen ? desk.mainScreen.width : 1920) - desk.margin * 2 + 6) / desk.cellW),
    rows: desk.rows()
  })

  // icon cells (to keep widgets off them)
  readonly property var iconCells: {
    var out = {}
    for (var name in desk.cells) out[desk.cells[name].c + "," + desk.cells[name].r] = true
    return out
  }

  function cellX(c) { return desk.margin + c * desk.cellW }
  function cellY(r) { return desk.margin + r * desk.cellH }
  function spanW(cols) { return cols * desk.cellW - 6 }
  function spanH(rows) { return rows * desk.cellH - 6 }

  FileView {
    id: widgetsFile
    path: Quickshell.env("HOME") + "/.local/state/benzo-dock/widgets.json"
    printErrors: false
    onLoaded: {
      var list = []
      try {
        list = JSON.parse(text())
      } catch (e) {
        list = []
      }
      // older pixel entries become cells
      desk.widgets = list.map(function(w) {
        var d = desk.widgetDefaultCells[w.type] || [3, 2]
        return WidgetGrid.fromPixels(w, desk.margin, desk.cellW, desk.cellH, d[0], d[1])
      })
    }
  }

  function saveWidgets() {
    widgetsFile.setText(JSON.stringify(desk.widgets, null, 2) + "\n")
  }

  function updateWidget(id, change) {
    desk.widgets = desk.widgets.map(function(w) {
      if (w.id !== id) return w
      var next = {}
      for (var k in w) next[k] = w[k]
      for (var c in change) next[c] = change[c]
      return next
    })
    desk.saveWidgets()
  }

  function widgetById(id) {
    for (var i = 0; i < desk.widgets.length; i++) {
      if (desk.widgets[i].id === id) return desk.widgets[i]
    }
    return null
  }

  function addWidget(type, x, y) {
    var size = desk.widgetDefaultCells[type] || [3, 2]
    var c = Math.max(0, Math.round((x - desk.margin) / desk.cellW))
    var r = Math.max(0, Math.round((y - desk.margin) / desk.cellH))
    var spot = WidgetGrid.nearestFree(desk.grid, desk.widgets, desk.iconCells, "", c, r, size[0], size[1])
    if (!spot) return
    desk.widgets = desk.widgets.concat([{ id: type + "-" + Date.now(), type: type, c: spot.c, r: spot.r, cols: size[0], rows: size[1] }])
    desk.saveWidgets()
  }

  function removeWidget(id) {
    desk.widgets = desk.widgets.filter(function(w) { return w.id !== id })
    desk.saveWidgets()
  }

  // per-widget settings (e.g. the Discord server ID)
  // widgets that take files dropped on them (network place): id -> function(paths)
  property var dropHandlers: ({})

  function widgetAt(cell) {
    for (var i = 0; i < desk.widgets.length; i++) {
      var w = desk.widgets[i]
      if (cell.c >= w.c && cell.c < w.c + w.cols && cell.r >= w.r && cell.r < w.r + w.rows) return w
    }
    return null
  }

  function setWidgetConfig(id, config) {
    desk.updateWidget(id, { config: config })
  }

  function widgetChoices(x, y) {
    return [{ title: "Widget hozzáadása" }].concat(desk.widgetTypes.map(function(t) {
      return { label: t.label, glyph: t.glyph, run: function() { desk.addWidget(t.type, x, y) } }
    }))
  }

  // ---- folder colors ----

  readonly property var folderColors: ["#e5534b", "#f0883e", "#e3b341", "#57ab5a", "#39c5cf", "#539bf5", "#b083f0", "#ec6cb9"]
  property var colors: ({}) // folder name -> color

  FileView {
    id: colorsFile
    path: Quickshell.env("HOME") + "/.local/state/benzo-dock/folder-colors.json"
    printErrors: false
    onLoaded: {
      try {
        desk.colors = JSON.parse(text())
      } catch (e) {
        desk.colors = {}
      }
    }
  }

  function setFolderColor(names, color) {
    var next = {}
    for (var k in desk.colors) next[k] = desk.colors[k]
    names.forEach(function(n) {
      if (color) next[n] = color
      else delete next[n]
    })
    desk.colors = next
    colorsFile.setText(JSON.stringify(next, null, 2) + "\n")
  }

  function trash(path) {
    Util.execArgv(["gio", "trash", "--", path])
  }

  // ---- one layer per screen ---------------------------------------------------

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: deskWin
      required property var modelData

      readonly property bool main: desk.mainScreen !== null && modelData.name === desk.mainScreen.name
      // dropping an icon in the dock strip pins it
      readonly property real dockTop: deskWin.height - (desk.dock.dockHeight + desk.dock.bottomGap + 10)

      property bool overDock: false // an icon is being dragged over the dock strip
      property bool menuOpen: false
      property var menuItems: []
      property real menuX: 0
      property real menuY: 0
      property bool grabReady: false

      function openMenu(x, y, items) {
        deskWin.menuItems = items
        deskWin.menuX = x
        deskWin.menuY = y
        deskWin.menuOpen = true
        menu.anchor.updateAnchor()
        deskWin.grabReady = false
        grabTimer.restart()
      }

      function iconMenu(name, path, isDir) {
        var items = desk.isSelected(name) ? desk.selectedItems() : []
        var list = items.length > 1 ? bulkMenuItems(items) : iconMenuItems(name, path, isDir)
        return list.filter(function(item) { return !item.hidden })
      }

      // right click on a multi-selection: act on all of it
      function bulkMenuItems(items) {
        var n = items.length
        var folders = items.filter(function(it) { return it.isDir }).map(function(it) { return it.name })
        return [
          { title: n + " elem kijelölve" },
          { label: "Megnyitás (" + n + ")", glyph: "󰏌", run: function() { items.forEach(function(it) { desk.open(it.name, it.path, it.isDir) }) } },
          { label: "Másolás", glyph: "󰆏", run: function() { desk.fileOp(["copy"].concat(items.map(function(it) { return it.path }))) } },
          { label: "Rögzítés a tálcán (" + n + ")", glyph: "󰐃", run: function() { items.forEach(function(it) { desk.pin(it.name, it.path, it.isDir) }) } },
          { colors: true, hidden: folders.length === 0, names: folders },
          { separator: true },
          { label: "Törlés (" + n + ")", glyph: "󰆴", danger: true, run: function() { items.forEach(function(it) { desk.trash(it.path) }) } }
        ]
      }

      function iconMenuItems(name, path, isDir) {
        return [
          { label: "Megnyitás", glyph: "󰏌", run: function() { desk.open(name, path, isDir) } },
          { label: "Rögzítés a tálcán", glyph: "󰐃", run: function() { desk.pin(name, path, isDir) } },
          { label: "Beállítás háttérképként", glyph: "󰸉", hidden: !desk.isImage(path), run: function() { desk.setWallpaper(path) } },
          { colors: true, hidden: !isDir, names: [name] },
          { separator: true },
          { label: "Átnevezés", glyph: "󰑕", run: function() { desk.renaming = name } },
          { label: "Törlés", glyph: "󰆴", danger: true, run: function() {
            var items = desk.isSelected(name) ? desk.selectedItems() : [{ path: path }]
            items.forEach(function(it) { desk.trash(it.path) })
          } }
        ]
      }

      screen: modelData
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"

      WlrLayershell.namespace: "benzo-desktop"
      WlrLayershell.layer: WlrLayer.Bottom
      // Keyboard (Delete, F2, Ctrl+C...) only while the pointer is over the bare
      // desktop: moving onto any window gives the keyboard back to the apps, so
      // typing never sticks to the desktop. Exclusive while renaming.
      // With no window on screen the desktop keeps it: giving it back would make
      // Hyprland refocus the last window, a minimized one, and bring it back.
      WlrLayershell.keyboardFocus: !deskWin.main ? WlrKeyboardFocus.None
        : desk.renaming !== "" ? WlrKeyboardFocus.Exclusive
        : (deskPointer.hovered || desk.textEntry || deskWin.bare) && !desk.releasing ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

      // no window on this screen's current workspace
      readonly property bool bare: {
        var name = deskWin.modelData.name
        var mon = Hyprland.monitors.values.filter(function(m) { return m.name === name })[0]
        return !!mon && !!mon.activeWorkspace && mon.activeWorkspace.toplevels.values.length === 0
      }

      HoverHandler {
        id: deskPointer
      }

      // the bare desktop: click clears the selection, drag draws a selection frame
      MouseArea {
        id: bareDesktop
        anchors.fill: parent
        acceptedButtons: Qt.RightButton | Qt.LeftButton

        property point start
        property bool banding: false
        property var before: ({})

        onPressed: function(event) {
          keys.forceActiveFocus()
          if (desk.renaming !== "") desk.renaming = ""
          if (event.button !== Qt.LeftButton) return
          start = Qt.point(event.x, event.y)
          before = (event.modifiers & Qt.ControlModifier) ? desk.selection : {}
          banding = false
        }
        onPositionChanged: function(event) {
          if (!pressed || !(pressedButtons & Qt.LeftButton) || !deskWin.main) return
          if (!banding && Math.abs(event.x - start.x) + Math.abs(event.y - start.y) < 6) return
          banding = true
          var x1 = Math.min(start.x, event.x), x2 = Math.max(start.x, event.x)
          var y1 = Math.min(start.y, event.y), y2 = Math.max(start.y, event.y)
          band.x = x1; band.y = y1; band.width = x2 - x1; band.height = y2 - y1
          var next = {}
          for (var k in before) next[k] = true
          for (var name in desk.cells) {
            var c = desk.cells[name]
            var ix = desk.margin + c.c * desk.cellW, iy = desk.margin + c.r * desk.cellH
            if (ix < x2 && ix + desk.cellW - 6 > x1 && iy < y2 && iy + desk.cellH - 6 > y1) next[name] = true
          }
          desk.selection = next
        }
        // the click that ends a frame selection must not clear it
        property bool justBanded: false
        onReleased: {
          justBanded = banding
          banding = false
        }
        onClicked: function(event) {
          if (justBanded) {
            justBanded = false
            return
          }
          if (!(event.modifiers & Qt.ControlModifier)) desk.selection = {}
          if (event.button === Qt.RightButton) {
            deskWin.openMenu(event.x, event.y, desk.desktopActions)
          } else if (deskWin.menuOpen) {
            deskWin.menuOpen = false // the click only closes the menu
          } else if (!(event.modifiers & Qt.ControlModifier)) {
            desk.dock.minimizeAll(deskWin.modelData.name)
          }
        }
      }

      Rectangle {
        id: band
        visible: bareDesktop.banding
        color: Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, 0.18)
        border.width: 1
        border.color: Color.accent
      }

      Item {
        id: keys
        focus: true
        Keys.onPressed: function(event) { desk.handleKey(event) }
      }

      // files dropped from the file manager
      DropArea {
        anchors.fill: parent
        enabled: deskWin.main
        onDropped: function(drop) {
          if (!drop.hasUrls) return
          desk.dropUrls(desk.folder, drop.urls)
          drop.acceptProposedAction()
        }
      }

      // Where the windows of this screen are, so a dragged icon can tell when
      // it reaches one: the desktop sits below them, so from there on the
      // drag continues as a real Wayland drag that the window (a file manager,
      // a browser, ...) receives.
      property var windowRects: []
      property bool nativeDrag: false

      Process {
        id: winProbe
        command: ["sh", "-c", "hyprctl -j monitors; printf '\\n@@\\n'; hyprctl -j clients"]
        stdout: StdioCollector {
          onStreamFinished: {
            try {
              var parts = String(text).split("\n@@\n")
              var mons = JSON.parse(parts[0]), clients = JSON.parse(parts[1])
              var mon = mons.filter(function(m) { return m.name === deskWin.modelData.name })[0]
              if (!mon) return
              deskWin.windowRects = clients.filter(function(c) {
                return c.mapped && !c.hidden && c.workspace && c.workspace.id === mon.activeWorkspace.id
              }).map(function(c) {
                return { x: c.at[0] - mon.x, y: c.at[1] - mon.y, w: c.size[0], h: c.size[1] }
              })
            } catch (e) {
              deskWin.windowRects = []
            }
          }
        }
      }

      function overWindow(x, y) {
        return deskWin.windowRects.some(function(r) {
          return x >= r.x && x < r.x + r.w && y >= r.y && y < r.y + r.h
        })
      }

      property Item nativeSource: null

      Item {
        id: outDrag
        width: 1
        height: 1
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.MoveAction | Qt.CopyAction
        Drag.proposedAction: Qt.MoveAction
        Drag.onDragFinished: function(action) {
          outDrag.Drag.active = false
          deskWin.nativeDrag = false
          if (deskWin.nativeSource) deskWin.nativeSource.enabled = true
          deskWin.nativeSource = null
        }
      }

      function startNativeDrag(paths, image, mouseArea) {
        outDrag.Drag.mimeData = {
          "text/uri-list": paths.map(function(p) { return "file://" + encodeURI(p) }).join("\r\n") + "\r\n"
        }
        outDrag.Drag.imageSource = image
        deskWin.nativeDrag = true
        deskWin.nativeSource = mouseArea
        // the icon's own drag ends here; the system drag takes over
        mouseArea.enabled = false
        Qt.callLater(function() { outDrag.Drag.active = true })
      }

      // ---- icons ----

      Repeater {
        model: deskWin.main ? files : null

        Item {
          id: icon
          required property string fileName
          required property string filePath
          required property bool fileIsDir

          readonly property var cell: desk.cells[fileName] || { c: 0, r: 0 }
          readonly property bool isSelected: desk.isSelected(fileName)
          readonly property bool isRenaming: desk.renaming === fileName
          property bool dragging: false

          x: desk.margin + cell.c * desk.cellW
          y: desk.margin + cell.r * desk.cellH

          // dragging breaks the x/y bindings; put them back on drop
          function snapBack() {
            icon.x = Qt.binding(function() { return desk.margin + icon.cell.c * desk.cellW })
            icon.y = Qt.binding(function() { return desk.margin + icon.cell.r * desk.cellH })
          }

          onYChanged: {
            if (!dragging) return
            deskWin.overDock = y + iconImage.y + iconImage.height / 2 >= deskWin.dockTop
            if (desk.groupDrag) desk.groupDy = y - (desk.margin + cell.r * desk.cellH)
            icon.updateDropTarget()
          }

          // a folder icon under the dragged one (not one of the dragged ones)
          function updateDropTarget() {
            var exclude = {}
            if (desk.groupDrag) exclude = desk.selection
            else exclude[icon.fileName] = true
            desk.dropFolder = deskWin.overDock ? "" : desk.folderAt(desk.cellAt(icon.x, icon.y), exclude)

            // reached a window: hand the drag over to the system
            if (!deskWin.nativeDrag && deskWin.overWindow(icon.x + iconMouse.mouseX, icon.y + iconMouse.mouseY)) {
              var paths = desk.groupDrag ? desk.selectedItems().map(function(it) { return it.path }) : [icon.filePath]
              deskWin.startNativeDrag(paths, iconImage.source, iconMouse)
            }
          }
          width: desk.cellW - 6
          height: desk.cellH - 6
          z: dragging ? 10 : 0

          // other selected icons follow the one being dragged
          readonly property bool followsGroup: desk.groupDrag && isSelected && !dragging
          transform: Translate {
            x: icon.followsGroup ? desk.groupDx : 0
            y: icon.followsGroup ? desk.groupDy : 0
          }
          onXChanged: {
            if (!dragging) return
            if (desk.groupDrag) desk.groupDx = x - (desk.margin + cell.c * desk.cellW)
            icon.updateDropTarget()
          }

          Behavior on x {
            enabled: !icon.dragging && !(desk.groupSettling && icon.isSelected)
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
          }
          Behavior on y {
            enabled: !icon.dragging && !(desk.groupSettling && icon.isSelected)
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
          }

          Component.onCompleted: {
            if (desk.pendingSelect === fileName) {
              desk.pendingSelect = ""
              desk.selectOnly([fileName])
            }
            if (desk.pendingRename === fileName) {
              desk.pendingRename = ""
              desk.selectOnly([fileName])
              desk.renaming = fileName
            }
          }

          Rectangle {
            anchors.fill: parent
            radius: 10
            color: desk.dropFolder === icon.fileName ? Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, 0.35)
              : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b,
                icon.isSelected ? 0.22 : iconMouse.containsMouse ? 0.12 : 0)
            border.width: icon.isSelected ? 1 : 0
            border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.35)

            Behavior on color {
              ColorAnimation { duration: 100 }
            }
          }

          Image {
            id: iconImage
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 8
            width: desk.iconSize
            height: desk.iconSize
            sourceSize.width: desk.iconSize * 2
            sourceSize.height: desk.iconSize * 2
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true
            mipmap: true
            source: desk.iconOf(icon.fileName, icon.filePath, icon.fileIsDir)
            opacity: icon.dragging ? 0.75 : 1
            // a colored folder draws the tinted copy below instead
            visible: !icon.folderColor
          }

          readonly property string folderColor: fileIsDir ? (desk.colors[fileName] || "") : ""

          MultiEffect {
            visible: !!icon.folderColor
            source: iconImage
            anchors.fill: iconImage
            colorization: 1.0
            colorizationColor: icon.folderColor || "white"
            brightness: 0.1
            opacity: icon.dragging ? 0.75 : 1
          }

          Text {
            visible: !icon.isRenaming
            anchors.top: iconImage.bottom
            anchors.topMargin: 6
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width - 8
            horizontalAlignment: Text.AlignHCenter
            text: desk.labelOf(icon.fileName)
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: icon.isSelected ? 4 : 2
            elide: Text.ElideRight
            color: "white"
            style: Text.Raised
            styleColor: Qt.rgba(0, 0, 0, 0.7)
            font.family: Style.font.family
            font.pixelSize: 12
          }

          Rectangle {
            visible: icon.isRenaming
            anchors.top: iconImage.bottom
            anchors.topMargin: 4
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width + 24
            height: renameInput.implicitHeight + 8
            radius: 6
            color: Color.background
            border.width: 1
            border.color: Color.accent

            TextInput {
              id: renameInput
              anchors.fill: parent
              anchors.margins: 4
              horizontalAlignment: TextInput.AlignHCenter
              color: Color.foreground
              selectionColor: Color.accent
              selectByMouse: true
              font.family: Style.font.family
              font.pixelSize: 12
              text: icon.fileName
              onVisibleChanged: {
                if (visible) {
                  text = icon.fileName
                  forceActiveFocus()
                  var dot = icon.fileIsDir ? -1 : text.lastIndexOf(".")
                  select(0, dot > 0 ? dot : text.length)
                }
              }
              onAccepted: desk.rename(icon.fileName, text)
              Keys.onEscapePressed: desk.renaming = ""
            }
          }

          // files dropped onto a folder icon go into that folder
          DropArea {
            anchors.fill: parent
            enabled: icon.fileIsDir
            onDropped: function(drop) {
              if (!drop.hasUrls) return
              desk.dropUrls(icon.filePath, drop.urls)
              drop.acceptProposedAction()
            }
          }

          MouseArea {
            id: iconMouse
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            drag.target: icon.isRenaming ? null : icon
            drag.threshold: 8
            cursorShape: Qt.PointingHandCursor

            drag.onActiveChanged: {
              if (drag.active) {
                winProbe.running = false
                winProbe.running = true
                // dragging an unselected icon selects just that one
                if (!icon.isSelected) desk.selectOnly([icon.fileName])
                desk.groupDx = 0
                desk.groupDy = 0
                desk.groupDrag = desk.selectionCount() > 1
                icon.dragging = true
                return
              }
              var group = desk.groupDrag
              desk.groupDrag = false
              icon.dragging = false
              deskWin.overDock = false
              var into = desk.dropFolder
              desk.dropFolder = ""
              var onWidget = desk.widgetAt(desk.cellAt(icon.x + iconMouse.mouseX, icon.y + iconMouse.mouseY))
              if (deskWin.nativeDrag) {
                // handed over to a system drag: the icons stay where they were
              } else if (onWidget && desk.dropHandlers[onWidget.id]) {
                // dropped on a widget that takes files (network place: upload)
                desk.dropHandlers[onWidget.id](group ? desk.selectedItems().map(function(it) { return it.path }) : [icon.filePath])
              } else if (into) {
                // dropped on a folder icon: the file (or the whole selection) goes in
                var paths = group ? desk.selectedItems().map(function(it) { return it.path }) : [icon.filePath]
                desk.fileOp(["drop", desk.pathOf(into)].concat(paths))
              } else if (icon.y + iconImage.y + iconImage.height / 2 >= deskWin.dockTop) {
                if (group) desk.selectedItems().forEach(function(it) { desk.pin(it.name, it.path, it.isDir) })
                else desk.pin(icon.fileName, icon.filePath, icon.fileIsDir)
              } else if (group) {
                var target = desk.cellAt(icon.x, icon.y)
                desk.groupSettling = true
                desk.moveGroup(Object.keys(desk.selection), target.c - icon.cell.c, target.r - icon.cell.r)
                settleTimer.restart()
              } else {
                desk.moveTo(icon.fileName, desk.cellAt(icon.x, icon.y))
              }
              desk.groupDx = 0
              desk.groupDy = 0
              icon.snapBack()
            }

            onPressed: keys.forceActiveFocus()
            onClicked: function(event) {
              deskWin.menuOpen = false
              if (event.modifiers & Qt.ControlModifier) desk.toggleSelected(icon.fileName)
              else if (!(event.button === Qt.RightButton && icon.isSelected)) desk.selectOnly([icon.fileName])
              if (event.button === Qt.RightButton) {
                var p = mapToItem(deskWin.contentItem, event.x, event.y)
                deskWin.openMenu(p.x, p.y, deskWin.iconMenu(icon.fileName, icon.filePath, icon.fileIsDir))
              }
            }
            onDoubleClicked: function(event) {
              if (event.button === Qt.LeftButton) desk.open(icon.fileName, icon.filePath, icon.fileIsDir)
            }
          }
        }
      }

      // ---- widgets ----
      // Index-based, so updating one widget doesn't rebuild the others.

      Repeater {
        model: deskWin.main ? desk.widgets.length : 0

        Item {
          id: widget
          required property int index
          readonly property var w: desk.widgets[index] || ({ id: "", type: "", c: 0, r: 0, cols: 1, rows: 1 })
          readonly property var minCells: desk.widgetMinCells[w.type] || [2, 1]

          // live state while dragging / resizing (in cells)
          property int dragC: w.c
          property int dragR: w.r
          property int sizeCols: w.cols
          property int sizeRows: w.rows
          property bool resizing: false
          readonly property bool moving: widgetDrag.active
          readonly property bool spotFree: WidgetGrid.fits(desk.grid, desk.widgets, desk.iconCells, w.id, dragC, dragR, w.cols, w.rows)

          x: desk.cellX(moving ? dragC : w.c)
          y: desk.cellY(moving ? dragR : w.r)
          width: desk.spanW(resizing ? sizeCols : w.cols)
          height: desk.spanH(resizing ? sizeRows : w.rows)
          z: moving || resizing ? 8 : 5

          Behavior on x {
            enabled: !widget.moving
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
          }
          Behavior on y {
            enabled: !widget.moving
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
          }

          HoverHandler {
            id: widgetHover
          }

          Loader {
            id: loader
            anchors.fill: parent
            source: desk.widgetFiles[widget.w.type] || ""
            onLoaded: {
              if ("widgetConfig" in item) item.widgetConfig = Qt.binding(function() { return widget.w.config || {} })
              if ("saveConfig" in item) item.saveConfig = function(config) { desk.setWidgetConfig(widget.w.id, config) }
              if ("widgetId" in item) item.widgetId = Qt.binding(function() { return widget.w.id })
              if ("setTextEntry" in item) item.setTextEntry = function(on) { desk.textEntry = on }
              if ("acceptPaths" in item) desk.dropHandlers[widget.w.id] = item.acceptPaths
            }
          }

          // drag: jumps cell by cell; a taken spot shows red and sends it back on drop
          DragHandler {
            id: widgetDrag
            target: null
            enabled: !widget.resizing
            onActiveChanged: {
              if (active) {
                widget.dragC = widget.w.c
                widget.dragR = widget.w.r
                return
              }
              var spot = WidgetGrid.dropAt(desk.grid, desk.widgets, desk.iconCells, widget.w, widget.dragC, widget.dragR)
              if (spot.c !== widget.w.c || spot.r !== widget.w.r) desk.updateWidget(widget.w.id, { c: spot.c, r: spot.r })
            }
            onTranslationChanged: {
              if (!active) return
              widget.dragC = Math.max(0, Math.min(desk.grid.cols - widget.w.cols, widget.w.c + Math.round(translation.x / desk.cellW)))
              widget.dragR = Math.max(0, Math.min(desk.grid.rows - widget.w.rows, widget.w.r + Math.round(translation.y / desk.cellH)))
            }
          }

          Rectangle {
            visible: widget.moving
            anchors.fill: parent
            z: 20
            radius: 22
            color: widget.spotFree ? "transparent" : Qt.rgba(0.9, 0.33, 0.3, 0.18)
            border.width: 2
            border.color: widget.spotFree ? Color.accent : "#e5534b"
          }

          // resize grip: whole cells, never into a neighbour
          Rectangle {
            id: grip
            // always there (so its hover can't toggle its own visibility in a
            // loop), only shown while the pointer is on the widget
            opacity: widgetHover.hovered || gripMouse.containsMouse || widget.resizing ? 1 : 0

            Behavior on opacity {
              NumberAnimation { duration: 100 }
            }
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 4
            width: 22
            height: 22
            radius: 11
            z: 30
            color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, gripMouse.containsMouse || widget.resizing ? 0.95 : 0.75)
            border.width: 1
            border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.3)

            Text {
              anchors.centerIn: parent
              text: "󰁌"
              rotation: 90
              color: Color.foreground
              font.family: Style.font.family
              font.pixelSize: 12
            }

            MouseArea {
              id: gripMouse
              anchors.fill: parent
              anchors.margins: -4
              hoverEnabled: true
              preventStealing: true
              cursorShape: Qt.SizeFDiagCursor
              property real startX: 0
              property real startY: 0
              onPressed: function(e) {
                var p = mapToItem(deskWin.contentItem, e.x, e.y)
                startX = p.x
                startY = p.y
                widget.sizeCols = widget.w.cols
                widget.sizeRows = widget.w.rows
                widget.resizing = true
              }
              onPositionChanged: function(e) {
                if (!pressed) return
                var p = mapToItem(deskWin.contentItem, e.x, e.y)
                var size = WidgetGrid.clampSize(desk.grid, desk.widgets, desk.iconCells, widget.w,
                  widget.w.cols + Math.round((p.x - startX) / desk.cellW),
                  widget.w.rows + Math.round((p.y - startY) / desk.cellH),
                  widget.minCells[0], widget.minCells[1])
                widget.sizeCols = size.cols
                widget.sizeRows = size.rows
              }
              onReleased: {
                var cols = widget.sizeCols, rows = widget.sizeRows
                widget.resizing = false
                if (cols !== widget.w.cols || rows !== widget.w.rows) desk.updateWidget(widget.w.id, { cols: cols, rows: rows })
              }
            }
          }

          TapHandler {
            acceptedButtons: Qt.RightButton
            onTapped: function(point) {
              var p = widget.mapToItem(deskWin.contentItem, point.position.x, point.position.y)
              var items = []
              if (widget.w.type === "discord" && widget.w.config && widget.w.config.guild)
                items.push({ label: "Szerver módosítása", glyph: "󰏫", run: function() { desk.setWidgetConfig(widget.w.id, {}) } })
              if (loader.item && typeof loader.item.refresh === "function")
                items.push({ label: "Frissítés", glyph: "󰑐", run: function() { loader.item.refresh() } })
              items.push({ label: "Widget eltávolítása", glyph: "󰆴", danger: true, run: function() { desk.removeWidget(widget.w.id) } })
              deskWin.openMenu(p.x, p.y, items)
            }
          }
        }
      }

      // "pin" hint while an icon is dragged over the dock strip
      Rectangle {
        visible: deskWin.overDock
        x: (deskWin.width - width) / 2
        y: deskWin.dockTop - height - 12
        width: hintText.implicitWidth + 24
        height: hintText.implicitHeight + 12
        radius: height / 2
        color: Color.accent

        Text {
          id: hintText
          anchors.centerIn: parent
          text: "Rögzítés a tálcán"
          color: Color.background
          font.family: Style.font.family
          font.pixelSize: 13
        }
      }

      // ---- menu ----

      Timer {
        id: grabTimer
        interval: 120
        onTriggered: deskWin.grabReady = deskWin.menuOpen
      }

      PopupWindow {
        id: menu
        visible: deskWin.menuOpen
        color: "transparent"
        implicitWidth: 240
        implicitHeight: menuColumn.implicitHeight + 12

        anchor {
          window: deskWin
          edges: Edges.Top | Edges.Left
          gravity: Edges.Bottom | Edges.Right
          adjustment: PopupAdjustment.Flip | PopupAdjustment.Slide
          rect.width: 1
          rect.height: 1
          onAnchoring: {
            menu.anchor.rect.x = Math.round(deskWin.menuX)
            menu.anchor.rect.y = Math.round(deskWin.menuY)
          }
        }

        // clicking anywhere else closes the menu (but not a click on the menu)
        HyprlandFocusGrab {
          active: menu.visible && deskWin.grabReady
          windows: [menu, deskWin]
          onCleared: {
            if (menuHover.hovered) {
              deskWin.grabReady = false
              grabTimer.restart()
            } else {
              deskWin.menuOpen = false
            }
          }
        }

        Rectangle {
          anchors.fill: parent
          radius: 14
          color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.96)
          border.width: 1
          border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)
          opacity: menu.visible ? 1 : 0
          scale: menu.visible ? 1 : 0.96
          transformOrigin: Item.TopLeft

          Behavior on opacity {
            NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
          }
          Behavior on scale {
            NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
          }

          HoverHandler {
            id: menuHover
          }

          ColumnLayout {
            id: menuColumn
            anchors.fill: parent
            anchors.margins: 6
            spacing: 2

            Repeater {
              model: deskWin.menuItems

              Item {
                id: row
                required property var modelData
                Layout.fillWidth: true
                Layout.preferredHeight: modelData.separator ? 9 : modelData.title ? 26 : modelData.colors ? 40 : 34

                Rectangle {
                  visible: !!row.modelData.separator
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.leftMargin: 8
                  anchors.rightMargin: 8
                  height: 1
                  color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)
                }

                Text {
                  visible: !!row.modelData.title
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  anchors.leftMargin: 10
                  text: row.modelData.title || ""
                  color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.6)
                  font.family: Style.font.family
                  font.pixelSize: 11
                }

                // folder colors: a row of swatches, the last one resets
                Row {
                  visible: !!row.modelData.colors
                  anchors.verticalCenter: parent.verticalCenter
                  anchors.left: parent.left
                  anchors.leftMargin: 10
                  spacing: 6

                  Repeater {
                    model: row.modelData.colors ? desk.folderColors.concat([""]) : []

                    Rectangle {
                      id: swatch
                      required property var modelData
                      width: 20
                      height: 20
                      radius: 10
                      color: modelData || "transparent"
                      border.width: modelData ? (swatchMouse.containsMouse ? 2 : 0) : 1
                      border.color: modelData ? Color.foreground : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.5)
                      scale: swatchMouse.containsMouse ? 1.15 : 1

                      Behavior on scale {
                        NumberAnimation { duration: 80 }
                      }

                      Text {
                        visible: !swatch.modelData
                        anchors.centerIn: parent
                        text: "󰅖"
                        color: Color.foreground
                        font.family: Style.font.family
                        font.pixelSize: 11
                      }

                      MouseArea {
                        id: swatchMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                          deskWin.menuOpen = false
                          desk.setFolderColor(row.modelData.names, swatch.modelData)
                        }
                      }
                    }
                  }
                }

                MenuRow {
                  visible: !row.modelData.separator && !row.modelData.title && !row.modelData.colors
                  anchors.fill: parent
                  label: row.modelData.label || ""
                  glyph: row.modelData.glyph || ""
                  danger: !!row.modelData.danger
                  onTriggered: {
                    var item = row.modelData
                    if (item.submenu === "widgets") {
                      deskWin.openMenu(deskWin.menuX, deskWin.menuY, desk.widgetChoices(deskWin.menuX, deskWin.menuY))
                      return
                    }
                    deskWin.menuOpen = false
                    if (item.run) item.run()
                    else if (item.cmd) Util.execDetached(item.cmd)
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
