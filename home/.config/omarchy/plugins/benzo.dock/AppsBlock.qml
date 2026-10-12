import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons

// The start menu's contents (search, app grid, right-click menu, uninstall
// confirmation), drawn inside the dock when it grows upward.
Item {
  id: block

  required property var start // StartMenu.qml

  readonly property var dock: start.dock

  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: start.menuApp = null
  }

  // search
  Rectangle {
    id: searchBox
    anchors.top: parent.top
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.margins: 20
    height: 40
    radius: 20
    color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.07)
    border.width: search.activeFocus ? 2 : 1
    border.color: search.activeFocus ? Color.accent : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.1)

    Text {
      id: searchIcon
      anchors.left: parent.left
      anchors.leftMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      text: "󰍉"
      color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.6)
      font.family: Style.font.family
      font.pixelSize: 16
    }

    TextInput {
      id: search
      anchors.left: searchIcon.right
      anchors.right: parent.right
      anchors.leftMargin: 10
      anchors.rightMargin: 16
      anchors.verticalCenter: parent.verticalCenter
      color: Color.foreground
      selectionColor: Color.accent
      font.family: Style.font.family
      font.pixelSize: 14
      text: start.query
      onTextChanged: start.query = text
      focus: start.open

      Text {
        visible: !search.text
        anchors.verticalCenter: parent.verticalCenter
        text: "Keresés az alkalmazások között"
        color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.45)
        font: search.font
      }

      Keys.onEscapePressed: {
        if (start.menuApp || start.confirmApp) {
          start.menuApp = null
          start.confirmApp = null
        } else {
          start.close()
        }
      }
      Keys.onReturnPressed: if (start.apps.length > 0) start.launch(start.apps[0])
      Keys.onEnterPressed: if (start.apps.length > 0) start.launch(start.apps[0])
    }

    Connections {
      target: start
      function onOpenChanged() {
        // typing breaks the text binding: clear the box by hand on every open
        search.text = ""
        if (start.open) search.forceActiveFocus()
      }
    }
  }

  Text {
    id: heading
    anchors.top: searchBox.bottom
    anchors.left: parent.left
    anchors.topMargin: 18
    anchors.leftMargin: 26
    text: start.query ? "Találatok" : "Minden alkalmazás"
    color: Color.foreground
    font.family: Style.font.family
    font.pixelSize: 13
    font.weight: Font.DemiBold
  }

  GridView {
    id: grid
    anchors.top: heading.bottom
    anchors.bottom: parent.bottom
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.margins: 16
    anchors.topMargin: 10
    clip: true
    cellWidth: Math.floor(width / 6)
    cellHeight: 96
    model: start.apps
    boundsBehavior: Flickable.StopAtBounds

    delegate: Item {
      id: cell
      required property var modelData
      required property int index
      width: grid.cellWidth
      height: grid.cellHeight

      Rectangle {
        anchors.fill: parent
        anchors.margins: 3
        radius: 10
        color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b,
          start.menuApp === cell.modelData ? 0.14 : appMouse.containsMouse ? 0.08 : 0)

        Behavior on color {
          ColorAnimation { duration: 90 }
        }
      }

      Image {
        id: appIcon
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: 12
        width: 40
        height: 40
        sourceSize.width: 80
        sourceSize.height: 80
        source: start.iconOf(cell.modelData)
        asynchronous: true
        smooth: true
        mipmap: true
      }

      Text {
        anchors.top: appIcon.bottom
        anchors.topMargin: 6
        anchors.horizontalCenter: parent.horizontalCenter
        width: parent.width - 10
        horizontalAlignment: Text.AlignHCenter
        text: cell.modelData.name
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 2
        wrapMode: Text.Wrap
        color: Color.foreground
        font.family: Style.font.family
        font.pixelSize: 11
      }

      MouseArea {
        id: appMouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: function(event) {
          if (event.button === Qt.RightButton) {
            var p = mapToItem(block, event.x, event.y)
            start.menuX = Math.min(p.x, block.width - appMenu.width - 8)
            start.menuY = Math.min(p.y, block.height - appMenu.height - 8)
            start.menuApp = cell.modelData
          } else {
            start.launch(cell.modelData)
          }
        }
      }
    }
  }

  // right-click menu for one app
  Rectangle {
    id: appMenu
    visible: start.menuApp !== null
    x: start.menuX
    y: start.menuY
    z: 10
    width: 230
    height: appMenuColumn.implicitHeight + 12
    radius: 12
    color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.99)
    border.width: 1
    border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.14)

    ColumnLayout {
      id: appMenuColumn
      anchors.fill: parent
      anchors.margins: 6
      spacing: 2

      MenuRow {
        label: "Megnyitás"
        glyph: "󰏌"
        onTriggered: start.launch(start.menuApp)
      }
      MenuRow {
        label: "Rögzítés a tálcán"
        glyph: "󰐃"
        onTriggered: {
          start.dock.pinEntry(start.menuApp.id)
          start.menuApp = null
        }
      }
      MenuRow {
        label: "Parancsikon az asztalra"
        glyph: "󰍹"
        onTriggered: {
          start.dock.createShortcut(start.menuApp.id)
          start.menuApp = null
        }
      }
      MenuRow {
        label: "Frissítés"
        glyph: "󰚰"
        onTriggered: start.update(start.menuApp)
      }
      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 1
        Layout.topMargin: 3
        Layout.bottomMargin: 3
        color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)
      }
      MenuRow {
        label: "Eltávolítás"
        glyph: "󰆴"
        danger: true
        onTriggered: {
          start.confirmApp = start.menuApp
          start.menuApp = null
        }
      }
    }
  }

  // uninstall confirmation
  Rectangle {
    visible: start.confirmApp !== null
    anchors.fill: parent
    radius: 18
    z: 20
    color: Qt.rgba(0, 0, 0, 0.45)

    MouseArea {
      anchors.fill: parent // block the grid
    }

    Rectangle {
      anchors.centerIn: parent
      width: 360
      height: confirmColumn.implicitHeight + 40
      radius: 16
      color: Color.background
      border.width: 1
      border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.14)

      ColumnLayout {
        id: confirmColumn
        anchors.fill: parent
        anchors.margins: 20
        spacing: 16

        Text {
          Layout.fillWidth: true
          text: start.confirmApp ? "Biztosan eltávolítod: " + start.confirmApp.name + "?" : ""
          wrapMode: Text.Wrap
          color: Color.foreground
          font.family: Style.font.family
          font.pixelSize: 14
        }

        RowLayout {
          Layout.alignment: Qt.AlignRight
          spacing: 10

          Rectangle {
            Layout.preferredWidth: 100
            Layout.preferredHeight: 34
            radius: 17
            color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, cancelMouse.containsMouse ? 0.14 : 0.07)
            Text {
              anchors.centerIn: parent
              text: "Mégse"
              color: Color.foreground
              font.family: Style.font.family
              font.pixelSize: 13
            }
            MouseArea {
              id: cancelMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: start.confirmApp = null
            }
          }

          Rectangle {
            Layout.preferredWidth: 120
            Layout.preferredHeight: 34
            radius: 17
            color: removeMouse.containsMouse ? "#d13a2c" : "#c42b1c"
            Text {
              anchors.centerIn: parent
              text: "Eltávolítás"
              color: "white"
              font.family: Style.font.family
              font.pixelSize: 13
            }
            MouseArea {
              id: removeMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: start.uninstall(start.confirmApp)
            }
          }
        }
      }
    }
  }
}
