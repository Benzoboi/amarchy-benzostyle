import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons

// Windows Task View (Win+Tab): live previews of the windows on this desktop
// (workspace) on top, every desktop at the bottom with a "new desktop" card.
// Click a window to switch to it, × closes it, drag it onto a desktop to move
// it there. Click a desktop to go to it. Esc or a click on the background closes.
Item {
  id: view

  required property var dock // Dock.qml root: icons, app ids, addresses

  property bool open: false

  function toggle() {
    view.open = !view.open
  }

  function close() {
    view.open = false
  }

  function hyprctl(lua) {
    Util.execArgv(["hyprctl", "dispatch", lua])
  }

  readonly property var monitor: Hyprland.focusedMonitor
  readonly property int activeWs: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : 1

  // regular workspaces on this monitor that have windows, plus the active one
  readonly property var desktops: {
    Hyprland.toplevels.values
    var ids = {}
    ids[view.activeWs] = true
    Hyprland.workspaces.values.forEach(function(ws) {
      if (ws.id > 0 && ws.monitor && view.monitor && ws.monitor.name === view.monitor.name && ws.toplevels.values.length > 0)
        ids[ws.id] = true
    })
    return Object.keys(ids).map(Number).sort(function(a, b) { return a - b })
  }

  function windowsOn(wsId) {
    return Hyprland.toplevels.values.filter(function(t) { return t.workspace && t.workspace.id === wsId })
  }

  readonly property var windows: { Hyprland.toplevels.values; return view.windowsOn(view.activeWs) }

  function focusWindow(t) {
    view.close()
    view.hyprctl("hl.dsp.focus({ window = \"" + view.dock.windowSelector(t) + "\" })")
  }

  function closeWindow(t) {
    view.hyprctl("hl.dsp.window.close({ window = \"" + view.dock.windowSelector(t) + "\" })")
  }

  function goTo(wsId) {
    view.close()
    view.hyprctl("hl.dsp.focus({ workspace = " + wsId + " })")
  }

  function moveTo(t, wsId) {
    view.hyprctl("hl.dsp.window.move({ workspace = \"" + wsId + "\", follow = false, window = \"" + view.dock.windowSelector(t) + "\" })")
  }

  // the first free workspace number for a new desktop
  function newDesktop() {
    var used = {}
    Hyprland.workspaces.values.forEach(function(ws) { used[ws.id] = true })
    var id = 1
    while (used[id]) id++
    view.goTo(id)
  }

  PanelWindow {
    id: win

    screen: {
      var name = view.monitor ? view.monitor.name : ""
      var list = Quickshell.screens
      for (var i = 0; i < list.length; i++) {
        if (list[i].name === name) return list[i]
      }
      return list.length > 0 ? list[0] : null
    }
    visible: view.open
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    WlrLayershell.namespace: "benzo-taskview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: view.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

    Rectangle {
      anchors.fill: parent
      color: Qt.rgba(0, 0, 0, 0.55)
      opacity: view.open ? 1 : 0

      Behavior on opacity {
        NumberAnimation { duration: 140 }
      }
    }

    MouseArea {
      anchors.fill: parent
      onClicked: view.close()
    }

    Item {
      anchors.fill: parent
      focus: view.open
      Keys.onEscapePressed: view.close()
    }

    // ---- windows of the current desktop ----
    Flow {
      id: cards
      z: 5 // dragged cards pass over the desktops row
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.top: parent.top
      anchors.topMargin: 60
      width: Math.min(parent.width - 120, Math.max(1, view.windows.length) * 344)
      spacing: 24

      Repeater {
        model: view.windows

        Item {
          id: card
          required property var modelData
          width: 320
          height: 230

          // moved by the drag; the card's body follows it, and it carries the
          // drag to the desktop cards below
          Item {
            id: dragTarget
            width: card.width
            height: card.height
            Drag.active: cardMouse.drag.active
            Drag.keys: ["benzo-window"]
            Drag.source: card
            Drag.hotSpot.x: width / 2
            Drag.hotSpot.y: height / 2
          }

          Rectangle {
            id: cardBody
            x: cardMouse.drag.active ? dragTarget.x : 0
            y: cardMouse.drag.active ? dragTarget.y : 0
            width: card.width
            height: card.height
            radius: 14
            scale: cardMouse.drag.active ? 0.6 : 1
            color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.95)
            border.width: cardMouse.containsMouse ? 2 : 1
            border.color: cardMouse.containsMouse ? Color.accent : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

            Behavior on scale {
              NumberAnimation { duration: 120 }
            }

            RowLayout {
              id: titleRow
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.margins: 10
              spacing: 8

              Image {
                Layout.preferredWidth: 18
                Layout.preferredHeight: 18
                sourceSize.width: 36
                sourceSize.height: 36
                source: view.dock.iconFor(card.modelData)
                smooth: true
              }

              Text {
                Layout.fillWidth: true
                text: card.modelData.title || view.dock.appId(card.modelData)
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: Color.foreground
                font.family: Style.font.family
                font.pixelSize: 12
              }

              Rectangle {
                Layout.preferredWidth: 22
                Layout.preferredHeight: 22
                radius: 11
                color: closeMouse.containsMouse ? "#c42b1c" : "transparent"
                Text {
                  anchors.centerIn: parent
                  text: "󰅖"
                  color: closeMouse.containsMouse ? "white" : Color.foreground
                  font.family: Style.font.family
                  font.pixelSize: 13
                }
                MouseArea {
                  id: closeMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: view.closeWindow(card.modelData)
                }
              }
            }

            Item {
              id: thumb
              anchors.top: titleRow.bottom
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              anchors.margins: 10
              clip: true

              ScreencopyView {
                id: shot
                anchors.centerIn: parent
                captureSource: card.modelData.wayland
                live: view.open
                constraintSize: Qt.size(thumb.width, thumb.height)
              }

              Image {
                visible: !shot.hasContent
                anchors.centerIn: parent
                width: 64
                height: 64
                sourceSize.width: 128
                sourceSize.height: 128
                source: view.dock.iconFor(card.modelData)
                smooth: true
              }
            }
          }

          MouseArea {
            id: cardMouse
            anchors.fill: parent
            anchors.topMargin: 40 // the title row has the close button
            hoverEnabled: true
            cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
            drag.target: dragTarget
            drag.threshold: 10
            onClicked: view.focusWindow(card.modelData)
            onReleased: {
              if (drag.active) dragTarget.Drag.drop()
              dragTarget.x = 0
              dragTarget.y = 0
            }
          }
        }
      }
    }

    Text {
      visible: view.windows.length === 0
      anchors.centerIn: parent
      text: "Ezen az asztalon nincs ablak"
      color: "white"
      font.family: Style.font.family
      font.pixelSize: 16
    }

    // ---- desktops ----
    Rectangle {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 90
      width: desktopRow.implicitWidth + 32
      height: desktopRow.implicitHeight + 28
      radius: 18
      color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.9)
      border.width: 1
      border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

      MouseArea {
        anchors.fill: parent // keep clicks off the background
      }

      RowLayout {
        id: desktopRow
        anchors.centerIn: parent
        spacing: 14

        Repeater {
          model: view.desktops

          Rectangle {
            id: deskCard
            required property var modelData
            readonly property bool current: modelData === view.activeWs
            readonly property var apps: { Hyprland.toplevels.values; return view.windowsOn(modelData) }

            Layout.preferredWidth: 180
            Layout.preferredHeight: 110
            radius: 12
            color: drop.containsDrag ? Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, 0.3)
              : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, deskMouse.containsMouse ? 0.14 : 0.06)
            border.width: current || drop.containsDrag ? 2 : 1
            border.color: current || drop.containsDrag ? Color.accent : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

            Text {
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.margins: 10
              text: "Asztal " + deskCard.modelData
              color: Color.foreground
              font.family: Style.font.family
              font.pixelSize: 12
              font.weight: deskCard.current ? Font.DemiBold : Font.Normal
            }

            // the apps on that desktop
            Row {
              anchors.left: parent.left
              anchors.bottom: parent.bottom
              anchors.margins: 10
              spacing: 6

              Repeater {
                model: deskCard.apps.slice(0, 6)
                Image {
                  required property var modelData
                  width: 24
                  height: 24
                  sourceSize.width: 48
                  sourceSize.height: 48
                  source: view.dock.iconFor(modelData)
                  smooth: true
                }
              }

              Text {
                visible: deskCard.apps.length === 0
                text: "üres"
                color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.5)
                font.family: Style.font.family
                font.pixelSize: 11
              }
            }

            MouseArea {
              id: deskMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: view.goTo(deskCard.modelData)
            }

            DropArea {
              id: drop
              anchors.fill: parent
              keys: ["benzo-window"]
              onDropped: function(d) {
                if (d.source && d.source.modelData) view.moveTo(d.source.modelData, deskCard.modelData)
              }
            }
          }
        }

        // new desktop
        Rectangle {
          Layout.preferredWidth: 110
          Layout.preferredHeight: 110
          radius: 12
          color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, newMouse.containsMouse ? 0.14 : 0.06)
          border.width: 1
          border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

          Column {
            anchors.centerIn: parent
            spacing: 4
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: "󰐕"
              color: Color.foreground
              font.family: Style.font.family
              font.pixelSize: 24
            }
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              text: "Új asztal"
              color: Color.foreground
              font.family: Style.font.family
              font.pixelSize: 11
            }
          }

          MouseArea {
            id: newMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: view.newDesktop()
          }
        }
      }
    }
  }
}
