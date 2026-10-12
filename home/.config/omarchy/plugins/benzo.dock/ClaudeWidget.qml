import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Commons

// Desktop widget: a Claude assistant for the whole system. Each message runs
// Claude Code headless (`claude -p ... --resume <session>`) in the home folder,
// with the same permissions as an interactive session in auto mode, so it can
// do anything you could ask in the terminal. The conversation continues
// across restarts (session ID in the widget config, transcript in
// ~/.local/state/benzo-dock/claude/<widget id>.json).
Item {
  id: chat

  implicitWidth: 378
  implicitHeight: 524

  // set by Desktop.qml
  property var widgetConfig: ({})
  property var saveConfig: null
  property string widgetId: ""
  property var setTextEntry: null // keeps the keyboard on the desktop while typing

  readonly property string session: String((widgetConfig && widgetConfig.session) || "")
  readonly property string logFile: Quickshell.env("HOME") + "/.local/state/benzo-dock/claude/" + (chat.widgetId || "claude") + ".json"

  // [{ role: "user" | "assistant" | "tool" | "error", text }]
  property var messages: []
  property bool busy: false
  property string pendingSession: ""

  readonly property string systemNote: "A felhasználó az asztali Claude widgetjéből ír (Omarchy / Hyprland, Arch Linux). "
    + "Válaszolj magyarul, tömören; a widget kicsi, kerüld a hosszú kódblokkokat, ha nem kérik. "
    + "A gépen a felhasználó saját asztali beállításai a ~/benzo-desktop git-tárolóban vannak."

  function push(role, text) {
    chat.messages = chat.messages.concat([{ role: role, text: text }])
    list.positionViewAtEnd()
  }

  // append to the last assistant bubble while it streams
  function appendAssistant(text) {
    var msgs = chat.messages.slice()
    if (msgs.length > 0 && msgs[msgs.length - 1].role === "assistant" && chat.busy) {
      msgs[msgs.length - 1] = { role: "assistant", text: msgs[msgs.length - 1].text + "\n\n" + text }
      chat.messages = msgs
    } else {
      chat.messages = msgs.concat([{ role: "assistant", text: text }])
    }
    list.positionViewAtEnd()
  }

  function send(text) {
    text = String(text).trim()
    if (!text || chat.busy) return
    chat.push("user", text)
    chat.busy = true
    var argv = ["claude", "-p", text, "--output-format", "stream-json", "--verbose",
      "--permission-mode", "auto", "--append-system-prompt", chat.systemNote]
    if (chat.session) argv.push("--resume", chat.session)
    // stdin closed: otherwise claude waits 3 s for piped input
    runner.command = ["sh", "-c", 'cd "$HOME" && exec "$@" </dev/null', "sh"].concat(argv)
    runner.running = true
  }

  function stop() {
    runner.signal(15)
  }

  function newChat() {
    if (chat.busy) chat.stop()
    chat.messages = []
    if (chat.saveConfig) chat.saveConfig({})
    saveLog()
  }

  function saveLog() {
    Util.execArgv(["mkdir", "-p", Quickshell.env("HOME") + "/.local/state/benzo-dock/claude"])
    logStore.setText(JSON.stringify(chat.messages.slice(-200)))
  }

  function toolLine(use) {
    var i = use.input || {}
    var what = i.command || i.file_path || i.pattern || i.url || i.query || i.description || ""
    return "⚙ " + use.name + (what ? ": " + String(what).split("\n")[0].slice(0, 90) : "")
  }

  FileView {
    id: logStore
    path: chat.widgetId ? chat.logFile : ""
    printErrors: false
    onLoaded: {
      try {
        chat.messages = JSON.parse(text())
      } catch (e) {
        chat.messages = []
      }
      list.positionViewAtEnd()
    }
  }

  Process {
    id: runner
    stdout: SplitParser {
      onRead: function(line) {
        var d
        try {
          d = JSON.parse(line)
        } catch (e) {
          return
        }
        if (d.type === "system" && d.session_id) {
          chat.pendingSession = d.session_id
        } else if (d.type === "assistant" && d.message && d.message.content) {
          d.message.content.forEach(function(c) {
            if (c.type === "text" && c.text.trim()) chat.appendAssistant(c.text.trim())
            else if (c.type === "tool_use") chat.push("tool", chat.toolLine(c))
          })
        } else if (d.type === "result") {
          if (d.is_error) chat.push("error", String(d.result || "Hiba történt."))
          if (d.session_id) chat.pendingSession = d.session_id
        }
      }
    }
    stderr: SplitParser {
      onRead: function(line) {
        if (/error/i.test(line)) chat.push("error", line)
      }
    }
    onExited: function(code) {
      chat.busy = false
      if (chat.pendingSession && chat.pendingSession !== chat.session && chat.saveConfig)
        chat.saveConfig({ session: chat.pendingSession })
      if (code !== 0 && code !== 143 && code !== 15) chat.push("error", "A Claude kilépett (" + code + ").")
      if (code === 143 || code === 15) chat.push("error", "Leállítva.")
      chat.saveLog()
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

      // header
      RowLayout {
        Layout.fillWidth: true
        spacing: 8

        Rectangle {
          Layout.preferredWidth: 30
          Layout.preferredHeight: 30
          radius: 9
          color: "#d97757"
          Text {
            anchors.centerIn: parent
            text: "✳"
            color: "white"
            font.pixelSize: 16
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 0
          Text {
            text: "Claude"
            color: Color.foreground
            font.family: Style.font.family
            font.pixelSize: 14
            font.weight: Font.DemiBold
          }
          Text {
            text: chat.busy ? "Dolgozik…" : "Kérj bármit a gépeden"
            color: chat.busy ? "#d97757" : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.55)
            font.family: Style.font.family
            font.pixelSize: 10
          }
        }

        Rectangle {
          Layout.preferredWidth: newText.implicitWidth + 18
          Layout.preferredHeight: 26
          radius: 13
          color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, newMouse.containsMouse ? 0.14 : 0.07)
          Text {
            id: newText
            anchors.centerIn: parent
            text: "Új beszélgetés"
            color: Color.foreground
            font.family: Style.font.family
            font.pixelSize: 10
          }
          MouseArea {
            id: newMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: chat.newChat()
          }
        }
      }

      // messages
      ListView {
        id: list
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        spacing: 6
        model: chat.messages
        boundsBehavior: Flickable.StopAtBounds

        delegate: Item {
          id: msg
          required property var modelData
          width: list.width
          height: bubble.height

          readonly property bool mine: modelData.role === "user"

          Rectangle {
            id: bubble
            anchors.right: msg.mine ? parent.right : undefined
            anchors.left: msg.mine ? undefined : parent.left
            width: Math.min(list.width * (msg.modelData.role === "tool" ? 1 : 0.88), body.implicitWidth + 20)
            height: body.implicitHeight + (msg.modelData.role === "tool" ? 8 : 14)
            radius: 12
            color: msg.mine ? "#d97757"
              : msg.modelData.role === "tool" ? "transparent"
              : msg.modelData.role === "error" ? Qt.rgba(0.9, 0.33, 0.3, 0.2)
              : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.07)

            Text {
              id: body
              anchors.centerIn: parent
              width: Math.min(implicitWidth, list.width * (msg.modelData.role === "tool" ? 1 : 0.88) - 20)
              text: msg.modelData.text
              textFormat: msg.modelData.role === "assistant" ? Text.MarkdownText : Text.PlainText
              wrapMode: Text.Wrap
              elide: msg.modelData.role === "tool" ? Text.ElideRight : Text.ElideNone
              maximumLineCount: msg.modelData.role === "tool" ? 1 : 10000
              color: msg.mine ? "white"
                : msg.modelData.role === "tool" ? Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.5)
                : Color.foreground
              linkColor: Color.accent
              onLinkActivated: function(link) { Util.execArgv(["xdg-open", link]) }
              font.family: Style.font.family
              font.pixelSize: msg.modelData.role === "tool" ? 10 : 12
            }
          }
        }

        Text {
          visible: chat.messages.length === 0
          anchors.centerIn: parent
          width: parent.width - 40
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          text: "Írj ide bármit, amit nekem is írnál:\n„Állítsd át a háttérképet”,\n„Mennyi hely van a lemezen?”,\n„Telepítsd fel a VLC kodekjeit”…"
          color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.45)
          font.family: Style.font.family
          font.pixelSize: 12
        }
      }

      // input
      Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(110, input.implicitHeight + 20)
        radius: 16
        color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.06)
        border.width: input.activeFocus ? 2 : 1
        border.color: input.activeFocus ? "#d97757" : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12)

        Flickable {
          id: inputFlick
          anchors.fill: parent
          anchors.leftMargin: 12
          anchors.rightMargin: 44
          anchors.topMargin: 10
          anchors.bottomMargin: 10
          contentHeight: input.implicitHeight
          clip: true

          TextEdit {
            id: input
            width: inputFlick.width
            wrapMode: TextEdit.Wrap
            color: Color.foreground
            selectionColor: "#d97757"
            font.family: Style.font.family
            font.pixelSize: 12
            onActiveFocusChanged: if (chat.setTextEntry) chat.setTextEntry(activeFocus)
            Keys.onPressed: function(e) {
              if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) {
                chat.send(input.text)
                input.text = ""
                e.accepted = true
              } else if (e.key === Qt.Key_Escape) {
                input.focus = false
                e.accepted = true
              }
            }

            Text {
              visible: !input.text
              text: chat.busy ? "Várj, dolgozom…" : "Üzenet Claude-nak…"
              color: Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.4)
              font: input.font
            }
          }

          MouseArea {
            anchors.fill: parent
            visible: !input.activeFocus
            cursorShape: Qt.IBeamCursor
            onClicked: input.forceActiveFocus()
          }
        }

        // send / stop
        Rectangle {
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.margins: 7
          width: 30
          height: 30
          radius: 15
          color: chat.busy ? "#c42b1c" : (input.text.trim() ? "#d97757" : Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, 0.12))
          Text {
            anchors.centerIn: parent
            text: chat.busy ? "󰓛" : "󰁝"
            color: "white"
            font.family: Style.font.family
            font.pixelSize: 14
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              if (chat.busy) chat.stop()
              else {
                chat.send(input.text)
                input.text = ""
              }
            }
          }
        }
      }
    }
  }
}
