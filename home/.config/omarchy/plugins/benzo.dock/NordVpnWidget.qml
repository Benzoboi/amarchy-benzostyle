import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons

// Desktop widget: NordVPN status and quick connect, through the `nordvpn` CLI.
// Shows protected / not protected, the server, country, IP, uptime and
// traffic; one button connects to the fastest server or disconnects; chips
// connect to favourite countries.
Item {
  id: vpn

  implicitWidth: 282
  implicitHeight: 312

  property var info: ({})        // parsed `nordvpn status` (key -> value)
  property string error: ""
  property string busy: ""        // "connect" / "disconnect" while a command runs
  property string target: ""      // country being connected to

  readonly property bool connected: String(info["Status"] || "") === "Connected"
  readonly property bool connecting: busy !== "" || String(info["Status"] || "") === "Connecting"

  readonly property var countries: [
    { id: "Hungary", label: "HU" },
    { id: "Austria", label: "AT" },
    { id: "Germany", label: "DE" },
    { id: "Netherlands", label: "NL" },
    { id: "United_States", label: "US" }
  ]

  function refresh() {
    statusProc.running = false
    statusProc.running = true
  }

  function connectTo(country) {
    vpn.busy = "connect"
    vpn.target = country || ""
    cmdProc.command = country ? ["nordvpn", "connect", country] : ["nordvpn", "connect"]
    cmdProc.running = true
  }

  function disconnect() {
    vpn.busy = "disconnect"
    cmdProc.command = ["nordvpn", "disconnect"]
    cmdProc.running = true
  }

  Component.onCompleted: refresh()

  Timer {
    interval: vpn.connecting ? 2000 : 8000
    repeat: true
    running: true
    onTriggered: vpn.refresh()
  }

  Process {
    id: statusProc
    command: ["nordvpn", "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        var out = String(text)
        if (/Permission denied|grant necessary permissions/i.test(out)) {
          vpn.error = "Nincs jogosultság: jelentkezz ki és be."
          return
        }
        if (/daemon|socket|not running/i.test(out) && !/Status:/.test(out)) {
          vpn.error = "A NordVPN szolgáltatás nem fut."
          return
        }
        var next = {}
        out.split("\n").forEach(function(line) {
          var i = line.indexOf(":")
          if (i > 0) next[line.slice(0, i).replace(/^[\s\-\\|/]+/, "").trim()] = line.slice(i + 1).trim()
        })
        vpn.info = next
        vpn.error = ""
      }
    }
  }

  Process {
    id: cmdProc
    onExited: {
      vpn.busy = ""
      vpn.target = ""
      vpn.refresh()
    }
  }

  function huUptime(text) {
    return String(text || "")
      .replace(/(\d+) hours?/, "$1 óra").replace(/(\d+) minutes?/, "$1 perc").replace(/(\d+) seconds?/, "$1 mp")
  }

  readonly property color good: "#3ecf8e"
  readonly property color bad: "#e5534b"

  Rectangle {
    anchors.fill: parent
    radius: 22
    color: Qt.rgba(0.07, 0.09, 0.15, 0.94)
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.08)
    clip: true

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 14
      spacing: 8

      // header
      RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Rectangle {
          Layout.preferredWidth: 30
          Layout.preferredHeight: 30
          radius: 9
          color: "#4687ff"
          Text {
            anchors.centerIn: parent
            text: "󰖂"
            color: "white"
            font.family: Style.font.family
            font.pixelSize: 16
          }
        }

        Text {
          Layout.fillWidth: true
          text: "NordVPN"
          color: "white"
          font.family: Style.font.family
          font.pixelSize: 14
          font.weight: Font.DemiBold
        }
      }

      // status
      RowLayout {
        Layout.fillWidth: true
        spacing: 10

        Rectangle {
          Layout.preferredWidth: 44
          Layout.preferredHeight: 44
          radius: 22
          color: Qt.rgba((vpn.connected ? vpn.good : vpn.bad).r, (vpn.connected ? vpn.good : vpn.bad).g, (vpn.connected ? vpn.good : vpn.bad).b, 0.18)
          Text {
            anchors.centerIn: parent
            text: vpn.connecting ? "󰔟" : vpn.connected ? "󰒘" : "󰦞"
            color: vpn.connecting ? "#f0b232" : vpn.connected ? vpn.good : vpn.bad
            font.family: Style.font.family
            font.pixelSize: 22

            RotationAnimation on rotation {
              running: vpn.connecting
              from: 0
              to: 360
              duration: 1200
              loops: Animation.Infinite
              onStopped: parent.rotation = 0
            }
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 1
          Text {
            text: vpn.busy === "connect" ? "Csatlakozás…"
              : vpn.busy === "disconnect" ? "Bontás…"
              : vpn.connected ? "Védett" : "Nem védett"
            color: vpn.connecting ? "#f0b232" : vpn.connected ? vpn.good : vpn.bad
            font.family: Style.font.family
            font.pixelSize: 16
            font.weight: Font.DemiBold
          }
          Text {
            Layout.fillWidth: true
            elide: Text.ElideRight
            text: vpn.error !== "" ? vpn.error
              : vpn.connected ? (vpn.info["Country"] || "") + (vpn.info["City"] ? ", " + vpn.info["City"] : "")
              : vpn.target !== "" ? vpn.target.replace("_", " ")
              : "Az IP-címed látható"
            color: vpn.error !== "" ? vpn.bad : Qt.rgba(1, 1, 1, 0.65)
            font.family: Style.font.family
            font.pixelSize: 11
          }
        }
      }

      // details while connected
      GridLayout {
        visible: vpn.connected && vpn.height > 260
        Layout.fillWidth: true
        columns: 2
        columnSpacing: 10
        rowSpacing: 2

        Repeater {
          model: [
            ["Szerver", vpn.info["Server"] || vpn.info["Hostname"] || ""],
            ["IP-cím", vpn.info["IP"] || ""],
            ["Mióta", vpn.huUptime(vpn.info["Uptime"])],
            ["Forgalom", String(vpn.info["Transfer"] || "").replace("received", "le").replace("sent", "fel")]
          ]
          delegate: Item {
            required property var modelData
            Layout.columnSpan: 2
            Layout.fillWidth: true
            implicitHeight: row.implicitHeight
            RowLayout {
              id: row
              anchors.left: parent.left
              anchors.right: parent.right
              Text {
                text: modelData[0]
                color: Qt.rgba(1, 1, 1, 0.5)
                font.family: Style.font.family
                font.pixelSize: 11
              }
              Text {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideLeft
                text: modelData[1]
                color: "white"
                font.family: Style.font.family
                font.pixelSize: 11
              }
            }
          }
        }
      }

      Item { Layout.fillHeight: true }

      // main button
      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 38
        radius: 19
        enabled: vpn.busy === "" && vpn.error === ""
        opacity: enabled ? 1 : 0.5
        color: vpn.connected ? (mainMouse.containsMouse ? "#3a4252" : "#2c3341") : (mainMouse.containsMouse ? "#5b97ff" : "#4687ff")

        Text {
          anchors.centerIn: parent
          text: vpn.connected ? "Bontás" : "Gyors csatlakozás"
          color: "white"
          font.family: Style.font.family
          font.pixelSize: 13
          font.weight: Font.DemiBold
        }

        MouseArea {
          id: mainMouse
          anchors.fill: parent
          hoverEnabled: true
          enabled: parent.enabled
          cursorShape: Qt.PointingHandCursor
          onClicked: vpn.connected ? vpn.disconnect() : vpn.connectTo("")
        }
      }

      // favourite countries
      RowLayout {
        visible: vpn.height > 200
        Layout.fillWidth: true
        spacing: 6

        Repeater {
          model: vpn.countries

          Rectangle {
            id: chip
            required property var modelData
            readonly property bool current: vpn.connected && String(vpn.info["Country"] || "").replace(" ", "_") === modelData.id
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            radius: 14
            color: current ? "#4687ff" : Qt.rgba(1, 1, 1, chipMouse.containsMouse ? 0.16 : 0.07)
            opacity: vpn.busy === "" ? 1 : 0.5

            Text {
              anchors.centerIn: parent
              text: chip.modelData.label
              color: "white"
              font.family: Style.font.family
              font.pixelSize: 11
              font.weight: Font.DemiBold
            }

            MouseArea {
              id: chipMouse
              anchors.fill: parent
              hoverEnabled: true
              enabled: vpn.busy === "" && !chip.current
              cursorShape: Qt.PointingHandCursor
              onClicked: vpn.connectTo(chip.modelData.id)
            }
          }
        }
      }
    }
  }
}
