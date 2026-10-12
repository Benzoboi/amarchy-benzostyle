import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import qs.Commons

// Windows 11 style quick settings, bottom-right above the corner bar.
// Open with Super+A or the button at the end of the corner bar.
// Tiles toggle Wi-Fi, Bluetooth, do-not-disturb, night light, stay awake and
// the power profile; sliders set volume and brightness.
Item {
  id: qs

  property bool open: false
  property var state: ({})
  property bool mixerOpen: false // the per-app volume list under the volume slider

  // apps playing sound (PipeWire output streams), like the Windows volume mixer
  readonly property var streams: {
    var out = []
    var nodes = Pipewire.nodes.values
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.isStream && n.isSink && n.audio) out.push(n) // playback (sink-side) streams
    }
    return out
  }

  PwObjectTracker { objects: qs.open ? qs.streams : [] }

  function streamName(n) {
    var p = n.properties || {}
    return p["application.name"] || n.description || n.nickname || n.name || "Alkalmazás"
  }

  function streamIcon(n) {
    var p = n.properties || {}
    var names = [p["application.icon-name"], p["application.process.binary"], p["application.name"]]
    for (var i = 0; i < names.length; i++) {
      if (!names[i]) continue
      var path = Quickshell.iconPath(String(names[i]).toLowerCase(), true)
      if (path.length > 0) return path
    }
    return Quickshell.iconPath("audio-volume-high", true)
  }

  function toggle() {
    qs.open = !qs.open
    if (qs.open) qs.refresh()
  }

  function refresh() {
    probe.running = false
    probe.running = true
  }

  function run(argv) {
    Util.execArgv(argv)
    refreshTimer.restart()
  }

  Timer {
    id: refreshTimer
    interval: 500
    onTriggered: qs.refresh()
  }

  // One line per value: key=value
  Process {
    id: probe
    command: ["sh", "-c", [
      'echo "wifi=$(nmcli radio wifi 2>/dev/null)"',
      'echo "ssid=$(nmcli -t -f active,ssid dev wifi 2>/dev/null | grep "^yes" | head -1 | cut -d: -f2-)"',
      'echo "bt=$(bluetoothctl show 2>/dev/null | grep -m1 Powered | awk "{print \\$2}")"',
      'echo "dnd=$(omarchy-shell notifications isDnd 2>/dev/null)"',
      'echo "night=$(omarchy toggle nightlight --status 2>/dev/null | grep -o "\\"enabled\\":[a-z]*" | cut -d: -f2)"',
      'echo "awake=$(omarchy toggle idle status 2>/dev/null | grep -o "\\"enabled\\":[a-z]*" | cut -d: -f2)"',
      'echo "profile=$(powerprofilesctl get 2>/dev/null)"',
      'echo "volume=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)"',
      'echo "bright=$(brightnessctl -m 2>/dev/null | head -1 | cut -d, -f4 | tr -d %)"',
      'b=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -1); [ -n "$b" ] && echo "bat=$(cat $b/capacity)" && echo "batstate=$(cat $b/status)"'
    ].join("; ")]
    stdout: StdioCollector {
      onStreamFinished: {
        var next = {}
        String(text).split("\n").forEach(function(line) {
          var i = line.indexOf("=")
          if (i > 0) next[line.slice(0, i)] = line.slice(i + 1).trim()
        })
        qs.state = next
      }
    }
  }

  readonly property bool wifiOn: state.wifi === "enabled"
  readonly property bool btOn: state.bt === "yes"
  readonly property bool dndOn: state.dnd === "on" || state.dnd === "true"
  readonly property bool nightOn: state.night === "true"
  readonly property bool awakeOn: state.awake === "true"
  readonly property real volume: {
    var m = /([0-9.]+)/.exec(state.volume || "")
    return m ? Math.min(1, Number(m[1])) : 0
  }
  readonly property bool muted: /MUTED/.test(state.volume || "")
  readonly property real brightness: state.bright ? Number(state.bright) / 100 : 0

  readonly property var profiles: ["power-saver", "balanced", "performance"]
  readonly property var profileNames: ({ "power-saver": "Energiatakarékos", "balanced": "Kiegyensúlyozott", "performance": "Teljesítmény" })

  PanelWindow {
    id: win

    screen: {
      var name = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
      var list = Quickshell.screens
      for (var i = 0; i < list.length; i++) {
        if (list[i].name === name) return list[i]
      }
      return list.length > 0 ? list[0] : null
    }
    visible: qs.open
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"

    WlrLayershell.namespace: "benzo-quick-settings"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: qs.open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // click outside closes
    MouseArea {
      anchors.fill: parent
      onClicked: qs.open = false
    }

    Item {
      anchors.fill: parent
      focus: qs.open
      Keys.onEscapePressed: qs.open = false
    }

    Rectangle {
      id: panel
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.rightMargin: 10
      anchors.bottomMargin: qs.open ? 68 : 52
      width: 360
      height: content.implicitHeight + 32
      radius: 18
      color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.97)
      border.width: 1
      border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)
      opacity: qs.open ? 1 : 0

      Behavior on anchors.bottomMargin {
        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
      }
      Behavior on opacity {
        NumberAnimation { duration: 150 }
      }

      MouseArea {
        anchors.fill: parent // swallow clicks on the panel
      }

      ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 16
        spacing: 14

        GridLayout {
          Layout.fillWidth: true
          columns: 3
          rowSpacing: 10
          columnSpacing: 10

          Tile {
            label: qs.wifiOn ? (qs.state.ssid || "Wi-Fi") : "Wi-Fi"
            glyph: qs.wifiOn ? "󰤨" : "󰤭"
            active: qs.wifiOn
            onClicked: qs.run(["nmcli", "radio", "wifi", qs.wifiOn ? "off" : "on"])
          }
          Tile {
            label: "Bluetooth"
            glyph: qs.btOn ? "󰂯" : "󰂲"
            active: qs.btOn
            onClicked: qs.run(["bluetoothctl", "power", qs.btOn ? "off" : "on"])
          }
          Tile {
            label: "Ne zavarjanak"
            glyph: qs.dndOn ? "󰂛" : "󰂚"
            active: qs.dndOn
            onClicked: qs.run(["omarchy-shell", "notifications", "setDnd", qs.dndOn ? "false" : "true"])
          }
          Tile {
            label: "Éjszakai fény"
            glyph: "󰖔"
            active: qs.nightOn
            onClicked: qs.run(["omarchy", "toggle", "nightlight"])
          }
          Tile {
            label: "Ébren tartás"
            glyph: "󰅶"
            active: qs.awakeOn
            onClicked: qs.run(["omarchy", "toggle", "idle", qs.awakeOn ? "allow-idle" : "stay-awake"])
          }
          Tile {
            label: qs.profileNames[qs.state.profile] || "Energiamód"
            glyph: qs.state.profile === "performance" ? "󰓅" : qs.state.profile === "power-saver" ? "󰌪" : "󰾅"
            active: qs.state.profile === "performance"
            onClicked: {
              var i = qs.profiles.indexOf(qs.state.profile)
              qs.run(["powerprofilesctl", "set", qs.profiles[(i + 1) % qs.profiles.length]])
            }
          }
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: 4

          SliderRow {
            glyph: qs.muted ? "󰖁" : qs.volume > 0.5 ? "󰕾" : "󰖀"
            value: qs.volume
            onGlyphClicked: qs.run(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
            onMoved: function(v) { Util.execArgv(["wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", v.toFixed(2)]) }
          }

          // › opens the volume mixer, like Windows 11
          IconButton {
            glyph: qs.mixerOpen ? "󰅀" : "󰅂"
            tip: "Hangerőkeverő"
            onClicked: qs.mixerOpen = !qs.mixerOpen
          }
        }

        // ---- volume mixer: one row per app playing sound ----
        ColumnLayout {
          visible: qs.mixerOpen
          Layout.fillWidth: true
          spacing: 6

          Text {
            text: "Hangerőkeverő"
            color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.6)
            font.family: Style.font.family
            font.pixelSize: 11
          }

          Text {
            visible: qs.streams.length === 0
            text: "Most egy alkalmazás sem ad ki hangot."
            color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.5)
            font.family: Style.font.family
            font.pixelSize: 12
          }

          Repeater {
            model: qs.streams

            RowLayout {
              id: streamRow
              required property var modelData
              Layout.fillWidth: true
              spacing: 8

              Image {
                Layout.preferredWidth: 20
                Layout.preferredHeight: 20
                sourceSize.width: 40
                sourceSize.height: 40
                source: qs.streamIcon(streamRow.modelData)
                smooth: true
                opacity: streamRow.modelData.audio && streamRow.modelData.audio.muted ? 0.35 : 1
                MouseArea {
                  anchors.fill: parent
                  cursorShape: Qt.PointingHandCursor
                  onClicked: if (streamRow.modelData.audio) streamRow.modelData.audio.muted = !streamRow.modelData.audio.muted
                }
              }

              ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                  Layout.fillWidth: true
                  text: qs.streamName(streamRow.modelData)
                  elide: Text.ElideRight
                  color: Color.foreground
                  font.family: Style.font.family
                  font.pixelSize: 11
                }
                SliderRow {
                  glyph: streamRow.modelData.audio && streamRow.modelData.audio.muted ? "󰖁" : ""
                  value: streamRow.modelData.audio ? streamRow.modelData.audio.volume : 0
                  onGlyphClicked: if (streamRow.modelData.audio) streamRow.modelData.audio.muted = false
                  onMoved: function(v) { if (streamRow.modelData.audio) streamRow.modelData.audio.volume = v }
                }
              }
            }
          }
        }

        SliderRow {
          visible: qs.state.bright !== undefined && qs.state.bright !== ""
          glyph: "󰃟"
          value: qs.brightness
          onMoved: function(v) { Util.execArgv(["brightnessctl", "-q", "set", Math.max(1, Math.round(v * 100)) + "%"]) }
        }

        Rectangle {
          Layout.fillWidth: true
          Layout.preferredHeight: 1
          color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.1)
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: 6

          Text {
            visible: !!qs.state.bat
            text: (qs.state.batstate === "Charging" ? "󰂄 " : "󰁹 ") + (qs.state.bat || "") + "%"
            color: Color.foreground
            font.family: Style.font.family
            font.pixelSize: 13
          }

          Item { Layout.fillWidth: true }

          IconButton {
            glyph: "󰂚"
            tip: "Értesítések"
            onClicked: { qs.open = false; Util.execArgv(["omarchy-shell", "notifications", "showHistory"]) }
          }
          IconButton {
            glyph: "󰒓"
            tip: "Beállítások"
            onClicked: { qs.open = false; Util.execArgv(["omarchy-menu", "toggle", "root"]) }
          }
          IconButton {
            glyph: "󰐥"
            tip: "Kikapcsolás"
            onClicked: { qs.open = false; Util.execArgv(["omarchy-shell", "omarchy.power", "toggle"]) }
          }
        }
      }
    }
  }

  component Tile: Rectangle {
    id: tile
    property string label: ""
    property string glyph: ""
    property bool active: false
    signal clicked()

    Layout.fillWidth: true
    Layout.preferredHeight: 64
    radius: 12
    color: active ? Color.accent : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, tileMouse.containsMouse ? 0.12 : 0.06)
    border.width: active ? 0 : 1
    border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.08)

    Behavior on color {
      ColorAnimation { duration: 120 }
    }

    ColumnLayout {
      anchors.centerIn: parent
      width: parent.width - 12
      spacing: 4

      Text {
        Layout.alignment: Qt.AlignHCenter
        text: tile.glyph
        color: tile.active ? Color.background : Color.foreground
        font.family: Style.font.family
        font.pixelSize: 18
      }
      Text {
        Layout.fillWidth: true
        horizontalAlignment: Text.AlignHCenter
        text: tile.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: tile.active ? Color.background : Color.foreground
        font.family: Style.font.family
        font.pixelSize: 11
      }
    }

    MouseArea {
      id: tileMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: tile.clicked()
    }
  }

  component SliderRow: RowLayout {
    id: sliderRow
    property string glyph: ""
    property real value: 0
    signal moved(real v)
    signal glyphClicked()

    Layout.fillWidth: true
    spacing: 12

    Text {
      text: sliderRow.glyph
      color: Color.foreground
      font.family: Style.font.family
      font.pixelSize: 18
      MouseArea {
        anchors.fill: parent
        anchors.margins: -6
        cursorShape: Qt.PointingHandCursor
        onClicked: sliderRow.glyphClicked()
      }
    }

    Item {
      id: track
      Layout.fillWidth: true
      Layout.preferredHeight: 22

      property real shown: dragArea.pressed ? dragArea.dragValue : sliderRow.value

      Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: 4
        radius: 2
        color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.16)

        Rectangle {
          width: parent.width * track.shown
          height: parent.height
          radius: 2
          color: Color.accent
        }
      }

      Rectangle {
        x: track.shown * (track.width - width)
        anchors.verticalCenter: parent.verticalCenter
        width: 18
        height: 18
        radius: 9
        color: Color.accent
        border.width: 3
        border.color: Color.background
      }

      MouseArea {
        id: dragArea
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        property real dragValue: 0
        function update(x) {
          dragValue = Math.max(0, Math.min(1, x / width))
          sliderRow.moved(dragValue)
        }
        onPressed: function(e) { update(e.x) }
        onPositionChanged: function(e) { if (pressed) update(e.x) }
        onReleased: refreshTimer.restart()
      }
    }

    Text {
      Layout.preferredWidth: 34
      horizontalAlignment: Text.AlignRight
      text: Math.round(track.shown * 100) + "%"
      color: Color.foreground
      font.family: Style.font.family
      font.pixelSize: 12
    }
  }

  component IconButton: Rectangle {
    id: btn
    property string glyph: ""
    property string tip: ""
    signal clicked()

    Layout.preferredWidth: 34
    Layout.preferredHeight: 34
    radius: 17
    color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, btnMouse.containsMouse ? 0.12 : 0)

    Text {
      anchors.centerIn: parent
      text: btn.glyph
      color: Color.foreground
      font.family: Style.font.family
      font.pixelSize: 16
    }

    MouseArea {
      id: btnMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: btn.clicked()
    }
  }
}
