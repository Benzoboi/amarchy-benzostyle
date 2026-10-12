import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.Commons

// Desktop widget: who is online on a Discord server, who is in which voice
// channel and what they play. Uses Discord's public server widget
// (https://discord.com/api/guilds/<id>/widget.json), so the server needs
// "Server Settings -> Widget -> Enable Server Widget" turned on. Refreshes
// every minute. The server ID is asked for when the widget is added.
Item {
  id: discord

  implicitWidth: 300
  implicitHeight: 380

  // set by Desktop.qml
  property var widgetConfig: ({})
  property var saveConfig: null

  readonly property string guild: String((widgetConfig && widgetConfig.guild) || "")
  property var info: null // the server widget JSON (not "data": that is every Item's children list)
  property string error: ""
  property bool loading: false

  readonly property var statusColors: ({ online: "#23a55a", idle: "#f0b232", dnd: "#f23f43" })

  function refresh() {
    if (!discord.guild) return
    discord.loading = true
    fetch.running = false
    // set the URL here: a binding could still hold the empty ID from before the
    // config arrived
    fetch.command = ["curl", "-s", "-m", "10", "-w", "\n%{http_code}",
      "https://discord.com/api/guilds/" + discord.guild + "/widget.json"]
    fetch.running = true
  }

  onGuildChanged: refresh()
  Component.onCompleted: refresh()

  Timer {
    interval: 60000
    repeat: true
    running: discord.guild !== ""
    onTriggered: discord.refresh()
  }

  Process {
    id: fetch
    stdout: StdioCollector {
      onStreamFinished: {
        discord.loading = false
        var out = String(text)
        var cut = out.lastIndexOf("\n")
        var code = out.slice(cut + 1).trim()
        var body = out.slice(0, cut)
        if (code === "200") {
          try {
            discord.info = JSON.parse(body)
            discord.error = ""
          } catch (e) {
            discord.error = "Hibás válasz a Discordtól."
          }
        } else if (code === "403") {
          discord.error = "Ezen a szerveren nincs bekapcsolva a widget.\nSzerver beállítások → Widget → Szerver widget engedélyezése."
        } else if (code === "404" || code === "400") {
          discord.error = "Nincs ilyen szerver. Ellenőrizd az azonosítót."
        } else {
          discord.error = "Nem érem el a Discordot (" + (code || "nincs net") + ")."
        }
      }
    }
  }

  readonly property var channelNames: {
    var map = {}
    var list = discord.info && discord.info.channels ? discord.info.channels : []
    list.forEach(function(c) { map[c.id] = c.name })
    return map
  }

  // voice channels with their members, in the server's channel order
  readonly property var voice: {
    if (!discord.info) return []
    var byChannel = {}
    ;(discord.info.members || []).forEach(function(m) {
      if (m.channel_id) (byChannel[m.channel_id] = byChannel[m.channel_id] || []).push(m)
    })
    return (discord.info.channels || []).filter(function(c) { return byChannel[c.id] })
      .map(function(c) { return { name: c.name, members: byChannel[c.id] } })
  }

  readonly property var members: discord.info ? (discord.info.members || []) : []

  Rectangle {
    anchors.fill: parent
    radius: 22
    color: Qt.rgba(0.137, 0.149, 0.192, 0.94) // Discord dark
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.08)
    clip: true

    // ---- setup: ask for the server ID ----
    ColumnLayout {
      visible: discord.guild === ""
      anchors.fill: parent
      anchors.margins: 18
      spacing: 10

      Text {
        text: "󰙯  Discord szerver"
        color: "white"
        font.family: Style.font.family
        font.pixelSize: 16
        font.weight: Font.DemiBold
      }

      Text {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: Qt.rgba(1, 1, 1, 0.7)
        font.family: Style.font.family
        font.pixelSize: 11
        text: "1. Discord: Beállítások → Haladó → Fejlesztői mód bekapcsolása.\n"
          + "2. Jobb klikk a szerver ikonjára → Szerverazonosító másolása.\n"
          + "3. A szerveren: Szerver beállítások → Widget → Szerver widget engedélyezése (ehhez admin kell).\n"
          + "4. Illeszd be ide az azonosítót, és nyomj Entert."
      }

      Item { Layout.fillHeight: true }

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 36
        radius: 18
        color: Qt.rgba(0, 0, 0, 0.3)
        border.width: idInput.activeFocus ? 2 : 1
        border.color: idInput.activeFocus ? "#5865f2" : Qt.rgba(1, 1, 1, 0.12)

        TextInput {
          id: idInput
          anchors.fill: parent
          anchors.leftMargin: 14
          anchors.rightMargin: 14
          verticalAlignment: TextInput.AlignVCenter
          color: "white"
          selectionColor: "#5865f2"
          font.family: Style.font.family
          font.pixelSize: 13
          validator: RegularExpressionValidator { regularExpression: /[0-9]{0,20}/ }
          onAccepted: if (text.length >= 15 && discord.saveConfig) discord.saveConfig({ guild: text })

          Text {
            visible: !idInput.text
            anchors.verticalCenter: parent.verticalCenter
            text: "Szerverazonosító (pl. 81384788765712384)"
            color: Qt.rgba(1, 1, 1, 0.35)
            font: idInput.font
          }
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.IBeamCursor
          onClicked: idInput.forceActiveFocus()
        }
      }
    }

    // ---- the server ----
    ColumnLayout {
      visible: discord.guild !== ""
      anchors.fill: parent
      anchors.margins: 14
      spacing: 8

      RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Rectangle {
          Layout.preferredWidth: 34
          Layout.preferredHeight: 34
          radius: 10
          color: "#5865f2"
          Text {
            anchors.centerIn: parent
            text: "󰙯"
            color: "white"
            font.family: Style.font.family
            font.pixelSize: 18
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 0
          Text {
            Layout.fillWidth: true
            text: discord.info ? (discord.info.name || "") : (discord.loading ? "Betöltés…" : "Discord")
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: "white"
            font.family: Style.font.family
            font.pixelSize: 14
            font.weight: Font.DemiBold
          }
          Text {
            visible: discord.info !== null
            text: "● " + (discord.info ? discord.info.presence_count : 0) + " online"
            color: "#23a55a"
            font.family: Style.font.family
            font.pixelSize: 11
          }
        }

        // join (instant invite, when the server shares one)
        Rectangle {
          visible: discord.info !== null && !!discord.info.instant_invite
          Layout.preferredWidth: joinText.implicitWidth + 20
          Layout.preferredHeight: 28
          radius: 14
          color: joinMouse.containsMouse ? "#4752c4" : "#5865f2"
          Text {
            id: joinText
            anchors.centerIn: parent
            text: "Csatlakozás"
            color: "white"
            font.family: Style.font.family
            font.pixelSize: 11
          }
          MouseArea {
            id: joinMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Util.execArgv(["xdg-open", discord.info.instant_invite])
          }
        }
      }

      Text {
        visible: discord.error !== ""
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        text: discord.error
        color: "#f23f43"
        font.family: Style.font.family
        font.pixelSize: 11
      }

      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        color: Qt.rgba(1, 1, 1, 0.08)
      }

      Flickable {
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentHeight: listColumn.implicitHeight
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
          id: listColumn
          width: parent.width
          spacing: 4

          // voice channels first, like Discord's sidebar
          Repeater {
            model: discord.voice

            ColumnLayout {
              id: vc
              required property var modelData
              Layout.fillWidth: true
              spacing: 2

              Text {
                text: "󰕾  " + vc.modelData.name
                color: Qt.rgba(1, 1, 1, 0.6)
                font.family: Style.font.family
                font.pixelSize: 11
                font.weight: Font.DemiBold
              }

              Repeater {
                model: vc.modelData.members
                MemberRow {
                  required property var modelData
                  member: modelData
                  Layout.leftMargin: 14
                }
              }
            }
          }

          Text {
            visible: discord.members.length > 0
            Layout.topMargin: discord.voice.length > 0 ? 6 : 0
            text: "ONLINE — " + discord.members.length
            color: Qt.rgba(1, 1, 1, 0.5)
            font.family: Style.font.family
            font.pixelSize: 10
            font.weight: Font.DemiBold
          }

          Repeater {
            model: discord.members
            MemberRow {
              required property var modelData
              member: modelData
            }
          }
        }
      }
    }
  }

  component MemberRow: RowLayout {
    id: memberRow
    property var member: null
    Layout.fillWidth: true
    spacing: 8

    Item {
      Layout.preferredWidth: 26
      Layout.preferredHeight: 26

      Image {
        id: avatar
        anchors.fill: parent
        source: memberRow.member ? memberRow.member.avatar_url : ""
        asynchronous: true
        visible: false
      }

      MultiEffect {
        anchors.fill: parent
        source: avatar
        maskEnabled: true
        maskSource: avatarMask
      }

      Item {
        id: avatarMask
        anchors.fill: parent
        layer.enabled: true
        visible: false
        Rectangle {
          anchors.fill: parent
          radius: width / 2
        }
      }

      // status dot
      Rectangle {
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: -2
        width: 11
        height: 11
        radius: 6
        color: discord.statusColors[memberRow.member ? memberRow.member.status : ""] || "#80848e"
        border.width: 2
        border.color: Qt.rgba(0.137, 0.149, 0.192, 1)
      }
    }

    ColumnLayout {
      Layout.fillWidth: true
      spacing: 0

      Text {
        Layout.fillWidth: true
        text: memberRow.member ? memberRow.member.username : ""
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: "white"
        font.family: Style.font.family
        font.pixelSize: 12
      }

      Text {
        visible: !!(memberRow.member && memberRow.member.game && memberRow.member.game.name)
        Layout.fillWidth: true
        text: memberRow.member && memberRow.member.game ? "Játszik: " + memberRow.member.game.name : ""
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: Qt.rgba(1, 1, 1, 0.55)
        font.family: Style.font.family
        font.pixelSize: 10
      }
    }
  }
}
