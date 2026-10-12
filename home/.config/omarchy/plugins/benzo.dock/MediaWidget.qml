import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import Quickshell
import Quickshell.Services.Mpris
import qs.Commons

// Desktop widget: now playing (Spotify first, otherwise whatever plays).
// Blurred album art behind, cover, title, artist, seekable progress and
// previous / play-pause / next. Fills whatever size the desktop gives it.
Item {
  id: media

  implicitWidth: 380
  implicitHeight: 156

  readonly property var players: Mpris.players ? Mpris.players.values : []
  readonly property var player: {
    var list = media.players
    var spotify = null, playing = null
    for (var i = 0; i < list.length; i++) {
      var p = list[i]
      var name = String(p.identity || p.desktopEntry || "").toLowerCase()
      if (!spotify && name.indexOf("spotify") !== -1) spotify = p
      if (!playing && p.isPlaying) playing = p
    }
    return spotify || playing || (list.length > 0 ? list[0] : null)
  }
  readonly property bool hasTrack: player !== null && String(player.trackTitle || "") !== ""
  readonly property string art: player ? String(player.trackArtUrl || "") : ""
  readonly property real length: player && player.lengthSupported ? player.length : 0
  property real position: 0

  // MPRIS doesn't push the position; poll it while playing
  Timer {
    interval: 1000
    repeat: true
    running: media.player !== null && media.player.isPlaying
    triggeredOnStart: true
    onTriggered: {
      media.player.positionChanged()
      media.position = media.player.position
    }
  }

  Connections {
    target: media.player
    function onTrackTitleChanged() {
      media.position = media.player ? media.player.position : 0
    }
  }

  function fmt(seconds) {
    seconds = Math.max(0, Math.floor(seconds || 0))
    var m = Math.floor(seconds / 60), s = seconds % 60
    return m + ":" + (s < 10 ? "0" : "") + s
  }

  Rectangle {
    id: card
    anchors.fill: parent
    radius: 22
    color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.9)
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.1)
    clip: true
    // round everything inside (clip alone is rectangular)
    layer.enabled: true
    layer.effect: MultiEffect {
      maskEnabled: true
      maskSource: cardMask
    }

    // blurred album art as the background
    Image {
      id: bgArt
      anchors.fill: parent
      source: media.art
      fillMode: Image.PreserveAspectCrop
      visible: false
      asynchronous: true
    }

    MultiEffect {
      anchors.fill: parent
      source: bgArt
      visible: media.art !== ""
      blurEnabled: true
      blur: 1.0
      blurMax: 64
      // stay inside the card (no blur padding past the rounded corners)
      autoPaddingEnabled: false
      saturation: 0.3
      brightness: -0.25
      maskEnabled: true
      maskSource: cardMask
    }

    Item {
      id: cardMask
      anchors.fill: parent
      layer.enabled: true
      visible: false
      Rectangle {
        anchors.fill: parent
        radius: card.radius
      }
    }

    // darken for legible text
    Rectangle {
      anchors.fill: parent
      radius: card.radius
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.15) }
        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.45) }
      }
      visible: media.art !== ""
    }

    RowLayout {
      anchors.fill: parent
      anchors.margins: 14
      spacing: 14

      // cover
      // cover follows the widget's size
      Rectangle {
        readonly property real side: Math.max(48, Math.min(media.height - 28, media.width * 0.42))
        Layout.preferredWidth: side
        Layout.preferredHeight: side
        Layout.alignment: Qt.AlignVCenter
        radius: 14
        color: Qt.rgba(1, 1, 1, 0.08)
        clip: true

        Image {
          id: cover
          anchors.fill: parent
          source: media.art
          fillMode: Image.PreserveAspectCrop
          asynchronous: true
          visible: false
        }

        MultiEffect {
          anchors.fill: parent
          source: cover
          visible: media.art !== ""
          maskEnabled: true
          maskSource: coverMask
        }

        Item {
          id: coverMask
          anchors.fill: parent
          layer.enabled: true
          visible: false
          Rectangle {
            anchors.fill: parent
            radius: 14
          }
        }

        Text {
          visible: media.art === ""
          anchors.centerIn: parent
          text: "󰎆"
          color: Qt.rgba(1, 1, 1, 0.6)
          font.family: Style.font.family
          font.pixelSize: 48
        }
      }

      ColumnLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 4

        Text {
          Layout.fillWidth: true
          text: media.hasTrack ? media.player.trackTitle : "Nincs lejátszás"
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: "white"
          font.family: Style.font.family
          font.pixelSize: 16
          font.weight: Font.DemiBold
        }

        Text {
          Layout.fillWidth: true
          text: media.hasTrack ? (media.player.trackArtist || media.player.identity || "") : "Indíts el egy zenét a Spotifyban"
          textFormat: Text.PlainText
          elide: Text.ElideRight
          color: Qt.rgba(1, 1, 1, 0.72)
          font.family: Style.font.family
          font.pixelSize: 12
        }

        Item { Layout.fillHeight: true }

        // progress (click to seek)
        ColumnLayout {
          Layout.fillWidth: true
          visible: media.hasTrack && media.length > 0
          spacing: 3

          Item {
            Layout.fillWidth: true
            Layout.preferredHeight: 10

            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width
              height: 4
              radius: 2
              color: Qt.rgba(1, 1, 1, 0.22)

              Rectangle {
                width: parent.width * Math.min(1, media.length > 0 ? media.position / media.length : 0)
                height: parent.height
                radius: 2
                color: "white"

                Behavior on width {
                  NumberAnimation { duration: 900; easing.type: Easing.Linear }
                }
              }
            }

            MouseArea {
              anchors.fill: parent
              enabled: media.player !== null && media.player.canSeek
              cursorShape: Qt.PointingHandCursor
              onClicked: function(e) {
                var target = media.length * Math.max(0, Math.min(1, e.x / width))
                media.player.position = target
                media.position = target
              }
            }
          }

          RowLayout {
            Layout.fillWidth: true
            Text {
              text: media.fmt(media.position)
              color: Qt.rgba(1, 1, 1, 0.6)
              font.family: Style.font.family
              font.pixelSize: 10
            }
            Item { Layout.fillWidth: true }
            Text {
              text: media.fmt(media.length)
              color: Qt.rgba(1, 1, 1, 0.6)
              font.family: Style.font.family
              font.pixelSize: 10
            }
          }
        }

        // controls
        RowLayout {
          Layout.alignment: Qt.AlignHCenter
          spacing: 16
          visible: media.player !== null

          ControlButton {
            glyph: "󰒮"
            enabled: media.player !== null && media.player.canGoPrevious
            onClicked: media.player.previous()
          }
          ControlButton {
            big: true
            glyph: media.player && media.player.isPlaying ? "󰏤" : "󰐊"
            enabled: media.player !== null && media.player.canTogglePlaying
            onClicked: media.player.togglePlaying()
          }
          ControlButton {
            glyph: "󰒭"
            enabled: media.player !== null && media.player.canGoNext
            onClicked: media.player.next()
          }
        }

        // nothing playing: open Spotify
        Rectangle {
          visible: media.player === null
          Layout.alignment: Qt.AlignLeft
          Layout.preferredWidth: openText.implicitWidth + 28
          Layout.preferredHeight: 32
          radius: 16
          color: openMouse.containsMouse ? "#1ed760" : "#1db954"
          Text {
            id: openText
            anchors.centerIn: parent
            text: "Spotify megnyitása"
            color: "black"
            font.family: Style.font.family
            font.pixelSize: 12
            font.weight: Font.DemiBold
          }
          MouseArea {
            id: openMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: Util.execArgv(["uwsm-app", "--", "gtk-launch", "spotify"])
          }
        }
      }
    }
  }

  component ControlButton: Rectangle {
    id: btn
    property string glyph: ""
    property bool big: false
    signal clicked()

    width: big ? 42 : 32
    height: width
    radius: width / 2
    color: big ? (btnMouse.containsMouse ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(1, 1, 1, 0.92))
               : Qt.rgba(1, 1, 1, btnMouse.containsMouse ? 0.18 : 0)
    opacity: enabled ? 1 : 0.4
    scale: btnMouse.pressed ? 0.92 : 1

    Behavior on scale {
      NumberAnimation { duration: 80 }
    }

    Text {
      anchors.centerIn: parent
      text: btn.glyph
      color: btn.big ? "black" : "white"
      font.family: Style.font.family
      font.pixelSize: btn.big ? 20 : 17
    }

    MouseArea {
      id: btnMouse
      anchors.fill: parent
      hoverEnabled: true
      enabled: btn.enabled
      cursorShape: Qt.PointingHandCursor
      onClicked: btn.clicked()
    }
  }
}
