import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs.Commons

// Windows 11 style start menu: state and actions. The dock's apps button opens
// it and the dock itself grows upward into the menu (AppsBlock.qml is drawn
// inside the dock). Right click on an app: open, pin, desktop shortcut,
// update, uninstall.
Item {
  id: start

  required property var dock // Dock.qml root: pinning, shortcuts

  property bool open: false
  property string query: ""
  property string screenName: "" // the menu stays on the screen it opened on
  property var menuApp: null // app the right-click menu is for
  property real menuX: 0
  property real menuY: 0
  property var confirmApp: null // app waiting for the uninstall confirmation

  function toggle() {
    start.open = !start.open
    if (start.open) {
      start.screenName = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
      start.query = ""
      start.menuApp = null
      start.confirmApp = null
    }
  }

  function close() {
    start.open = false
    start.menuApp = null
    start.confirmApp = null
  }

  readonly property var apps: {
    var q = start.query.trim().toLowerCase()
    var list = DesktopEntries.applications.values.filter(function(e) {
      if (e.noDisplay || !e.id) return false
      if (!q) return true
      var hay = (e.name + " " + (e.genericName || "") + " " + (e.comment || "") + " " + e.id).toLowerCase()
      return q.split(/\s+/).every(function(w) { return hay.indexOf(w) !== -1 })
    })
    list.sort(function(a, b) { return a.name.localeCompare(b.name, "hu") })
    return list
  }

  function iconOf(entry) {
    var path = Quickshell.iconPath(entry.icon || entry.id, true)
    return path.length > 0 ? path : Quickshell.iconPath("application-x-executable", true)
  }

  function launch(entry) {
    start.close()
    Util.execArgv(["uwsm-app", "--", "gtk-launch", entry.id])
  }

  function update(entry) {
    start.close()
    Util.execArgv(["omarchy-launch-floating-terminal-with-presentation", "benzo-app-update", entry.id])
  }

  function uninstall(entry) {
    start.close()
    Util.execArgv([Quickshell.env("OMARCHY_PATH") + "/bin/omarchy-remove-launcher-entry", entry.id, entry.name])
  }
}
