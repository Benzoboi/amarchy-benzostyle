import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Io
import qs.Commons

// macOS-style auto-hiding dock. Minimized windows live on the special:minimized workspace.
// Left click: launch / focus / minimize (if focused) / restore (if minimized). Middle click: close.
// Right click: menu with "New window", "Pin to taskbar" / "Unpin from taskbar" and "Close".
// Hovering a running app shows live previews of its windows (click switches, × closes).
// Pinned icons can be dragged left/right to reorder them. Files dropped on an
// app icon open with that app; on a pinned folder they move/copy into it.
// The dock hides only while a maximized window covers its screen; touch the bottom edge to reveal it.
// Pinned items are saved in ~/.local/state/benzo-dock/pins.json: apps (desktop file id +
// window class regex) or files/folders (path).
//
// Desktop (Desktop.qml): icons for ~/Asztal and a right-click menu; icons
// dragged onto the dock get pinned.
//
// Alt+Tab (Switcher.qml): drawn here, driven by ~/.config/hypr/alttab.lua.
// Snap layouts (SnapLayouts.qml): resting on a title bar's maximize button.
// Quick settings (QuickSettings.qml): Super+A or the corner bar's button.
// Task View (TaskView.qml): Win+Tab, windows and desktops.
// Power tray (PowerBar.qml): lock / sleep / log out / restart / shut down, bottom left.
// Start menu (StartMenu.qml + AppsBlock.qml): the apps button makes the dock
// grow upward into a block with search and every app; right click on an app
// pins it, makes a desktop shortcut, updates or uninstalls it.
//
// Snap Assist: when winsnap snaps a window to one half of a screen it calls
// `omarchy-shell benzodock snapAssist <json>`; the other windows are then offered
// for the free half, like on Windows.
Item {
  id: root

  readonly property var defaultPins: [
    { id: "org.gnome.Nautilus", pattern: "^org\\.gnome\\.Nautilus$", flags: "" },
    { id: "chromium", pattern: "^chromium$", flags: "" },
    { id: "foot", pattern: "^foot(client)?$", flags: "" },
    { id: "discord", pattern: "^discord$", flags: "" },
    { id: "obsidian", pattern: "obsidian", flags: "i" },
    { id: "WhatsApp", pattern: "web\\.whatsapp\\.com", flags: "" },
    { id: "YouTube", pattern: "youtube\\.com", flags: "" }
  ]

  property var pinned: root.compilePins(root.defaultPins)

  function compilePins(list) {
    return list.map(function(p) {
      return {
        id: p.id || "", pattern: p.pattern || "", flags: p.flags || "",
        path: p.path || "", kind: p.kind || "",
        match: p.pattern ? new RegExp(p.pattern, p.flags || "") : null
      }
    })
  }

  function savePins() {
    var plain = root.pinned.map(function(p) {
      return p.path ? { path: p.path, kind: p.kind } : { id: p.id, pattern: p.pattern, flags: p.flags }
    })
    pinsFile.setText(JSON.stringify(plain, null, 2) + "\n")
  }

  function escapeRegex(text) {
    return String(text).replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
  }

  function isPinned(pin) {
    return root.pinned.some(function(p) { return p.path ? p.path === pin.path : p.id === pin.id })
  }

  // Pin an app by its desktop file id (from the desktop or a window).
  function pinEntry(id) {
    var entry = DesktopEntries.byId(id)
    if (!entry) return
    var cls = entry.startupClass || id
    var pin = { id: id, pattern: "^" + root.escapeRegex(cls) + "$", flags: "i" }
    if (root.isPinned(pin)) return
    root.pinned = root.pinned.concat(root.compilePins([pin]))
    root.savePins()
  }

  // Pin a file or folder; clicking it opens it.
  function pinPath(path, isDir) {
    var pin = { path: path, kind: isDir ? "folder" : "file" }
    if (root.isPinned(pin)) return
    root.pinned = root.pinned.concat(root.compilePins([pin]))
    root.savePins()
  }

  // Icon for a file or folder (images show themselves).
  function fileIcon(path, isDir) {
    if (isDir) return Quickshell.iconPath("folder", true)
    var ext = String(path).split(".").pop().toLowerCase()
    if (/^(png|jpe?g|gif|webp|bmp|svg)$/.test(ext)) return "file://" + path
    var name = /^(mp4|mkv|webm|avi|mov|m4v)$/.test(ext) ? "video-x-generic"
      : /^(mp3|flac|ogg|wav|m4a|opus|aac)$/.test(ext) ? "audio-x-generic"
      : ext === "pdf" ? "application-pdf"
      : /^(zip|tar|gz|xz|7z|rar|zst|bz2)$/.test(ext) ? "package-x-generic"
      : /^(sh|py|js|ts|c|cpp|h|rs|go|lua|qml|json|toml|ya?ml)$/.test(ext) ? "text-x-script"
      : "text-x-generic"
    var icon = Quickshell.iconPath(name, true)
    return icon.length > 0 ? icon : Quickshell.iconPath("text-x-generic", true)
  }

  function openPath(path, isDir) {
    if (isDir) Util.execArgv(["uwsm-app", "--", "nautilus", "--new-window", path])
    else Util.execArgv(["uwsm-app", "--", "xdg-open", path])
  }

  // "Shortcut to desktop": a small .desktop file named after the app id.
  function createShortcut(id) {
    var entry = DesktopEntries.byId(id)
    if (!entry) return
    var content = "[Desktop Entry]\nType=Application\nName=" + entry.name + "\nIcon=" + (entry.icon || id)
      + "\nExec=gtk-launch " + id + "\n"
    var target = Quickshell.env("HOME") + "/Asztal/" + id + ".desktop"
    Util.execArgv(["sh", "-c", '[ -e "$2" ] || { printf "%s" "$1" > "$2" && chmod +x "$2"; }', "sh", content, target])
  }

  // Pin the app a window belongs to; needs a desktop entry to launch it later.
  function pinWindow(toplevel) {
    var id = root.appId(toplevel)
    var entry = id ? DesktopEntries.heuristicLookup(id) : null
    if (!entry || !entry.id) return
    var pin = { id: entry.id, pattern: "^" + root.escapeRegex(id) + "$", flags: "" }
    if (root.isPinned(pin)) return
    root.pinned = root.pinned.concat(root.compilePins([pin]))
    root.savePins()
  }

  function urlList(urls) {
    var out = []
    for (var i = 0; i < urls.length; i++) out.push(String(urls[i]))
    return out
  }

  // What dropping files on a dock icon does (null: nothing).
  function dropHandlerFor(pin, toplevel) {
    if (pin && pin.path) {
      if (pin.kind !== "folder") return null
      return function(urls) { Util.execArgv(["benzo-files", "drop", pin.path].concat(root.urlList(urls))) }
    }
    var id = pin ? pin.id : ""
    if (!id && toplevel) {
      var entry = root.appId(toplevel) ? DesktopEntries.heuristicLookup(root.appId(toplevel)) : null
      id = entry && entry.id ? entry.id : ""
    }
    if (!id) return null
    return function(urls) { Util.execArgv(["uwsm-app", "--", "gtk-launch", id].concat(root.urlList(urls))) }
  }

  function movePin(from, to) {
    if (from === to || from < 0 || to < 0 || from >= root.pinned.length || to >= root.pinned.length) return
    var list = root.pinned.slice()
    var item = list.splice(from, 1)[0]
    list.splice(to, 0, item)
    root.pinned = list
    root.savePins()
  }

  function unpin(pin) {
    root.pinned = root.pinned.filter(function(p) {
      return p.id !== pin.id || p.pattern !== pin.pattern || p.path !== pin.path
    })
    root.savePins()
  }

  FileView {
    id: pinsFile
    path: Quickshell.env("HOME") + "/.local/state/benzo-dock/pins.json"
    printErrors: false
    onLoaded: {
      try {
        root.pinned = root.compilePins(JSON.parse(text()))
      } catch (e) {
        console.warn("benzo.dock: bad pins.json, using defaults:", e)
      }
    }
    onLoadFailed: root.savePins()
  }

  readonly property string minimizedWorkspace: "special:minimized"
  readonly property int iconSize: 40
  readonly property int padding: 7
  readonly property int spacing: 6
  readonly property int dockHeight: iconSize + padding * 2
  readonly property int bottomGap: 6
  readonly property int headroom: 44
  readonly property int hideDelay: 450
  // Over a maximized window the bottom edge is split in three, each part
  // brings out only its own bar: the left cornerZone px the power tray
  // (PowerBar.qml), the right cornerZone px the corner bar (benzo.bar, which
  // uses the same 300), the middle the dock.
  readonly property int cornerZone: 300
  readonly property int startWidth: 660   // the dock grown into the start menu
  readonly property int startHeight: 560  // extra height above the icon row

  function windowSelector(toplevel) {
    var address = String(toplevel.address || "")
    if (address.indexOf("0x") !== 0) address = "0x" + address
    return "address:" + address
  }

  function isMinimized(toplevel) {
    return toplevel.workspace !== null && toplevel.workspace.name === root.minimizedWorkspace
  }

  function appId(toplevel) {
    if (toplevel.wayland && toplevel.wayland.appId) return toplevel.wayland.appId
    var ipc = toplevel.lastIpcObject
    return ipc && ipc["class"] ? ipc["class"] : ""
  }

  function iconFor(toplevel) {
    var id = root.appId(toplevel)
    var entry = id ? DesktopEntries.heuristicLookup(id) : null
    var path = Quickshell.iconPath(entry && entry.icon ? entry.icon : id, true)
    // e.g. org.omarchy.nvim -> nvim
    if (path.length === 0 && id.indexOf(".") !== -1) path = Quickshell.iconPath(id.split(".").pop(), true)
    return path.length > 0 ? path : Quickshell.iconPath("application-x-executable", true)
  }

  function pinFor(toplevel) {
    var id = root.appId(toplevel)
    for (var i = 0; i < root.pinned.length; i++) {
      if (root.pinned[i].match && root.pinned[i].match.test(id)) return root.pinned[i]
    }
    return null
  }

  function isUnpinned(toplevel) {
    return root.appId(toplevel) !== "" && root.pinFor(toplevel) === null
  }

  function windowsFor(pin) {
    if (!pin.match) return []
    var values = Hyprland.toplevels.values
    var result = []
    for (var i = 0; i < values.length; i++) {
      if (pin.match.test(root.appId(values[i]))) result.push(values[i])
    }
    return result
  }

  // Each screen's dock shows the windows on that screen (like Windows'
  // "taskbar where the window is open"); pinned apps are on every dock.
  // A minimized window lives on the special workspace's screen, so the screen
  // it was on before is remembered.
  property var lastMonitor: ({}) // address -> screen name while it was visible

  // Windows that asked for attention (Hyprland "urgent"): their dock icon gets
  // an orange badge until you look at them, like a flashing taskbar button.
  property var urgent: ({}) // address -> true

  function markUrgent(address, on) {
    var key = root.normAddress(address)
    if (!key) return
    var next = {}
    for (var k in root.urgent) next[k] = true
    if (on) next[key] = true
    else delete next[key]
    root.urgent = next
  }

  function isUrgent(toplevel) {
    return !!root.urgent[root.normAddress(toplevel.address)]
  }

  function anyUrgent(list) {
    return list.some(function(w) { return root.isUrgent(w) })
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name === "urgent") root.markUrgent(event.data, true)
      else if (event.name === "activewindowv2") root.markUrgent(event.data, false)
      else if (event.name === "closewindow") root.markUrgent(event.data, false)
    }
  }

  function monitorOf(toplevel) {
    var name = toplevel.monitor ? toplevel.monitor.name : ""
    var key = root.normAddress(toplevel.address)
    if (!root.isMinimized(toplevel)) {
      if (name) root.lastMonitor[key] = name
      return name
    }
    return root.lastMonitor[key] || name
  }

  function onScreen(toplevel, screenName) {
    return Quickshell.screens.length < 2 || root.monitorOf(toplevel) === screenName
  }

  function hasUnpinned(screenName) {
    var values = Hyprland.toplevels.values
    for (var i = 0; i < values.length; i++) {
      if (root.isUnpinned(values[i]) && root.onScreen(values[i], screenName)) return true
    }
    return false
  }

  function pinIcon(pin) {
    if (pin.path) return root.fileIcon(pin.path, pin.kind === "folder")
    var entry = DesktopEntries.byId(pin.id)
    var path = Quickshell.iconPath(entry && entry.icon ? entry.icon : pin.id, true)
    return path.length > 0 ? path : Quickshell.iconPath("application-x-executable", true)
  }

  function pinName(pin) {
    if (pin.path) return pin.path.split("/").pop()
    var entry = DesktopEntries.byId(pin.id)
    return entry && entry.name ? entry.name : pin.id
  }

  function hyprctl(lua) {
    return "hyprctl dispatch " + Util.shellQuote(lua)
  }

  // minimize / restore with the Windows-like animation (minimize-anim.lua)
  function luaCall(call) {
    return "hyprctl repl " + Util.shellQuote(call)
  }

  // the workspace shown on that screen right now (the window comes back there,
  // like Windows restores it on the screen its taskbar button is on)
  function workspaceOn(screenName) {
    var mon = root.monitorNamed(screenName)
    if (mon && mon.activeWorkspace) return String(mon.activeWorkspace.id)
    return Hyprland.focusedWorkspace ? String(Hyprland.focusedWorkspace.id) : "1"
  }

  function activate(toplevel, screenName) {
    var target = "\"" + root.windowSelector(toplevel) + "\""
    var address = root.normAddress(toplevel.address)
    if (root.isMinimized(toplevel)) {
      var ws = root.workspaceOn(screenName)
      Util.execDetached(root.luaCall("benzo_restore(\"" + address + "\", \"" + ws + "\")"))
    } else if (toplevel.activated) {
      Util.execDetached(root.luaCall("benzo_minimize(\"" + address + "\")"))
    } else {
      Util.execDetached(root.hyprctl("hl.dsp.focus({ window = " + target + " })"))
    }
  }

  // a click on the bare desktop: every window on that screen's current
  // workspace goes down to the dock (done in windows-style.lua, so the
  // minimized-window guard knows not to bring them back)
  function minimizeAll(monitorName) {
    Util.execArgv(["hyprctl", "repl", "benzo_minimize_all(\"" + monitorName + "\")"])
  }

  function focusWindow(toplevel) {
    if (root.isMinimized(toplevel) || !toplevel.activated) {
      if (root.isMinimized(toplevel)) return root.activate(toplevel)
      Util.execDetached(root.hyprctl("hl.dsp.focus({ window = \"" + root.windowSelector(toplevel) + "\" })"))
    }
  }

  function activatePin(pin, screenName) {
    var windows = root.windowsFor(pin)
    if (windows.length === 0) {
      root.launchPin(pin)
      return
    }
    for (var i = 0; i < windows.length; i++) {
      if (windows[i].activated && !root.isMinimized(windows[i])) return root.activate(windows[i], screenName)
    }
    root.activate(windows[0], screenName)
  }

  function launchPin(pin) {
    if (pin.path) return root.openPath(pin.path, pin.kind === "folder")
    Util.execDetached("uwsm-app -- gtk-launch " + Util.shellQuote(pin.id + ".desktop"))
  }

  // Launch another instance of the app a window belongs to (null if unknown).
  function launcherFor(toplevel) {
    var id = root.appId(toplevel)
    var entry = id ? DesktopEntries.heuristicLookup(id) : null
    if (!entry || !entry.id) return null
    return function() { Util.execDetached("uwsm-app -- gtk-launch " + Util.shellQuote(entry.id + ".desktop")) }
  }

  function close(toplevel) {
    Util.execDetached(root.hyprctl("hl.dsp.window.close({ window = \"" + root.windowSelector(toplevel) + "\" })"))
  }

  Desktop {
    dock: root
  }

  Switcher {
    id: switcherUi
    dock: root
  }

  SnapLayouts {
    id: snapLayoutsUi
  }

  QuickSettings {
    id: quickUi
  }

  PowerBar {
    dock: root
  }

  StartMenu {
    id: startUi
    dock: root
  }

  TaskView {
    id: taskViewUi
    dock: root
  }

  // ---- Maximized windows ----------------------------------------------------

  // True when a window on the screen's active workspace covers the whole screen
  // (winsnap maximize, or fullscreen). The dock and the corner bar hide then.
  function maximizedOn(screen) {
    var mon = screen ? Hyprland.monitorFor(screen) : null
    if (!mon || !mon.activeWorkspace) return false
    var wsId = mon.activeWorkspace.id
    var list = Hyprland.toplevels.values
    for (var i = 0; i < list.length; i++) {
      var o = list[i].lastIpcObject
      if (!o || !o.workspace || o.workspace.id !== wsId || !o.at || !o.size) continue
      if (o.fullscreen > 0) return true
      // the title bar sits above the surface, so allow some room at the top
      if (o.at[0] <= screen.x + 2 && o.at[1] <= screen.y + 48
        && o.at[0] + o.size[0] >= screen.x + screen.width - 2
        && o.at[1] + o.size[1] >= screen.y + screen.height - 2) return true
    }
    return false
  }

  // Window geometry (lastIpcObject) only updates on refresh: refresh on the
  // Hyprland events that can change it, and when winsnap asks.
  Timer {
    id: refreshTimer
    interval: 80
    onTriggered: Hyprland.refreshToplevels()
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (/^(openwindow|closewindow|movewindowv2|workspacev2|activewindowv2|fullscreen|changefloatingmode|focusedmonv2|monitoraddedv2|monitorremovedv2)$/.test(event.name))
        refreshTimer.restart()
    }
  }

  // ---- Snap Assist ----------------------------------------------------------

  // { monitor, zone, exclude, x, y, w, h } from winsnap, or null
  property var assist: null

  function normAddress(a) {
    a = String(a || "").toLowerCase()
    return a.indexOf("0x") === 0 ? a : "0x" + a
  }

  function monitorNamed(name) {
    var list = Hyprland.monitors.values
    for (var i = 0; i < list.length; i++) {
      if (list[i].name === name) return list[i]
    }
    return null
  }

  // Windows to offer: the rest of that monitor's workspace, plus minimized ones.
  function assistCandidates(req) {
    var mon = root.monitorNamed(req.monitor)
    var wsId = mon && mon.activeWorkspace ? mon.activeWorkspace.id : null
    var exclude = root.normAddress(req.exclude)
    return Hyprland.toplevels.values.filter(function(t) {
      if (!t.workspace || root.appId(t) === "") return false
      if (root.normAddress(t.address) === exclude) return false
      return t.workspace.id === wsId || root.isMinimized(t)
    })
  }

  function assistPick(toplevel) {
    var req = root.assist
    root.assist = null
    if (!req) return
    var mon = root.monitorNamed(req.monitor)
    var target = "\"" + root.windowSelector(toplevel) + "\""
    var address = root.normAddress(toplevel.address)
    // a minimized window first gets its real size back (minimize-anim.lua),
    // so un-snapping it later restores that size, not the dock rectangle
    if (root.isMinimized(toplevel)) {
      Util.execDetached(root.luaCall("benzo_snap_to(\"" + address + "\", \"" + req.zone + "\", \"" + req.monitor + "\")"))
      return
    }
    var cmds = []
    if (mon && mon.activeWorkspace && toplevel.workspace && toplevel.workspace.id !== mon.activeWorkspace.id)
      cmds.push(root.hyprctl("hl.dsp.window.move({ workspace = \"" + mon.activeWorkspace.id + "\", window = " + target + " })"))
    cmds.push("hyprctl repl " + Util.shellQuote("hl.plugin.winsnap.snap_window(\"" + address + "\", \"" + req.zone + "\", \"" + req.monitor + "\")"))
    cmds.push(root.hyprctl("hl.dsp.focus({ window = " + target + " })"))
    Util.execDetached(cmds.join(" && "))
  }

  IpcHandler {
    target: "benzodock"

    // Alt+Tab overlay, driven by ~/.config/hypr/alttab.lua
    function switcher(json: string): void {
      switcherUi.show(json)
    }

    function switcherHide(): void {
      switcherUi.hide()
    }

    // Win+Tab
    function taskView(): void {
      taskViewUi.toggle()
    }

    function startMenu(): void {
      startUi.toggle()
    }

    // the file manager's "Pin to taskbar"
    function pinPath(path: string, isDir: string): void {
      root.pinPath(path, isDir === "true")
    }

    // Super+A / the corner bar's button
    function quickSettings(): void {
      quickUi.toggle()
    }

    // hyprbars hover_action on the maximize button
    function snapLayouts(address: string, x: string, y: string): void {
      snapLayoutsUi.show(address, Number(x), Number(y))
    }

    function refresh(): void {
      refreshTimer.restart()
    }

    function snapAssist(json: string): void {
      var req = JSON.parse(json)
      root.assist = root.assistCandidates(req).length > 0 ? req : null
    }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: dock
      required property var modelData

      // hide only while a maximized window covers this screen
      readonly property bool occupied: { Hyprland.toplevels.values; return root.maximizedOn(modelData) }
      property bool revealed: true

      // the start menu opens in the dock of the focused screen
      readonly property bool startHere: startUi.open && startUi.screenName === modelData.name

      onStartHereChanged: updateRevealed()

      // The open menu holds the keyboard exclusively, and Hyprland then sends
      // clicks nowhere else (a focus grab or another layer never sees them).
      // So the dock itself covers its whole screen while the menu is open and
      // a click outside the menu closes it; a click on another screen moves
      // the focus there, which closes it too.
      Connections {
        target: Hyprland
        function onFocusedMonitorChanged() {
          if (startUi.open && Hyprland.focusedMonitor && Hyprland.focusedMonitor.name !== startUi.screenName)
            startUi.close()
        }
      }

      MouseArea {
        id: startCatcher
        z: -1
        anchors.fill: parent
        visible: dock.startHere
        acceptedButtons: Qt.AllButtons
        onPressed: startUi.close()
      }

      // Right-click menu: { title, windows, launch } of the app it was opened for.
      property var menuTarget: null
      property Item menuAnchor: null

      function openMenu(anchorItem, target) {
        dock.menuAnchor = anchorItem
        dock.menuTarget = target
        menu.anchor.updateAnchor()
      }

      function closeMenu() {
        dock.menuTarget = null
      }

      // The outside-click grab starts only once the menu is on screen; started
      // earlier, the menu itself is not part of the grab and every click on it
      // counts as "outside".
      property bool grabReady: false

      Timer {
        id: grabTimer
        interval: 120
        onTriggered: dock.grabReady = dock.menuTarget !== null
      }

      // ---- window previews on hover ----
      property var previewWindows: []
      property Item previewAnchor: null
      property bool previewOpen: false
      property bool iconHovered: false

      function hoverIcon(anchorItem, windows, hovered) {
        if (hovered && windows.length > 0 && dock.menuTarget === null) {
          dock.iconHovered = true
          previewHideTimer.stop()
          if (dock.previewOpen) {
            dock.previewAnchor = anchorItem
            dock.previewWindows = windows
            preview.anchor.updateAnchor()
          } else {
            dock.previewAnchor = anchorItem
            dock.previewWindows = windows
            previewShowTimer.restart()
          }
        } else if (dock.previewAnchor === anchorItem || !hovered) {
          dock.iconHovered = false
          previewShowTimer.stop()
          previewHideTimer.restart()
        }
      }

      Timer {
        id: previewShowTimer
        interval: 450
        onTriggered: {
          if (!dock.iconHovered || dock.menuTarget !== null) return
          dock.previewOpen = true
          preview.anchor.updateAnchor()
        }
      }

      Timer {
        id: previewHideTimer
        interval: 280
        onTriggered: if (!dock.iconHovered && !previewHover.hovered) dock.previewOpen = false
      }

      onMenuTargetChanged: {
        if (dock.menuTarget !== null) dock.previewOpen = false
        dock.grabReady = false
        if (dock.menuTarget !== null) grabTimer.restart()
        updateRevealed()
      }

      function updateRevealed() {
        if (hover.hovered || !dock.occupied || dock.menuTarget !== null || dock.previewOpen || dock.startHere) {
          hideTimer.stop()
          dock.revealed = true
        } else {
          hideTimer.restart()
        }
      }

      onOccupiedChanged: updateRevealed()
      Component.onCompleted: updateRevealed()

      Timer {
        id: hideTimer
        interval: root.hideDelay
        onTriggered: dock.revealed = hover.hovered || !dock.occupied || dock.menuTarget !== null
      }

      screen: modelData
      anchors { bottom: true; left: true; right: true }
      // Always the full screen height (transparent, input only where the mask
      // says): resizing the surface for the start menu made the dock flicker.
      implicitHeight: modelData.height
      // The dock reserves no strip: windows may go behind it, down to the
      // bottom edge of the screen (it stays drawn above them); maximized
      // windows still hide it.
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      mask: Region { item: dock.startHere ? startCatcher : dock.revealed ? hitArea : edgeTrigger }

      WlrLayershell.namespace: "benzo-dock"
      WlrLayershell.layer: WlrLayer.Top
      // typing goes to the start menu's search while it is open
      WlrLayershell.keyboardFocus: dock.startHere ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

      HoverHandler {
        id: hover
        onHoveredChanged: dock.updateRevealed()
      }

      // Thin strip along the bottom edge that reveals the hidden dock (the
      // middle part: the corners belong to the power tray and the corner bar).
      Item {
        id: edgeTrigger
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(hitArea.width, parent.width - root.cornerZone * 2)
        height: 3
      }

      Item {
        id: hitArea
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: pill.width
        height: pill.height + root.bottomGap
      }

      PopupWindow {
        id: preview
        visible: dock.previewOpen && dock.previewWindows.length > 0
        color: "transparent"
        implicitWidth: previewRow.implicitWidth + 16
        implicitHeight: previewRow.implicitHeight + 16

        anchor {
          window: dock
          edges: Edges.Top | Edges.Left
          gravity: Edges.Bottom | Edges.Right
          rect.width: 1
          rect.height: 1
          onAnchoring: {
            if (!dock.previewAnchor) return
            var point = dock.contentItem.mapFromItem(dock.previewAnchor, dock.previewAnchor.width / 2 - preview.implicitWidth / 2, -preview.implicitHeight - root.padding - 8)
            preview.anchor.rect.x = Math.round(Math.max(6, Math.min(point.x, dock.width - preview.implicitWidth - 6)))
            preview.anchor.rect.y = Math.round(point.y)
          }
        }

        Rectangle {
          anchors.fill: parent
          radius: 14
          color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.96)
          border.width: 1
          border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)
          opacity: preview.visible ? 1 : 0

          Behavior on opacity {
            NumberAnimation { duration: 120 }
          }

          HoverHandler {
            id: previewHover
            onHoveredChanged: if (!hovered) previewHideTimer.restart()
          }

          RowLayout {
            id: previewRow
            anchors.centerIn: parent
            spacing: 8

            Repeater {
              model: dock.previewWindows

              Rectangle {
                id: previewCard
                required property var modelData

                Layout.preferredWidth: 220
                Layout.preferredHeight: 160
                radius: 10
                color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, cardArea.containsMouse ? 0.12 : 0.04)

                Behavior on color {
                  ColorAnimation { duration: 90 }
                }

                RowLayout {
                  id: previewTitleRow
                  anchors.top: parent.top
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.margins: 8
                  spacing: 6

                  Image {
                    Layout.preferredWidth: 16
                    Layout.preferredHeight: 16
                    sourceSize.width: 32
                    sourceSize.height: 32
                    source: root.iconFor(previewCard.modelData)
                    smooth: true
                  }

                  Text {
                    Layout.fillWidth: true
                    text: previewCard.modelData.title || root.appId(previewCard.modelData)
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: Color.foreground
                    font.family: Style.font.family
                    font.pixelSize: 12
                  }

                  // close button: red on hover, like Windows
                  Rectangle {
                    Layout.preferredWidth: 22
                    Layout.preferredHeight: 22
                    radius: 11
                    color: closeArea.containsMouse ? "#c42b1c" : "transparent"

                    Text {
                      anchors.centerIn: parent
                      text: "󰅖"
                      color: closeArea.containsMouse ? "white" : Color.foreground
                      font.family: Style.font.family
                      font.pixelSize: 13
                    }

                    MouseArea {
                      id: closeArea
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.close(previewCard.modelData)
                    }
                  }
                }

                Item {
                  id: previewThumb
                  anchors.top: previewTitleRow.bottom
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.bottom: parent.bottom
                  anchors.margins: 8
                  clip: true

                  ScreencopyView {
                    id: previewShot
                    anchors.centerIn: parent
                    captureSource: previewCard.modelData.wayland
                    live: preview.visible
                    constraintSize: Qt.size(previewThumb.width, previewThumb.height)
                  }

                  Image {
                    visible: !previewShot.hasContent
                    anchors.centerIn: parent
                    width: 48
                    height: 48
                    sourceSize.width: 96
                    sourceSize.height: 96
                    source: root.iconFor(previewCard.modelData)
                    smooth: true
                    mipmap: true
                  }
                }

                MouseArea {
                  id: cardArea
                  anchors.fill: previewThumb
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: {
                    dock.previewOpen = false
                    root.focusWindow(previewCard.modelData)
                  }
                }
              }
            }
          }
        }
      }

      PopupWindow {
        id: menu
        visible: dock.menuTarget !== null
        color: "transparent"
        implicitWidth: 210
        implicitHeight: menuColumn.implicitHeight + 12

        anchor {
          window: dock
          edges: Edges.Top | Edges.Left
          gravity: Edges.Bottom | Edges.Right
          rect.width: 1
          rect.height: 1
          onAnchoring: {
            if (!dock.menuAnchor) return
            var point = dock.contentItem.mapFromItem(dock.menuAnchor, dock.menuAnchor.width / 2 - menu.implicitWidth / 2, -menu.implicitHeight - root.padding - 8)
            menu.anchor.rect.x = Math.round(Math.max(6, Math.min(point.x, dock.width - menu.implicitWidth - 6)))
            menu.anchor.rect.y = Math.round(point.y)
          }
        }

        // clicking anywhere else closes the menu
        HyprlandFocusGrab {
          active: menu.visible && dock.grabReady
          windows: [menu, dock]
          onCleared: {
            // a click on the menu itself must not close it
            if (menuHover.hovered) {
              dock.grabReady = false
              grabTimer.restart()
            } else {
              dock.closeMenu()
            }
          }
        }

        Rectangle {
          anchors.fill: parent
          radius: 14

          HoverHandler {
            id: menuHover
          }
          color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.96)
          border.width: 1
          border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

          ColumnLayout {
            id: menuColumn
            anchors.fill: parent
            anchors.margins: 6
            spacing: 2

            Text {
              Layout.fillWidth: true
              Layout.leftMargin: 10
              Layout.rightMargin: 10
              Layout.topMargin: 4
              Layout.bottomMargin: 4
              text: dock.menuTarget ? dock.menuTarget.title : ""
              textFormat: Text.PlainText
              elide: Text.ElideRight
              color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.6)
              font.family: Style.font.family
              font.pixelSize: 11
            }

            MenuRow {
              label: dock.menuTarget && dock.menuTarget.launchLabel ? dock.menuTarget.launchLabel : "Új ablak"
              glyph: "󰐕"
              visible: dock.menuTarget !== null && dock.menuTarget.launch !== null
              onTriggered: {
                var launch = dock.menuTarget.launch
                dock.closeMenu()
                launch()
              }
            }

            MenuRow {
              label: "Rögzítés a tálcán"
              glyph: "󰐃"
              visible: dock.menuTarget !== null && !!dock.menuTarget.pinnable
              onTriggered: {
                var toplevel = dock.menuTarget.pinnable
                dock.closeMenu()
                root.pinWindow(toplevel)
              }
            }

            MenuRow {
              label: "Parancsikon az asztalra"
              glyph: "󰍹"
              visible: dock.menuTarget !== null && !!dock.menuTarget.entryId
              onTriggered: {
                var id = dock.menuTarget.entryId
                dock.closeMenu()
                root.createShortcut(id)
              }
            }

            MenuRow {
              label: "Levétel a tálcáról"
              glyph: "󰐄"
              visible: dock.menuTarget !== null && !!dock.menuTarget.pin
              onTriggered: {
                var pin = dock.menuTarget.pin
                dock.closeMenu()
                root.unpin(pin)
              }
            }

            MenuRow {
              readonly property int count: dock.menuTarget ? dock.menuTarget.windows.length : 0
              label: count > 1 ? "Mind bezárása (" + count + ")" : "Bezárás"
              glyph: "󰅖"
              danger: true
              visible: count > 0
              onTriggered: {
                var windows = dock.menuTarget.windows
                dock.closeMenu()
                windows.forEach(function(w) { root.close(w) })
              }
            }
          }
        }
      }

      Rectangle {
        id: pill
        anchors.horizontalCenter: parent.horizontalCenter
        // kept to the bottom edge: the window grows to full height for the
        // start menu, and that must not move the dock
        anchors.bottom: parent.bottom
        anchors.bottomMargin: dock.revealed ? root.bottomGap : -(height + 4)
        width: dock.startHere ? Math.max(row.implicitWidth + root.padding * 2, root.startWidth) : row.implicitWidth + root.padding * 2
        height: root.dockHeight + (dock.startHere ? root.startHeight : 0)
        radius: dock.startHere ? 20 : 16
        opacity: dock.revealed ? 1 : 0
        color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, dock.startHere ? 0.97 : 0.72)
        clip: true

        Behavior on height {
          NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        Behavior on color {
          ColorAnimation { duration: 180 }
        }

        // the start menu, in the grown part above the icons
        AppsBlock {
          start: startUi
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          height: root.startHeight
          visible: opacity > 0
          opacity: dock.startHere ? 1 : 0

          Behavior on opacity {
            NumberAnimation { duration: 160 }
          }
        }
        border.width: 1
        border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

        Behavior on anchors.bottomMargin {
          NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
        }
        Behavior on opacity {
          NumberAnimation { duration: 180 }
        }
        Behavior on width {
          NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }

        RowLayout {
          id: row
          anchors.horizontalCenter: parent.horizontalCenter
          anchors.bottom: parent.bottom
          anchors.bottomMargin: (root.dockHeight - row.implicitHeight) / 2
          spacing: root.spacing

          DockIcon {
            label: "Alkalmazások"
            source: Quickshell.iconPath("view-app-grid-symbolic", true) || Quickshell.iconPath("start-here", true)
            onLeftClicked: startUi.toggle()
          }

          Separator {}

          Repeater {
            model: root.pinned

            DockIcon {
              id: pinIcon
              required property var modelData
              required property int index
              reorderable: true
              dropHandler: root.dropHandlerFor(modelData, null)
              onDropped: function(dx) {
                var slots = Math.round(dx / (root.iconSize + root.spacing))
                root.movePin(index, Math.max(0, Math.min(root.pinned.length - 1, index + slots)))
              }
              menuOpen: dock.menuTarget !== null
              previewOpen: dock.previewOpen
              // this screen's windows of the app (all of them are still
              // reachable: a click on the pin activates any of them)
              readonly property var windows: {
                Hyprland.toplevels.values
                return root.windowsFor(modelData).filter(function(w) { return root.onScreen(w, dock.modelData.name) })
              }
              label: root.pinName(modelData)
              source: root.pinIcon(modelData)
              running: windows.length > 0
              badge: windows.length
              urgent: root.anyUrgent(windows)
              focused: windows.some(function(w) { return w.activated && !root.isMinimized(w) })
              dimmed: running && windows.every(function(w) { return root.isMinimized(w) })
              onHoveredChanged: dock.hoverIcon(pinIcon, windows, hovered)
              onLeftClicked: { dock.closeMenu(); dock.previewOpen = false; root.activatePin(modelData, dock.modelData.name) }
              onMiddleClicked: windows.forEach(function(w) { root.close(w) })
              onRightClicked: {
                var pin = modelData
                dock.openMenu(pinIcon, {
                  title: label, windows: windows, pin: pin, entryId: pin.path ? "" : pin.id,
                  launchLabel: pin.path ? "Megnyitás" : "Új ablak", launch: function() { root.launchPin(pin) }
                })
              }
            }
          }

          Separator {
            visible: { Hyprland.toplevels.values; return root.hasUnpinned(dock.modelData.name) }
          }

          Repeater {
            model: Hyprland.toplevels

            DockIcon {
              id: windowIcon
              required property var modelData
              dropHandler: root.dropHandlerFor(null, modelData)
              menuOpen: dock.menuTarget !== null
              previewOpen: dock.previewOpen
              visible: root.isUnpinned(modelData) && root.onScreen(modelData, dock.modelData.name)
              label: modelData.title || root.appId(modelData)
              source: root.iconFor(modelData)
              running: true
              urgent: root.isUrgent(modelData)
              focused: modelData.activated && !root.isMinimized(modelData)
              dimmed: root.isMinimized(modelData)
              onHoveredChanged: dock.hoverIcon(windowIcon, [modelData], hovered)
              onLeftClicked: { dock.closeMenu(); dock.previewOpen = false; root.activate(modelData, dock.modelData.name) }
              onMiddleClicked: root.close(modelData)
              onRightClicked: {
                var launch = root.launcherFor(modelData)
                var entry = root.appId(modelData) ? DesktopEntries.heuristicLookup(root.appId(modelData)) : null
                dock.openMenu(windowIcon, {
                  title: label, windows: [modelData], launch: launch, pinnable: launch !== null ? modelData : null,
                  entryId: entry && entry.id ? entry.id : ""
                })
              }
            }
          }
        }
      }
    }
  }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: assistWin
      required property var modelData

      readonly property var req: root.assist && root.assist.monitor === modelData.name ? root.assist : null
      readonly property var candidates: { Hyprland.toplevels.values; return req ? root.assistCandidates(req) : [] }

      screen: modelData
      visible: req !== null && candidates.length > 0
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"

      WlrLayershell.namespace: "benzo-snap-assist"
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

      // Only the panel takes clicks; a click anywhere else (another window, the
      // other monitor, the dock) dismisses it at once and still lands where it
      // was aimed, like on Windows. Esc dismisses too.
      mask: Region { item: assistZone }

      property bool grabReady: false
      onVisibleChanged: {
        assistWin.grabReady = false
        if (visible) assistGrabTimer.restart()
      }

      Timer {
        id: assistGrabTimer
        interval: 150
        onTriggered: assistWin.grabReady = assistWin.visible
      }

      HyprlandFocusGrab {
        active: assistWin.visible && assistWin.grabReady
        windows: [assistWin]
        onCleared: root.assist = null
      }

      Item {
        anchors.fill: parent
        focus: true
        Keys.onEscapePressed: root.assist = null
      }

      Rectangle {
        id: assistZone
        x: assistWin.req ? assistWin.req.x - assistWin.modelData.x + 8 : 0
        y: assistWin.req ? assistWin.req.y - assistWin.modelData.y + 8 : 0
        width: assistWin.req ? assistWin.req.w - 16 : 0
        height: assistWin.req ? assistWin.req.h - 16 : 0
        radius: 18
        color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.78)
        border.width: 1
        border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.14)
        opacity: assistWin.visible ? 1 : 0
        scale: assistWin.visible ? 1 : 0.97

        Behavior on opacity {
          NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
        }
        Behavior on scale {
          NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
        }

        // a click on the panel next to the windows (not on a card) dismisses it
        MouseArea {
          anchors.fill: parent
          onClicked: root.assist = null
        }

        Text {
          id: assistTitle
          anchors.top: parent.top
          anchors.topMargin: 22
          anchors.horizontalCenter: parent.horizontalCenter
          text: "Válassz ablakot a maradék helyre"
          color: Color.foreground
          font.family: Style.font.family
          font.pixelSize: 15
        }

        Flickable {
          id: assistFlick
          anchors.top: assistTitle.bottom
          anchors.topMargin: 18
          anchors.bottom: parent.bottom
          anchors.bottomMargin: 18
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.min(parent.width - 36, cards.implicitWidth)
          contentHeight: cards.implicitHeight
          // center the cards vertically while they fit
          topMargin: Math.max(0, (height - cards.implicitHeight) / 2 - assistTitle.height)
          clip: true
          // only scroll when the cards don't fit; otherwise it would swallow
          // clicks next to the cards
          interactive: contentHeight > height

          // a click between / around the cards dismisses, like the panel itself
          MouseArea {
            parent: assistFlick.contentItem
            z: -1
            x: 0
            y: -assistFlick.topMargin
            width: assistFlick.width
            height: Math.max(assistFlick.height, assistFlick.contentHeight + assistFlick.topMargin)
            onClicked: root.assist = null
          }

          Flow {
            id: cards
            width: Math.min(assistZone.width - 36, Math.max(1, assistWin.candidates.length) * 252)
            spacing: 12

            Repeater {
              model: assistWin.candidates

              AssistCard {
                required property var modelData
                toplevel: modelData
                onPicked: root.assistPick(modelData)
              }
            }
          }
        }
      }
    }
  }

  component AssistCard: Rectangle {
    id: card
    property var toplevel: null
    signal picked()

    width: 240
    height: 176
    radius: 14
    color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, cardMouse.containsMouse ? 0.14 : 0.06)
    border.width: cardMouse.containsMouse ? 2 : 1
    border.color: cardMouse.containsMouse ? Color.accent : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.1)
    scale: cardMouse.pressed ? 0.97 : 1

    Behavior on color {
      ColorAnimation { duration: 120 }
    }
    Behavior on scale {
      NumberAnimation { duration: 90 }
    }

    Item {
      id: thumb
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.margins: 8
      height: 124
      clip: true

      ScreencopyView {
        id: shot
        anchors.centerIn: parent
        captureSource: card.toplevel ? card.toplevel.wayland : null
        live: false
        constraintSize: Qt.size(thumb.width, thumb.height)
      }

      // apps that can't be captured (e.g. minimized) show their icon
      Image {
        visible: !shot.hasContent
        anchors.centerIn: parent
        width: 56
        height: 56
        sourceSize.width: 112
        sourceSize.height: 112
        source: card.toplevel ? root.iconFor(card.toplevel) : ""
        smooth: true
        mipmap: true
      }
    }

    RowLayout {
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.margins: 10
      spacing: 8

      Image {
        Layout.preferredWidth: 18
        Layout.preferredHeight: 18
        sourceSize.width: 36
        sourceSize.height: 36
        source: card.toplevel ? root.iconFor(card.toplevel) : ""
        smooth: true
      }

      Text {
        Layout.fillWidth: true
        text: card.toplevel ? (card.toplevel.title || root.appId(card.toplevel)) : ""
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Color.foreground
        font.family: Style.font.family
        font.pixelSize: 12
      }
    }

    MouseArea {
      id: cardMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: card.picked()
    }
  }

  component Separator: Rectangle {
    Layout.preferredWidth: 1
    Layout.preferredHeight: root.iconSize - 12
    Layout.leftMargin: 2
    Layout.rightMargin: 2
    color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.2)
  }

  component DockIcon: Item {
    id: icon
    property alias source: image.source
    property string label: ""
    property bool running: false
    property int badge: 1 // how many windows the app has (2+ shows a count)
    property bool urgent: false
    property bool focused: false
    property bool dimmed: false
    property bool menuOpen: false
    property bool previewOpen: false
    property bool reorderable: false
    property var dropHandler: null // function(urls) for files dropped on the icon
    property real dragOffset: 0
    property bool dragging: false
    signal dropped(real dx)
    signal leftClicked()
    signal middleClicked()
    signal rightClicked()

    readonly property bool hovered: mouse.containsMouse

    Layout.preferredWidth: root.iconSize
    Layout.preferredHeight: root.iconSize
    z: dragging ? 10 : 0
    transform: Translate { x: icon.dragOffset }

    Rectangle {
      anchors.fill: parent
      anchors.margins: -3
      radius: 10
      color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, icon.focused ? 0.14 : icon.hovered ? 0.08 : 0)

      Behavior on color {
        ColorAnimation { duration: 120 }
      }
    }

    Image {
      id: image
      anchors.centerIn: parent
      width: root.iconSize - 6
      height: root.iconSize - 6
      sourceSize.width: (root.iconSize - 6) * 2
      sourceSize.height: (root.iconSize - 6) * 2
      asynchronous: true
      smooth: true
      mipmap: true
      opacity: icon.dimmed ? 0.4 : 1
      scale: icon.hovered ? 1.12 : 1

      Behavior on scale {
        NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
      }
    }

    Rectangle {
      visible: icon.running
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: -5
      width: icon.focused ? 10 : 4
      height: 3
      radius: 1.5
      color: icon.urgent ? "#ff8c00" : Color.foreground
      opacity: icon.focused ? 0.95 : 0.5

      Behavior on width {
        NumberAnimation { duration: 140 }
      }
    }

    // Number of windows of the app (2+), like Windows' stacked taskbar button.
    Rectangle {
      visible: icon.badge > 1 || icon.urgent
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.margins: -4
      width: Math.max(14, count.implicitWidth + 8)
      height: 14
      radius: 7
      color: icon.urgent ? "#ff8c00" : Color.accent
      border.width: 2
      border.color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.95)

      SequentialAnimation on scale {
        running: icon.urgent
        loops: Animation.Infinite
        NumberAnimation { to: 1.18; duration: 500; easing.type: Easing.InOutQuad }
        NumberAnimation { to: 1.0; duration: 500; easing.type: Easing.InOutQuad }
      }

      Text {
        id: count
        anchors.centerIn: parent
        text: icon.urgent && icon.badge < 2 ? "!" : icon.badge
        color: icon.urgent ? "white" : Color.background
        font.family: Style.font.family
        font.pixelSize: 9
        font.weight: Font.DemiBold
      }
    }

    // Tooltip above the icon.
    Rectangle {
      visible: icon.hovered && icon.label !== "" && !icon.menuOpen && !icon.previewOpen
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.top
      anchors.bottomMargin: root.padding + 8
      width: Math.min(260, tip.implicitWidth + 16)
      height: tip.implicitHeight + 8
      radius: 6
      color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.92)
      border.width: 1
      border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

      Text {
        id: tip
        anchors.centerIn: parent
        width: parent.width - 16
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: icon.label
        elide: Text.ElideRight
        color: Color.foreground
        font.family: Style.font.family
        font.pixelSize: 12
      }
    }

    DropArea {
      id: fileDrop
      anchors.fill: parent
      enabled: icon.dropHandler !== null
      onDropped: function(drop) {
        if (!drop.hasUrls) return
        icon.dropHandler(drop.urls)
        drop.acceptProposedAction()
      }
    }

    // highlight while files hover over the icon
    Rectangle {
      visible: fileDrop.containsDrag
      anchors.fill: parent
      anchors.margins: -3
      radius: 10
      color: "transparent"
      border.width: 2
      border.color: Color.accent
    }

    MouseArea {
      id: mouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
      cursorShape: icon.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor

      // drag sideways to reorder (scene coordinates: the icon itself moves)
      property real startX: 0
      property bool suppressClick: false
      onPressed: function(event) {
        startX = mapToItem(null, event.x, event.y).x
      }
      onPositionChanged: function(event) {
        if (!pressed || !icon.reorderable || !(pressedButtons & Qt.LeftButton)) return
        var dx = mapToItem(null, event.x, event.y).x - startX
        if (!icon.dragging && Math.abs(dx) > 8) icon.dragging = true
        if (icon.dragging) icon.dragOffset = dx
      }
      onReleased: {
        if (!icon.dragging) return
        var dx = icon.dragOffset
        icon.dragging = false
        icon.dragOffset = 0
        suppressClick = true
        icon.dropped(dx)
      }
      onClicked: function(event) {
        if (suppressClick) {
          suppressClick = false
          return
        }
        if (event.button === Qt.MiddleButton) icon.middleClicked()
        else if (event.button === Qt.RightButton) icon.rightClicked()
        else icon.leftClicked()
      }
    }
  }
}
