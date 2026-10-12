import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons

// Desktop widget: a Google search bar, like the one on the Windows desktop.
// Type and press Enter: the search opens in Brave. While you type, Google's
// own suggestions are listed; ↑/↓ picks one, Enter searches for it.
Item {
  id: search

  implicitWidth: 378
  implicitHeight: 106

  // set by Desktop.qml
  property var widgetConfig: ({})
  property var saveConfig: null
  property string widgetId: ""
  property var setTextEntry: null

  property var suggestions: []
  property int highlight: -1

  readonly property string browser: "brave"

  function open(url) {
    Util.execArgv([search.browser, url])
    input.text = ""
    search.suggestions = []
    search.highlight = -1
    input.focus = false
    if (search.setTextEntry) search.setTextEntry(false)
  }

  function go(text) {
    text = String(text).trim()
    if (!text) return
    // looks like an address: open it instead of searching for it
    if (/^(https?:\/\/|www\.)/i.test(text) || /^[\w-]+(\.[\w-]+)+(\/\S*)?$/.test(text)) {
      search.open(/^https?:\/\//i.test(text) ? text : "https://" + text)
    } else {
      search.open("https://www.google.com/search?q=" + encodeURIComponent(text))
    }
  }

  function fetchSuggestions() {
    var q = input.text.trim()
    if (q.length < 2) {
      search.suggestions = []
      search.highlight = -1
      return
    }
    suggest.running = false
    suggest.command = ["curl", "-fsS", "--max-time", "4",
      "https://suggestqueries.google.com/complete/search?client=firefox&hl=hu&q=" + encodeURIComponent(q)]
    suggest.running = true
  }

  Timer {
    id: typeTimer
    interval: 180
    onTriggered: search.fetchSuggestions()
  }

  Process {
    id: suggest
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          search.suggestions = (d[1] || []).slice(0, 6)
        } catch (e) {
          search.suggestions = []
        }
        search.highlight = -1
      }
    }
  }

  Rectangle {
    anchors.fill: parent
    radius: 22
    color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.95)
    border.width: 1
    border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 12
      spacing: 8

      // the search field
      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 42
        radius: 21
        color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.07)
        border.width: input.activeFocus ? 2 : 1
        border.color: input.activeFocus ? Color.accent : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: 14
          anchors.rightMargin: 8
          spacing: 10

          // Google's four colours
          Row {
            spacing: 1
            Repeater {
              model: ["#4285f4", "#ea4335", "#fbbc05", "#34a853"]
              Rectangle {
                required property var modelData
                width: 4
                height: 4
                radius: 2
                color: modelData
                anchors.verticalCenter: parent.verticalCenter
              }
            }
          }

          TextInput {
            id: input
            Layout.fillWidth: true
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            color: Color.foreground
            selectionColor: Color.accent
            font.family: Style.font.family
            font.pixelSize: 13
            onActiveFocusChanged: if (search.setTextEntry) search.setTextEntry(activeFocus)
            onTextChanged: typeTimer.restart()

            Keys.onPressed: function(e) {
              if (e.key === Qt.Key_Down) {
                search.highlight = Math.min(search.highlight + 1, search.suggestions.length - 1)
                e.accepted = true
              } else if (e.key === Qt.Key_Up) {
                search.highlight = Math.max(search.highlight - 1, -1)
                e.accepted = true
              } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                search.go(search.highlight >= 0 ? search.suggestions[search.highlight] : input.text)
                e.accepted = true
              } else if (e.key === Qt.Key_Escape) {
                search.suggestions = []
                input.focus = false
                if (search.setTextEntry) search.setTextEntry(false)
                e.accepted = true
              }
            }

            Text {
              visible: !input.text
              anchors.verticalCenter: parent.verticalCenter
              text: "Keresés a Google-ben"
              color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.45)
              font: input.font
            }

            MouseArea {
              anchors.fill: parent
              visible: !input.activeFocus
              cursorShape: Qt.IBeamCursor
              onClicked: input.forceActiveFocus()
            }
          }

          Rectangle {
            Layout.preferredWidth: 30
            Layout.preferredHeight: 30
            radius: 15
            color: goMouse.containsMouse ? Color.accent : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.1)
            Text {
              anchors.centerIn: parent
              text: "󰍉"
              color: goMouse.containsMouse ? Color.background : Color.foreground
              font.family: Style.font.family
              font.pixelSize: 14
            }
            MouseArea {
              id: goMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: search.go(input.text)
            }
          }
        }
      }

      // Google's suggestions (only when the widget is tall enough)
      ListView {
        id: list
        visible: search.suggestions.length > 0 && search.height > 120
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 1
        model: search.suggestions
        boundsBehavior: Flickable.StopAtBounds

        delegate: Rectangle {
          id: row
          required property var modelData
          required property int index
          width: list.width
          height: 26
          radius: 8
          color: search.highlight === index || rowMouse.containsMouse
            ? Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.1) : "transparent"

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 8
            Text {
              text: "󰍉"
              color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.45)
              font.family: Style.font.family
              font.pixelSize: 11
            }
            Text {
              Layout.fillWidth: true
              text: row.modelData
              elide: Text.ElideRight
              color: Color.foreground
              font.family: Style.font.family
              font.pixelSize: 12
            }
          }

          MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: search.go(row.modelData)
          }
        }
      }

      Item { Layout.fillHeight: true; visible: !list.visible }
    }
  }
}
