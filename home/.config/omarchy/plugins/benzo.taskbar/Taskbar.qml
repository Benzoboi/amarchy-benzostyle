import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Ui

// Windows-style taskbar. Minimized windows live on the special:minimized workspace.
// Left click: focus / minimize (if already focused) / restore (if minimized).
// Middle click: close.
BarWidget {
  id: root
  moduleName: "benzo.taskbar"

  readonly property string minimizedWorkspace: "special:minimized"
  readonly property int buttonWidth: Number(setting("buttonWidth", 170))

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
    var icon = entry && entry.icon ? entry.icon : id
    var path = Quickshell.iconPath(icon, true)
    return path.length > 0 ? path : Quickshell.iconPath("application-x-executable", true)
  }

  function dispatch(lua) {
    if (root.bar) root.bar.run("hyprctl dispatch " + Util.shellQuote(lua))
  }

  function activate(toplevel) {
    var target = "\"" + root.windowSelector(toplevel) + "\""
    if (root.isMinimized(toplevel)) {
      var ws = Hyprland.focusedWorkspace ? String(Hyprland.focusedWorkspace.id) : "1"
      root.dispatch("hl.dsp.window.move({ workspace = \"" + ws + "\", window = " + target + " })")
      root.dispatch("hl.dsp.focus({ window = " + target + " })")
    } else if (toplevel.activated) {
      root.dispatch("hl.dsp.window.move({ workspace = \"" + root.minimizedWorkspace + "\", follow = false, window = " + target + " })")
    } else {
      root.dispatch("hl.dsp.focus({ window = " + target + " })")
    }
  }

  function close(toplevel) {
    root.dispatch("hl.dsp.window.close({ window = \"" + root.windowSelector(toplevel) + "\" })")
  }

  visible: !vertical
  implicitWidth: visible ? row.implicitWidth + Style.space(4) : 0
  implicitHeight: barSize

  RowLayout {
    id: row
    anchors.verticalCenter: parent.verticalCenter
    anchors.left: parent.left
    anchors.leftMargin: Style.space(2)
    spacing: Style.space(2)

    Repeater {
      model: Hyprland.toplevels

      Rectangle {
        id: task
        required property var modelData

        readonly property bool minimized: root.isMinimized(modelData)
        readonly property bool focused: modelData.activated && !minimized
        readonly property color fg: root.bar ? root.bar.barForeground : Color.foreground

        Layout.preferredWidth: root.buttonWidth
        Layout.preferredHeight: root.barSize - 4
        radius: 4
        color: focused ? Qt.rgba(fg.r, fg.g, fg.b, 0.18)
             : mouse.containsMouse ? Qt.rgba(fg.r, fg.g, fg.b, 0.10)
             : "transparent"
        opacity: minimized ? 0.5 : 1

        Rectangle {
          anchors.bottom: parent.bottom
          anchors.horizontalCenter: parent.horizontalCenter
          width: task.focused ? parent.width - 8 : 0
          height: 2
          radius: 1
          color: task.fg
        }

        Image {
          id: icon
          anchors.left: parent.left
          anchors.leftMargin: 6
          anchors.verticalCenter: parent.verticalCenter
          width: 16
          height: 16
          sourceSize.width: 16
          sourceSize.height: 16
          source: root.iconFor(task.modelData)
          asynchronous: true
        }

        Text {
          anchors.left: icon.right
          anchors.leftMargin: 6
          anchors.right: parent.right
          anchors.rightMargin: 6
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: task.modelData.title || root.appId(task.modelData)
          color: task.fg
          font.family: root.bar ? root.bar.fontFamily : Style.font.family
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }

        MouseArea {
          id: mouse
          anchors.fill: parent
          hoverEnabled: true
          acceptedButtons: Qt.LeftButton | Qt.MiddleButton
          cursorShape: Qt.PointingHandCursor
          onClicked: function(event) {
            if (event.button === Qt.MiddleButton) root.close(task.modelData)
            else root.activate(task.modelData)
          }
          onEntered: if (root.bar) root.bar.showTooltip(task, task.modelData.title)
          onExited: if (root.bar) root.bar.hideTooltip(task)
        }
      }
    }
  }
}
