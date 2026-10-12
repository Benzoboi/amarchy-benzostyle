import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons

// Desktop widget: a sticky note. Type into it; it saves itself a moment after
// you stop typing (~/.local/state/benzo-dock/notes/<widget id>.txt).
Item {
  id: note

  implicitWidth: 282
  implicitHeight: 312

  // set by Desktop.qml
  property var widgetConfig: ({})
  property var saveConfig: null
  property string widgetId: ""
  property var setTextEntry: null

  readonly property string file: Quickshell.env("HOME") + "/.local/state/benzo-dock/notes/" + (note.widgetId || "note") + ".txt"
  property bool loaded: false

  FileView {
    id: store
    path: note.widgetId ? note.file : ""
    printErrors: false
    onLoaded: {
      edit.text = text()
      note.loaded = true
    }
    onLoadFailed: note.loaded = true
  }

  Timer {
    id: saveTimer
    interval: 600
    onTriggered: {
      Util.execArgv(["mkdir", "-p", Quickshell.env("HOME") + "/.local/state/benzo-dock/notes"])
      store.setText(edit.text)
    }
  }

  Rectangle {
    anchors.fill: parent
    radius: 22
    color: "#f5e08a"
    border.width: 1
    border.color: Qt.rgba(0, 0, 0, 0.08)

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 14
      spacing: 6

      Text {
        text: "󰎚  Jegyzet"
        color: Qt.rgba(0, 0, 0, 0.6)
        font.family: Style.font.family
        font.pixelSize: 12
        font.weight: Font.DemiBold
      }

      Flickable {
        id: flick
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentHeight: edit.implicitHeight
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds

        TextEdit {
          id: edit
          width: flick.width
          wrapMode: TextEdit.Wrap
          color: Qt.rgba(0, 0, 0, 0.85)
          selectionColor: Qt.rgba(0, 0, 0, 0.2)
          font.family: Style.font.family
          font.pixelSize: 13
          onTextChanged: if (note.loaded) saveTimer.restart()
          onActiveFocusChanged: if (note.setTextEntry) note.setTextEntry(activeFocus)

          Text {
            visible: !edit.text && !edit.activeFocus
            text: "Kattints ide, és írj valamit…"
            color: Qt.rgba(0, 0, 0, 0.4)
            font: edit.font
          }
        }

        MouseArea {
          anchors.fill: parent
          visible: !edit.activeFocus
          cursorShape: Qt.IBeamCursor
          onClicked: edit.forceActiveFocus()
        }
      }
    }
  }
}
