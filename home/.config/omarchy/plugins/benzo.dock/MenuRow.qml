import QtQuick
import QtQuick.Layouts
import qs.Commons

// One row of the dock / desktop menus.
Rectangle {
  id: menuRow
  property string label: ""
  property string glyph: ""
  property bool danger: false
  signal triggered()

  readonly property color tint: danger ? "#e5534b" : Color.foreground

  Layout.fillWidth: true
  Layout.preferredHeight: 34
  radius: 9
  color: Qt.rgba(tint.r, tint.g, tint.b, rowMouse.pressed ? 0.2 : rowMouse.containsMouse ? 0.12 : 0)

  Behavior on color {
    ColorAnimation { duration: 120 }
  }

  RowLayout {
    anchors.fill: parent
    anchors.leftMargin: 10
    anchors.rightMargin: 10
    spacing: 10

    Text {
      text: menuRow.glyph
      color: menuRow.danger ? menuRow.tint : Color.foreground
      font.family: Style.font.family
      font.pixelSize: 15
    }

    Text {
      Layout.fillWidth: true
      text: menuRow.label
      textFormat: Text.PlainText
      elide: Text.ElideRight
      color: menuRow.danger ? menuRow.tint : Color.foreground
      font.family: Style.font.family
      font.pixelSize: 13
    }
  }

  MouseArea {
    id: rowMouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: menuRow.triggered()
  }
}
