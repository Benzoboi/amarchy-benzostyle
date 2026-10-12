import QtQuick
import QtQuick.Layouts
import qs.Commons

// Desktop widget: month calendar in Hungarian (weeks start on Monday), today
// highlighted, arrows to page through months.
Item {
  id: cal

  implicitWidth: 282
  implicitHeight: 312

  property date today: new Date()
  property int year: today.getFullYear()
  property int month: today.getMonth()

  readonly property var months: ["Január", "Február", "Március", "Április", "Május", "Június",
    "Július", "Augusztus", "Szeptember", "Október", "November", "December"]
  readonly property var weekdays: ["H", "K", "Sze", "Cs", "P", "Szo", "V"]

  // keep "today" right across midnight
  Timer {
    interval: 60000
    repeat: true
    running: true
    onTriggered: cal.today = new Date()
  }

  function step(delta) {
    var m = cal.month + delta
    cal.year += Math.floor(m / 12)
    cal.month = ((m % 12) + 12) % 12
  }

  // 42 cells: leading days of the previous month, this month, the next one
  readonly property var cells: {
    var first = new Date(cal.year, cal.month, 1)
    var lead = (first.getDay() + 6) % 7 // Monday first
    var out = []
    for (var i = 0; i < 42; i++) {
      var d = new Date(cal.year, cal.month, 1 - lead + i)
      out.push({
        day: d.getDate(),
        inMonth: d.getMonth() === cal.month,
        today: d.toDateString() === cal.today.toDateString(),
        weekend: d.getDay() === 0 || d.getDay() === 6
      })
    }
    return out
  }

  Rectangle {
    anchors.fill: parent
    radius: 22
    color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.88)
    border.width: 1
    border.color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.1)

    ColumnLayout {
      anchors.fill: parent
      anchors.margins: 14
      spacing: 6

      RowLayout {
        Layout.fillWidth: true

        Text {
          Layout.fillWidth: true
          text: cal.year + ". " + cal.months[cal.month]
          color: Color.foreground
          font.family: Style.font.family
          font.pixelSize: 14
          font.weight: Font.DemiBold
        }

        Repeater {
          model: [{ g: "󰅁", d: -1 }, { g: "󰅂", d: 1 }]
          Rectangle {
            required property var modelData
            width: 26
            height: 26
            radius: 13
            color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, arrow.containsMouse ? 0.14 : 0)
            Text {
              anchors.centerIn: parent
              text: modelData.g
              color: Color.foreground
              font.family: Style.font.family
              font.pixelSize: 14
            }
            MouseArea {
              id: arrow
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: cal.step(modelData.d)
            }
          }
        }
      }

      GridLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        columns: 7
        rowSpacing: 2
        columnSpacing: 2

        Repeater {
          model: cal.weekdays
          Text {
            required property var modelData
            // equal columns: same preferred width everywhere, extra space shared evenly
            Layout.fillWidth: true
            Layout.preferredWidth: 10
            horizontalAlignment: Text.AlignHCenter
            text: modelData
            color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.55)
            font.family: Style.font.family
            font.pixelSize: 10
          }
        }

        Repeater {
          model: cal.cells
          Rectangle {
            required property var modelData
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 10
            Layout.preferredHeight: 10
            radius: Math.min(width, height) / 2
            color: modelData.today ? Color.accent : "transparent"
            Text {
              anchors.centerIn: parent
              text: modelData.day
              color: modelData.today ? Color.background
                : !modelData.inMonth ? Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.3)
                : modelData.weekend ? Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.7)
                : Color.foreground
              font.family: Style.font.family
              font.pixelSize: 12
              font.weight: modelData.today ? Font.DemiBold : Font.Normal
            }
          }
        }
      }
    }
  }
}
