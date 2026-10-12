import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons

// Alt+Tab overlay. The switching itself lives in ~/.config/hypr/alttab.lua;
// this only draws it: live previews of the windows in most-recently-used
// order, the selected one highlighted. Hover selects, click switches.
Item {
  id: switcher

  required property var dock // Dock.qml root: icons and app ids

  property var items: []   // window addresses ("0x...")
  property int index: 0
  property bool prepared: false // mapped and filled, still invisible
  property bool open: false     // shown

  // The first call maps the overlay invisibly and reveals it a moment later;
  // a quick Alt+Tab tap hides it before that, so nothing flashes.
  function show(json) {
    var data = JSON.parse(json)
    switcher.items = data.items || []
    switcher.index = data.index || 0
    if (switcher.items.length === 0) return switcher.hide()
    switcher.prepared = true
    if (!switcher.open && !revealTimer.running) revealTimer.restart()
  }

  function hide() {
    revealTimer.stop()
    switcher.open = false
    switcher.prepared = false
  }

  Timer {
    id: revealTimer
    interval: 70
    onTriggered: switcher.open = switcher.prepared
  }

  function toplevelFor(address) {
    var want = String(address).toLowerCase()
    var list = Hyprland.toplevels.values
    for (var i = 0; i < list.length; i++) {
      if (switcher.dock.normAddress(list[i].address) === want) return list[i]
    }
    return null
  }

  function lua(code) {
    Util.execArgv(["hyprctl", "repl", code])
  }

  PanelWindow {
    id: overlay

    // on the monitor that has focus
    screen: {
      var name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
      var list = Quickshell.screens
      for (var i = 0; i < list.length; i++) {
        if (list[i].name === name) return list[i]
      }
      return list.length > 0 ? list[0] : null
    }
    visible: switcher.prepared
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    WlrLayershell.namespace: "benzo-switcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    Rectangle {
      id: panel
      anchors.centerIn: parent
      width: Math.min(overlay.width - 80, cards.implicitWidth + 40)
      height: Math.min(overlay.height - 80, cards.implicitHeight + 40)
      radius: 20
      color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.9)
      border.width: 1
      border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)
      opacity: switcher.open ? 1 : 0
      scale: switcher.open ? 1 : 0.97

      Behavior on opacity {
        NumberAnimation { duration: 60; easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: 70; easing.type: Easing.OutCubic }
      }

      Flow {
        id: cards
        anchors.centerIn: parent
        width: Math.min(overlay.width - 120, Math.max(1, switcher.items.length) * 252)
        spacing: 12

        Repeater {
          model: switcher.items

          Rectangle {
            id: card
            required property var modelData
            required property int index

            readonly property var toplevel: switcher.toplevelFor(modelData)
            readonly property bool selected: index === switcher.index

            width: 240
            height: 176
            radius: 14
            color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, selected ? 0.16 : cardMouse.containsMouse ? 0.1 : 0.04)
            border.width: selected ? 3 : 1
            border.color: selected ? Color.accent : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.1)

            Behavior on color {
              ColorAnimation { duration: 90 }
            }

            Item {
              id: thumb
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.margins: 10
              height: 120
              clip: true

              ScreencopyView {
                id: shot
                anchors.centerIn: parent
                captureSource: card.toplevel ? card.toplevel.wayland : null
                live: switcher.prepared
                constraintSize: Qt.size(thumb.width, thumb.height)
              }

              Image {
                visible: !shot.hasContent
                anchors.centerIn: parent
                width: 56
                height: 56
                sourceSize.width: 112
                sourceSize.height: 112
                source: card.toplevel ? switcher.dock.iconFor(card.toplevel) : ""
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
                source: card.toplevel ? switcher.dock.iconFor(card.toplevel) : ""
                smooth: true
              }

              Text {
                Layout.fillWidth: true
                text: card.toplevel ? (card.toplevel.title || switcher.dock.appId(card.toplevel)) : ""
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
              onEntered: {
                switcher.index = card.index
                switcher.lua("benzo_switcher_select(" + card.index + ")")
              }
              onClicked: {
                switcher.open = false
                switcher.lua("benzo_switcher_pick(" + card.index + ")")
              }
            }
          }
        }
      }
    }
  }
}
