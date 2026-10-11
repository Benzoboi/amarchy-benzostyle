import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons

// Windows 11 snap layouts: resting the pointer on a title bar's maximize
// button (hyprbars hover_action) opens this under the button. Each mini
// screen is a layout; clicking one of its zones snaps the window there.
Item {
  id: layouts

  property string address: ""
  property real gx: 0 // button bottom center, global coordinates
  property real gy: 0
  property bool open: false
  property bool entered: false

  readonly property var choices: [
    [{ zone: "left", x: 0, y: 0, w: 0.5, h: 1 }, { zone: "right", x: 0.5, y: 0, w: 0.5, h: 1 }],
    [{ zone: "topleft", x: 0, y: 0, w: 0.5, h: 0.5 }, { zone: "topright", x: 0.5, y: 0, w: 0.5, h: 0.5 },
     { zone: "bottomleft", x: 0, y: 0.5, w: 0.5, h: 0.5 }, { zone: "bottomright", x: 0.5, y: 0.5, w: 0.5, h: 0.5 }],
    [{ zone: "max", x: 0, y: 0, w: 1, h: 1 }]
  ]

  function show(address, x, y) {
    layouts.address = address
    layouts.gx = x
    layouts.gy = y
    layouts.entered = false
    layouts.open = true
    neverEntered.restart()
  }

  function pick(zone) {
    layouts.open = false
    Util.execArgv(["hyprctl", "repl", "hl.plugin.winsnap.snap_window(\"" + layouts.address + "\", \"" + zone + "\")"])
  }

  // closes by itself if the pointer never comes over
  Timer {
    id: neverEntered
    interval: 1500
    onTriggered: if (!layouts.entered) layouts.open = false
  }

  Timer {
    id: leaveTimer
    interval: 350
    onTriggered: if (!panelHover.hovered) layouts.open = false
  }

  PanelWindow {
    id: win

    // the screen containing the button
    screen: {
      var list = Quickshell.screens
      for (var i = 0; i < list.length; i++) {
        var s = list[i]
        if (layouts.gx >= s.x && layouts.gx < s.x + s.width && layouts.gy >= s.y && layouts.gy < s.y + s.height) return s
      }
      return list.length > 0 ? list[0] : null
    }
    visible: layouts.open
    anchors { top: true; left: true }
    margins {
      left: win.screen ? Math.max(8, Math.min(win.screen.width - win.implicitWidth - 8, layouts.gx - win.screen.x - win.implicitWidth / 2)) : 0
      top: win.screen ? layouts.gy - win.screen.y + 4 : 0
    }
    implicitWidth: row.implicitWidth + 24
    implicitHeight: row.implicitHeight + 24
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    WlrLayershell.namespace: "benzo-snap-layouts"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Rectangle {
      anchors.fill: parent
      radius: 14
      color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.97)
      border.width: 1
      border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.14)
      opacity: layouts.open ? 1 : 0

      Behavior on opacity {
        NumberAnimation { duration: 120 }
      }

      HoverHandler {
        id: panelHover
        onHoveredChanged: {
          if (hovered) layouts.entered = true
          else leaveTimer.restart()
        }
      }

      RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 10

        Repeater {
          model: layouts.choices

          // one mini screen
          Item {
            id: mini
            required property var modelData
            Layout.preferredWidth: 96
            Layout.preferredHeight: 60

            Repeater {
              model: mini.modelData

              Rectangle {
                id: zoneRect
                required property var modelData
                x: modelData.x * mini.width + 2
                y: modelData.y * mini.height + 2
                width: modelData.w * mini.width - 4
                height: modelData.h * mini.height - 4
                radius: 5
                color: zoneMouse.containsMouse ? Color.accent : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.14)
                border.width: 1
                border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, zoneMouse.containsMouse ? 0 : 0.2)

                Behavior on color {
                  ColorAnimation { duration: 80 }
                }

                MouseArea {
                  id: zoneMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: layouts.pick(zoneRect.modelData.zone)
                }
              }
            }
          }
        }
      }
    }
  }
}
