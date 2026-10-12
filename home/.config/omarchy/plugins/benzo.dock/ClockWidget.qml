import QtQuick
import QtQuick.Layouts
import qs.Commons

// Desktop widget: big clock with the date in Hungarian; the text scales with
// the widget's size.
Item {
  id: clock

  implicitWidth: 260
  implicitHeight: 130

  property date now: new Date()

  readonly property var days: ["vasárnap", "hétfő", "kedd", "szerda", "csütörtök", "péntek", "szombat"]
  readonly property var months: ["január", "február", "március", "április", "május", "június",
    "július", "augusztus", "szeptember", "október", "november", "december"]

  Timer {
    interval: 1000
    repeat: true
    running: true
    onTriggered: clock.now = new Date()
  }

  Rectangle {
    anchors.fill: parent
    radius: 22
    color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.78)
    border.width: 1
    border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.1)

    ColumnLayout {
      anchors.centerIn: parent
      spacing: 2

      Text {
        Layout.alignment: Qt.AlignHCenter
        text: Qt.formatTime(clock.now, "HH:mm")
        color: Color.foreground
        font.family: Style.font.family
        // grows with the widget
        font.pixelSize: Math.max(22, Math.min(clock.height * 0.5, clock.width * 0.24))
        font.weight: Font.Light
      }

      Text {
        Layout.alignment: Qt.AlignHCenter
        text: clock.months[clock.now.getMonth()] + " " + clock.now.getDate() + "., " + clock.days[clock.now.getDay()]
        color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.7)
        font.family: Style.font.family
        font.pixelSize: Math.max(10, Math.min(18, clock.height * 0.12))
      }
    }
  }
}
