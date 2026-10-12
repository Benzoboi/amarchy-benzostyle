import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons

// Desktop widget: weather from wttr.in (in Hungarian), for the location set in
// Omarchy's weather settings, or by IP when none is set. Current temperature,
// condition, feels-like, humidity, wind and a 3-day forecast. Every 15 minutes.
Item {
  id: weather

  implicitWidth: 282
  implicitHeight: 206

  property var now: null
  property var days: []
  property string place: ""
  property string error: ""
  property string query: ""

  readonly property var dayNames: ["V", "H", "K", "Sze", "Cs", "P", "Szo"]

  // the location Omarchy's weather panel uses, if any
  FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/settings/weather.json"
    printErrors: false
    onLoaded: {
      try {
        var s = JSON.parse(text())
        weather.query = s.latitude !== null && s.latitude !== undefined ? s.latitude + "," + s.longitude : encodeURIComponent(s.name || "")
      } catch (e) {
        weather.query = ""
      }
      weather.refresh()
    }
    onLoadFailed: weather.refresh()
  }

  function refresh() {
    fetch.running = false
    fetch.command = ["curl", "-fsS", "--max-time", "10", "https://wttr.in/" + weather.query + "?format=j1&lang=hu"]
    fetch.running = true
  }

  Timer {
    interval: 15 * 60 * 1000
    repeat: true
    running: true
    onTriggered: weather.refresh()
  }

  Process {
    id: fetch
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var d = JSON.parse(text)
          weather.now = d.current_condition[0]
          weather.days = d.weather || []
          var a = d.nearest_area && d.nearest_area[0]
          weather.place = a ? a.areaName[0].value : ""
          weather.error = ""
        } catch (e) {
          weather.error = "Nem érhető el az időjárás."
        }
      }
    }
  }

  // wttr.in weather codes -> Nerd Font icons
  function icon(code, night) {
    code = Number(code)
    if (code === 113) return night ? "󰖔" : "󰖙"
    if (code === 116) return night ? "󰼱" : "󰖕"
    if (code === 119 || code === 122) return "󰖐"
    if (code === 143 || code === 248 || code === 260) return "󰖑"
    if ([200, 386, 389, 392, 395].indexOf(code) !== -1) return "󰙾"
    if ([179, 227, 230, 323, 326, 329, 332, 335, 338, 368, 371].indexOf(code) !== -1) return "󰖘"
    if ([182, 185, 281, 284, 311, 314, 317, 320, 350, 362, 365, 374, 377].indexOf(code) !== -1) return "󰙿"
    return "󰖗" // rain
  }

  // wttr.in often has no Hungarian text: translate the usual descriptions
  readonly property var huText: ({
    "sunny": "Napos", "clear": "Derült", "partly cloudy": "Részben felhős", "cloudy": "Felhős",
    "overcast": "Borult", "mist": "Párás", "fog": "Köd", "freezing fog": "Fagyos köd",
    "patchy rain nearby": "Helyenként eső", "patchy rain possible": "Helyenként eső",
    "patchy light rain": "Helyenként gyenge eső", "light rain": "Gyenge eső", "light drizzle": "Szitálás",
    "patchy light drizzle": "Helyenként szitálás", "moderate rain": "Mérsékelt eső", "heavy rain": "Erős eső",
    "moderate rain at times": "Időnként eső", "heavy rain at times": "Időnként erős eső",
    "light rain shower": "Futó zápor", "moderate or heavy rain shower": "Zápor", "torrential rain shower": "Felhőszakadás",
    "light snow": "Gyenge havazás", "patchy light snow": "Helyenként gyenge havazás", "moderate snow": "Havazás",
    "heavy snow": "Erős havazás", "light sleet": "Havas eső", "blowing snow": "Hófúvás", "blizzard": "Hóvihar",
    "thundery outbreaks possible": "Zivatar lehetséges", "thundery outbreaks in nearby": "Zivatar a közelben",
    "patchy light rain with thunder": "Zivatar", "moderate or heavy rain with thunder": "Heves zivatar"
  })

  function desc(c) {
    if (!c) return ""
    // the "Hungarian" field is often English too: translate whichever we get
    var text = (c.lang_hu && c.lang_hu[0] ? c.lang_hu[0].value : "") || (c.weatherDesc && c.weatherDesc[0] ? c.weatherDesc[0].value : "")
    text = String(text).trim()
    return weather.huText[text.toLowerCase()] || text
  }

  readonly property bool night: { var h = new Date().getHours(); return h < 6 || h >= 20 }

  Rectangle {
    anchors.fill: parent
    radius: 22
    gradient: Gradient {
      GradientStop { position: 0.0; color: weather.night ? "#1b2a4a" : "#2f6fb8" }
      GradientStop { position: 1.0; color: weather.night ? "#0f1a30" : "#1c4a85" }
    }
    border.width: 1
    border.color: Qt.rgba(1, 1, 1, 0.12)

    Text {
      visible: weather.now === null
      anchors.centerIn: parent
      text: weather.error || "Betöltés…"
      color: "white"
      font.family: Style.font.family
      font.pixelSize: 13
    }

    ColumnLayout {
      visible: weather.now !== null
      anchors.fill: parent
      anchors.margins: 14
      spacing: 6

      RowLayout {
        Layout.fillWidth: true
        spacing: 10

        Text {
          text: weather.now ? weather.icon(weather.now.weatherCode, weather.night) : ""
          color: "white"
          font.family: Style.font.family
          font.pixelSize: Math.min(54, weather.height * 0.26)
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 0
          Text {
            text: weather.now ? weather.now.temp_C + "°" : ""
            color: "white"
            font.family: Style.font.family
            font.pixelSize: Math.min(40, weather.height * 0.2)
            font.weight: Font.Light
          }
          Text {
            Layout.fillWidth: true
            text: weather.desc(weather.now)
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: Qt.rgba(1, 1, 1, 0.85)
            font.family: Style.font.family
            font.pixelSize: 12
          }
        }

        ColumnLayout {
          spacing: 1
          Text {
            Layout.alignment: Qt.AlignRight
            text: "󰍎 " + weather.place
            color: "white"
            font.family: Style.font.family
            font.pixelSize: 11
          }
          Text {
            Layout.alignment: Qt.AlignRight
            text: weather.now ? "Hőérzet " + weather.now.FeelsLikeC + "°" : ""
            color: Qt.rgba(1, 1, 1, 0.7)
            font.family: Style.font.family
            font.pixelSize: 10
          }
          Text {
            Layout.alignment: Qt.AlignRight
            text: weather.now ? "󰖎 " + weather.now.humidity + "%  󰖝 " + weather.now.windspeedKmph + " km/h" : ""
            color: Qt.rgba(1, 1, 1, 0.7)
            font.family: Style.font.family
            font.pixelSize: 10
          }
        }
      }

      Item { Layout.fillHeight: true }

      // forecast
      RowLayout {
        visible: weather.height > 160
        Layout.fillWidth: true
        spacing: 6

        Repeater {
          model: weather.days.slice(0, 3)

          Rectangle {
            id: day
            required property var modelData
            required property int index
            Layout.fillWidth: true
            Layout.preferredHeight: 58
            radius: 12
            color: Qt.rgba(1, 1, 1, 0.12)

            Column {
              anchors.centerIn: parent
              spacing: 1
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: day.index === 0 ? "Ma" : weather.dayNames[new Date(day.modelData.date).getDay()]
                color: Qt.rgba(1, 1, 1, 0.8)
                font.family: Style.font.family
                font.pixelSize: 10
              }
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: weather.icon(day.modelData.hourly && day.modelData.hourly[4] ? day.modelData.hourly[4].weatherCode : 116, false)
                color: "white"
                font.family: Style.font.family
                font.pixelSize: 16
              }
              Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: day.modelData.maxtempC + "° / " + day.modelData.mintempC + "°"
                color: "white"
                font.family: Style.font.family
                font.pixelSize: 10
              }
            }
          }
        }
      }
    }
  }
}
