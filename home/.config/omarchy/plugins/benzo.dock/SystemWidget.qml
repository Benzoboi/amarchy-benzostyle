import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons

// Desktop widget: CPU (load and temperature), memory, disk and the NVIDIA GPU.
// The GPU is only queried while it is already awake: nvidia-smi would wake it
// up and drain the battery otherwise. Every 2 seconds.
Item {
  id: sys

  implicitWidth: 282
  implicitHeight: 206

  property real cpu: 0
  property real cpuTemp: 0
  property real memUsed: 0
  property real memTotal: 1
  property real diskUsed: 0
  property real diskTotal: 1
  property bool gpuAwake: false
  property real gpu: 0
  property real gpuTemp: 0
  property var lastCpu: null

  Timer {
    interval: 2000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: {
      probe.running = false
      probe.running = true
    }
  }

  Process {
    id: probe
    command: ["sh", "-c", [
      "head -1 /proc/stat",
      "grep -E '^(MemTotal|MemAvailable):' /proc/meminfo",
      "for z in /sys/class/thermal/thermal_zone*; do [ \"$(cat $z/type)\" = x86_pkg_temp ] && echo temp $(cat $z/temp); done",
      "df -B1 --output=used,size / | tail -1 | sed 's/^/disk /'",
      "s=$(cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_status 2>/dev/null); echo gpustate $s",
      "[ \"$s\" = active ] && nvidia-smi --query-gpu=utilization.gpu,temperature.gpu --format=csv,noheader,nounits 2>/dev/null | sed 's/^/gpu /;s/,//'"
    ].join("; ")]
    stdout: StdioCollector {
      onStreamFinished: {
        String(text).split("\n").forEach(function(line) {
          var f = line.trim().split(/\s+/)
          if (f[0] === "cpu") {
            var v = f.slice(1).map(Number)
            var idle = v[3] + (v[4] || 0), total = v.reduce(function(a, b) { return a + b }, 0)
            if (sys.lastCpu) {
              var dt = total - sys.lastCpu.total, di = idle - sys.lastCpu.idle
              if (dt > 0) sys.cpu = Math.max(0, Math.min(1, 1 - di / dt))
            }
            sys.lastCpu = { total: total, idle: idle }
          } else if (f[0] === "MemTotal:") sys.memTotal = Number(f[1])
          else if (f[0] === "MemAvailable:") sys.memUsed = sys.memTotal - Number(f[1])
          else if (f[0] === "temp" && f[1]) sys.cpuTemp = Number(f[1]) / 1000
          else if (f[0] === "disk") { sys.diskUsed = Number(f[1]); sys.diskTotal = Math.max(1, Number(f[2])) }
          else if (f[0] === "gpustate") sys.gpuAwake = f[1] === "active"
          else if (f[0] === "gpu") { sys.gpu = Number(f[1]) / 100; sys.gpuTemp = Number(f[2]) }
        })
      }
    }
  }

  function gb(kb) {
    return (kb / 1048576).toFixed(1)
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
      spacing: 8

      Text {
        text: "󰍛  Gépterhelés"
        color: Color.foreground
        font.family: Style.font.family
        font.pixelSize: 13
        font.weight: Font.DemiBold
      }

      Meter {
        label: "Processzor"
        value: sys.cpu
        detail: Math.round(sys.cpu * 100) + "%" + (sys.cpuTemp > 0 ? "  ·  " + Math.round(sys.cpuTemp) + " °C" : "")
      }
      Meter {
        label: "Memória"
        value: sys.memUsed / sys.memTotal
        detail: sys.gb(sys.memUsed) + " / " + sys.gb(sys.memTotal) + " GB"
      }
      Meter {
        label: "Lemez"
        value: sys.diskUsed / sys.diskTotal
        detail: Math.round(sys.diskUsed / 1e9) + " / " + Math.round(sys.diskTotal / 1e9) + " GB"
      }
      Meter {
        visible: sys.height > 230
        label: "Videókártya (RTX 3060)"
        value: sys.gpuAwake ? sys.gpu : 0
        detail: sys.gpuAwake ? Math.round(sys.gpu * 100) + "%  ·  " + Math.round(sys.gpuTemp) + " °C" : "alszik"
      }

      Item { Layout.fillHeight: true }
    }
  }

  component Meter: ColumnLayout {
    id: meter
    property string label: ""
    property string detail: ""
    property real value: 0
    Layout.fillWidth: true
    spacing: 3

    readonly property color tint: value > 0.85 ? "#e5534b" : value > 0.6 ? "#e3b341" : Color.accent

    RowLayout {
      Layout.fillWidth: true
      Text {
        text: meter.label
        color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.75)
        font.family: Style.font.family
        font.pixelSize: 11
      }
      Item { Layout.fillWidth: true }
      Text {
        text: meter.detail
        color: Color.foreground
        font.family: Style.font.family
        font.pixelSize: 11
      }
    }

    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: 6
      radius: 3
      color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

      Rectangle {
        width: parent.width * Math.max(0, Math.min(1, meter.value))
        height: parent.height
        radius: 3
        color: meter.tint

        Behavior on width {
          NumberAnimation { duration: 400; easing.type: Easing.OutCubic }
        }
      }
    }
  }
}
