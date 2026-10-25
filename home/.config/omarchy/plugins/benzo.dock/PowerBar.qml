import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.Commons

// Small tray in the bottom-left corner: lock, sleep, log out, restart, shut down.
// Log out / restart / shut down ask for a second click (the button turns red),
// so a stray click can't end the session. Hides with maximized windows, like
// the dock and the corner bar.
Item {
  id: power

  required property var dock // Dock.qml root: maximizedOn()

  readonly property var actions: [
    { glyph: "󰌾", tip: "Zárolás", argv: ["omarchy", "system", "lock"] },
    { glyph: "󰤄", tip: "Alvó mód", argv: ["systemctl", "suspend"] },
    { glyph: "󰍃", tip: "Kijelentkezés", argv: ["omarchy", "system", "logout"], confirm: true },
    { glyph: "󰜉", tip: "Újraindítás", argv: ["omarchy", "system", "reboot"], confirm: true },
    { glyph: "󰐥", tip: "Kikapcsolás", argv: ["omarchy", "system", "shutdown"], confirm: true }
  ]

  Variants {
    model: Quickshell.screens

    PanelWindow {
      id: win
      required property var modelData

      // which button waits for its confirming second click (-1: none)
      property int armed: -1

      // Hidden while a maximized window covers the screen; then the mouse at
      // the bottom edge in the bottom-left corner brings it out, on its own
      // (the dock and the corner bar have their own parts of the edge), and
      // it stays out while the mouse is on it.
      readonly property bool covered: power.dock.maximizedOn(modelData)
      property bool revealed: false
      readonly property bool shown: !covered || revealed

      onCoveredChanged: if (!covered) revealed = false

      HoverHandler {
        id: hover
        onHoveredChanged: {
          if (hovered) {
            hideTimer.stop()
            win.revealed = true
          } else {
            hideTimer.restart()
          }
        }
      }

      Timer {
        id: hideTimer
        interval: power.dock.hideDelay
        onTriggered: win.revealed = hover.hovered
      }

      screen: modelData
      anchors { bottom: true; left: true }
      // the window reaches the screen edge (the pill keeps its 6 px gap), so
      // the bottom-edge strip below can catch the mouse
      implicitWidth: Math.max(pill.width + 186, power.dock.cornerZone) // room for the tooltips
      implicitHeight: pill.height + 40 // room for the tooltip above
      exclusionMode: ExclusionMode.Ignore
      color: "transparent"
      mask: Region { item: win.shown ? pill : edgeTrigger }

      Item {
        id: edgeTrigger
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        width: power.dock.cornerZone
        height: 3
      }

      WlrLayershell.namespace: "benzo-power"
      WlrLayershell.layer: WlrLayer.Top
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      Timer {
        id: disarm
        interval: 3000
        onTriggered: win.armed = -1
      }

      Rectangle {
        id: pill
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 6
        anchors.left: parent.left
        anchors.leftMargin: 6
        opacity: win.shown ? 1 : 0
        Behavior on opacity {
          NumberAnimation { duration: 120 }
        }
        width: buttons.implicitWidth + 12
        height: 34
        radius: height / 2
        color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.92)
        border.width: 1
        border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

        RowLayout {
          id: buttons
          anchors.centerIn: parent
          spacing: 2

          Repeater {
            model: power.actions

            Rectangle {
              id: btn
              required property var modelData
              required property int index
              readonly property bool armed: win.armed === index

              Layout.preferredWidth: 28
              Layout.preferredHeight: 28
              radius: 14
              color: armed ? "#c42b1c" : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, btnMouse.containsMouse ? 0.14 : 0)

              Behavior on color {
                ColorAnimation { duration: 100 }
              }

              Text {
                anchors.centerIn: parent
                text: btn.modelData.glyph
                color: btn.armed ? "white" : Color.foreground
                font.family: Style.font.family
                font.pixelSize: 15
              }

              // tooltip above the button
              Rectangle {
                visible: btnMouse.containsMouse || btn.armed
                anchors.bottom: parent.top
                anchors.bottomMargin: 8
                anchors.left: parent.left
                width: tipText.implicitWidth + 16
                height: tipText.implicitHeight + 8
                radius: 6
                color: btn.armed ? "#c42b1c" : Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.95)
                border.width: btn.armed ? 0 : 1
                border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

                Text {
                  id: tipText
                  anchors.centerIn: parent
                  text: btn.armed ? btn.modelData.tip + "? Kattints újra" : btn.modelData.tip
                  color: btn.armed ? "white" : Color.foreground
                  font.family: Style.font.family
                  font.pixelSize: 12
                }
              }

              MouseArea {
                id: btnMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (btn.modelData.confirm && !btn.armed) {
                    win.armed = btn.index
                    disarm.restart()
                    return
                  }
                  win.armed = -1
                  Util.execArgv(btn.modelData.argv)
                }
              }
            }
          }
        }
      }
    }
  }
}
