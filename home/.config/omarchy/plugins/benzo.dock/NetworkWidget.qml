import QtQuick
import QtQuick.Layouts
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.Commons

// Desktop widget: a network place (Samba / Windows share). Enter the server's
// IP, the share, the user name and the password; it connects (and reconnects
// after a restart) through gvfs with ~/.local/bin/benzo-smb. Browse the
// folders, double click opens, drop files on it to upload (from the desktop or
// the file manager), ⬇ copies a file to the desktop, new folder, delete,
// open in the file manager. The password is kept in the GNOME keyring only.
Item {
  id: net

  implicitWidth: 378
  implicitHeight: 418

  // set by Desktop.qml
  property var widgetConfig: ({})
  property var saveConfig: null
  property string widgetId: ""
  property var setTextEntry: null

  readonly property string host: String((widgetConfig && widgetConfig.host) || "")
  readonly property string share: String((widgetConfig && widgetConfig.share) || "")
  readonly property string user: String((widgetConfig && widgetConfig.user) || "")
  readonly property string domain: String((widgetConfig && widgetConfig.domain) || "")
  readonly property bool configured: host !== "" && share !== ""
  // the keyring entry of this widget's password (read when used: right after
  // widgetId changes a bound property may still have the old value)
  function key() { return net.widgetId || "smb" }

  property bool editing: false
  // the settings page: asked for, or nothing set up yet
  readonly property bool setup: net.editing || !net.configured
  property bool connecting: false
  property string error: ""
  property string root: "" // local path of the mounted share
  property string sub: "" // folder inside the share, "" = its top
  property string confirmDelete: "" // path waiting for the second click
  property string selected: ""

  readonly property string dir: net.root ? net.root + (net.sub ? "/" + net.sub : "") : ""
  readonly property string desktopDir: Quickshell.env("HOME") + "/Asztal"

  // called by the desktop when icons are dropped on the widget
  property var acceptPaths: function(paths) { net.upload(paths) }

  onWidgetIdChanged: if (net.configured && !net.root) net.connect()
  Component.onCompleted: if (net.configured && net.widgetId) net.connect()

  function connect() {
    if (!net.configured || connector.running) return
    net.connecting = true
    net.error = ""
    connector.command = ["benzo-smb", "connect", net.host, net.share, net.user, net.domain, net.key()]
    connector.running = true
  }

  function disconnect() {
    Util.execArgv(["benzo-smb", "disconnect", net.host, net.share])
    net.root = ""
    net.sub = ""
  }

  function saveSettings() {
    var cfg = {
      host: hostField.text.trim().replace(/^\\+|^smb:\/\//i, "").replace(/[\\\/]+$/, ""),
      share: shareField.text.trim().replace(/^[\\\/]+|[\\\/]+$/g, ""),
      user: userField.text.trim(),
      domain: domainField.text.trim()
    }
    if (!cfg.host || !cfg.share) {
      net.error = "Add meg a szerver címét és a megosztás nevét."
      return
    }
    if (net.root) net.disconnect()
    if (net.saveConfig) net.saveConfig(cfg)
    net.editing = false
    net.setTextEntry && net.setTextEntry(false)
    // the password goes to the keyring (through the environment, never a file)
    if (passField.text !== "" || !cfg.user) {
      passStore.environment = { "BENZO_SMB_PASSWORD": cfg.user ? passField.text : "" }
      passStore.command = ["benzo-smb", "setpass", net.key()]
      passStore.running = true
    } else {
      connectLater.restart()
    }
    passField.text = ""
  }

  // the config binding updates a moment after saveConfig
  Timer {
    id: connectLater
    interval: 50
    onTriggered: net.connect()
  }

  Process {
    id: passStore
    onExited: connectLater.restart()
  }

  Process {
    id: connector
    stdout: StdioCollector {
      onStreamFinished: {
        net.connecting = false
        try {
          var r = JSON.parse(text)
          if (r.ok) {
            net.root = r.path
            net.error = ""
          } else {
            net.root = ""
            net.error = r.error || "Nem sikerült csatlakozni."
          }
        } catch (e) {
          net.error = "Nem sikerült csatlakozni."
        }
      }
    }
  }

  function enter(name) {
    net.sub = net.sub ? net.sub + "/" + name : name
    net.selected = ""
    net.confirmDelete = ""
  }

  function up() {
    var i = net.sub.lastIndexOf("/")
    net.sub = i < 0 ? "" : net.sub.slice(0, i)
    net.selected = ""
    net.confirmDelete = ""
  }

  function open(path, isDir, name) {
    if (isDir) net.enter(name)
    else Util.execArgv(["gio", "open", path])
  }

  function upload(paths) {
    if (!net.dir || paths.length === 0) return
    Util.execArgv(["benzo-files", "drop", net.dir].concat(paths))
    net.refreshSoon()
  }

  function toDesktop(path) {
    Util.execArgv(["benzo-files", "drop", net.desktopDir, path])
  }

  function remove(path) {
    if (net.confirmDelete !== path) {
      net.confirmDelete = path
      return
    }
    net.confirmDelete = ""
    Util.execArgv(["benzo-smb", "delete", path])
    net.refreshSoon()
  }

  function newFolder() {
    Util.execArgv(["benzo-smb", "mkdir", net.dir])
    net.refreshSoon()
  }

  // a share doesn't tell us about changes: read the folder again
  function refresh() {
    files.folder = ""
    // bound again, so it keeps following the folder being browsed
    Qt.callLater(function() { files.folder = Qt.binding(function() { return net.dir ? "file://" + net.dir : "" }) })
  }

  function refreshSoon() {
    refreshA.restart()
    refreshB.restart()
  }

  Timer { id: refreshA; interval: 700; onTriggered: net.refresh() }
  Timer { id: refreshB; interval: 3000; onTriggered: net.refresh() }

  // and every few seconds while it is open
  Timer {
    interval: 8000
    repeat: true
    running: net.dir !== "" && !net.setup
    onTriggered: net.refresh()
  }

  FolderListModel {
    id: files
    folder: net.dir ? "file://" + net.dir : ""
    showDirsFirst: true
    showHidden: false
    showDotAndDotDot: false
    sortField: FolderListModel.Name
  }

  function glyph(name, isDir) {
    if (isDir) return "󰉋"
    var ext = String(name).split(".").pop().toLowerCase()
    if (["jpg", "jpeg", "png", "gif", "webp", "bmp", "svg", "heic"].indexOf(ext) !== -1) return "󰈟"
    if (["mp4", "mkv", "avi", "mov", "webm"].indexOf(ext) !== -1) return "󰈫"
    if (["mp3", "flac", "wav", "ogg", "m4a"].indexOf(ext) !== -1) return "󰈣"
    if (["zip", "rar", "7z", "tar", "gz", "xz"].indexOf(ext) !== -1) return "󰗄"
    if (["pdf"].indexOf(ext) !== -1) return "󰈦"
    if (["doc", "docx", "odt", "txt", "md", "rtf"].indexOf(ext) !== -1) return "󰈙"
    if (["xls", "xlsx", "ods", "csv"].indexOf(ext) !== -1) return "󰈛"
    return "󰈔"
  }

  function size(bytes) {
    if (bytes < 1024) return bytes + " B"
    if (bytes < 1048576) return (bytes / 1024).toFixed(0) + " KB"
    if (bytes < 1073741824) return (bytes / 1048576).toFixed(1) + " MB"
    return (bytes / 1073741824).toFixed(1) + " GB"
  }

  readonly property color fg: Color.foreground
  function dim(a) { return Qt.rgba(Color.foreground.r, Color.foreground.g, Color.foreground.b, a) }

  Rectangle {
    anchors.fill: parent
    radius: 22
    color: Qt.rgba(Color.background.r, Color.background.g, Color.background.b, 0.95)
    border.width: drop.containsDrag ? 2 : 1
    border.color: drop.containsDrag ? Color.accent : net.dim(0.12)

    // files from the file manager (or a system drag) are uploaded here
    DropArea {
      id: drop
      anchors.fill: parent
      enabled: net.dir !== "" && !net.setup
      onDropped: function(d) {
        if (!d.hasUrls) return
        var list = []
        for (var i = 0; i < d.urls.length; i++) list.push(String(d.urls[i]))
        net.upload(list)
        d.acceptProposedAction()
      }
    }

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
          color: Color.accent
          Text {
            anchors.centerIn: parent
            text: "󰒍"
            color: Color.background
            font.family: Style.font.family
            font.pixelSize: 16
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 0
          Text {
            Layout.fillWidth: true
            text: net.configured ? "\\\\" + net.host + "\\" + net.share : "Hálózati hely"
            elide: Text.ElideMiddle
            color: net.fg
            font.family: Style.font.family
            font.pixelSize: 13
            font.weight: Font.DemiBold
          }
          Text {
            text: net.setup ? "Beállítás"
              : net.connecting ? "Csatlakozás…"
              : net.root ? "Csatlakozva" + (net.user ? " · " + net.user : " · vendég")
              : net.error ? "Nincs kapcsolat" : "Nincs csatlakozva"
            color: net.root && !net.setup ? "#4caf50" : net.dim(0.55)
            font.family: Style.font.family
            font.pixelSize: 10
          }
        }

        HeadButton {
          glyph: "󰒓"
          tip: "Beállítások"
          visible: !net.setup
          onClicked: {
            hostField.text = net.host
            shareField.text = net.share
            userField.text = net.user
            domainField.text = net.domain
            passField.text = ""
            net.editing = true
          }
        }
        HeadButton {
          glyph: net.root ? "󰅙" : "󰌘"
          tip: net.root ? "Leválasztás" : "Csatlakozás"
          visible: !net.setup
          onClicked: net.root ? net.disconnect() : net.connect()
        }
      }

      // ---- settings ----
      ColumnLayout {
        visible: net.setup
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 6

        Field { id: hostField; label: "Szerver (IP-cím vagy név)"; placeholder: "192.168.1.10"; text: net.host }
        Field { id: shareField; label: "Megosztás neve"; placeholder: "Megosztott"; text: net.share }
        Field { id: userField; label: "Felhasználónév (üresen: vendég)"; placeholder: "felhasználó"; text: net.user }
        Field {
          id: passField
          label: net.configured && net.user ? "Jelszó (üresen: a mentett marad)" : "Jelszó"
          placeholder: "••••••••"
          password: true
        }
        Field { id: domainField; label: "Munkacsoport (nem kötelező)"; placeholder: "WORKGROUP"; text: net.domain }

        Text {
          visible: net.error !== ""
          Layout.fillWidth: true
          text: net.error
          wrapMode: Text.Wrap
          color: "#e5534b"
          font.family: Style.font.family
          font.pixelSize: 11
        }

        Item { Layout.fillHeight: true }

        RowLayout {
          Layout.fillWidth: true
          spacing: 8
          Item { Layout.fillWidth: true }
          PillButton {
            text: "Mégse"
            visible: net.configured
            onClicked: {
              net.editing = false
              net.error = ""
              net.setTextEntry && net.setTextEntry(false)
            }
          }
          PillButton {
            text: "Mentés és csatlakozás"
            primary: true
            onClicked: net.saveSettings()
          }
        }
      }

      // ---- browser ----
      ColumnLayout {
        visible: !net.setup
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: 6

        // toolbar
        RowLayout {
          visible: net.root !== ""
          Layout.fillWidth: true
          spacing: 4

          HeadButton { glyph: "󰁍"; tip: "Vissza"; enabled: net.sub !== ""; onClicked: net.up() }
          Text {
            Layout.fillWidth: true
            text: "/" + net.sub
            elide: Text.ElideLeft
            color: net.dim(0.7)
            font.family: Style.font.family
            font.pixelSize: 11
          }
          HeadButton { glyph: "󰉗"; tip: "Új mappa"; onClicked: net.newFolder() }
          HeadButton { glyph: "󰑐"; tip: "Frissítés"; onClicked: net.refresh() }
          HeadButton {
            glyph: "󰉋"
            tip: "Megnyitás a fájlkezelőben"
            onClicked: Util.execArgv(["uwsm-app", "--", "nautilus", "--new-window", net.dir])
          }
        }

        // status (not connected)
        ColumnLayout {
          visible: net.root === ""
          Layout.fillWidth: true
          Layout.fillHeight: true
          spacing: 10

          Item { Layout.fillHeight: true }
          Text {
            Layout.alignment: Qt.AlignHCenter
            text: net.connecting ? "󰒍" : "󰅛"
            color: net.connecting ? Color.accent : net.dim(0.4)
            font.family: Style.font.family
            font.pixelSize: 34
          }
          Text {
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: net.connecting ? "Csatlakozás a megosztáshoz…" : (net.error || "Nincs csatlakozva.")
            color: net.error && !net.connecting ? "#e5534b" : net.dim(0.7)
            font.family: Style.font.family
            font.pixelSize: 12
          }
          PillButton {
            Layout.alignment: Qt.AlignHCenter
            visible: !net.connecting
            text: "Csatlakozás"
            primary: true
            onClicked: net.connect()
          }
          Item { Layout.fillHeight: true }
        }

        // files
        ListView {
          id: list
          visible: net.root !== ""
          Layout.fillWidth: true
          Layout.fillHeight: true
          clip: true
          spacing: 1
          model: files
          boundsBehavior: Flickable.StopAtBounds

          delegate: Rectangle {
            id: row
            required property string fileName
            required property string filePath
            required property bool fileIsDir
            required property var fileSize
            width: list.width
            height: 30
            radius: 8
            readonly property bool isSel: net.selected === filePath
            color: isSel ? Qt.rgba(Color.accent.r, Color.accent.g, Color.accent.b, 0.22)
              : rowHover.hovered ? net.dim(0.07) : "transparent"

            // hovered also while the pointer is on one of the row's buttons
            HoverHandler {
              id: rowHover
            }

            // dragging a row out copies it (to the desktop, a desktop folder,
            // a file manager window): a real system drag with the file's
            // local gvfs path
            Item {
              id: dragProxy
              width: row.width
              height: row.height
              Drag.dragType: Drag.Automatic
              Drag.supportedActions: Qt.CopyAction
              Drag.proposedAction: Qt.CopyAction
              Drag.mimeData: ({ "text/uri-list": "file://" + encodeURI(row.filePath) + "\r\n" })
              Drag.active: rowMouse.drag.active
              Drag.onDragFinished: {
                dragProxy.x = 0
                dragProxy.y = 0
              }
            }

            MouseArea {
              id: rowMouse
              anchors.fill: parent
              hoverEnabled: true
              drag.target: dragProxy
              drag.threshold: 8
              // the row's drag wins over moving the whole widget
              preventStealing: true
              onPressed: {
                net.selected = row.filePath
                row.grabToImage(function(r) { dragProxy.Drag.imageSource = r.url })
              }
              onDoubleClicked: net.open(row.filePath, row.fileIsDir, row.fileName)
            }

            RowLayout {
              anchors.fill: parent
              anchors.leftMargin: 8
              anchors.rightMargin: 4
              spacing: 8

              Text {
                text: net.glyph(row.fileName, row.fileIsDir)
                color: row.fileIsDir ? Color.accent : net.dim(0.75)
                font.family: Style.font.family
                font.pixelSize: 15
              }
              Text {
                Layout.fillWidth: true
                text: row.fileName
                elide: Text.ElideMiddle
                color: net.fg
                font.family: Style.font.family
                font.pixelSize: 12
              }
              Text {
                visible: !row.fileIsDir && !(rowHover.hovered || row.isSel)
                text: net.size(Number(row.fileSize))
                color: net.dim(0.5)
                font.family: Style.font.family
                font.pixelSize: 10
              }
              HeadButton {
                visible: !row.fileIsDir && (rowHover.hovered || row.isSel)
                glyph: "󰇚"
                tip: "Másolás az asztalra"
                small: true
                onClicked: net.toDesktop(row.filePath)
              }
              HeadButton {
                visible: rowHover.hovered || row.isSel || net.confirmDelete === row.filePath
                glyph: net.confirmDelete === row.filePath ? "󰄬" : "󰆴"
                tip: net.confirmDelete === row.filePath ? "Biztosan törlöd? Kattints újra" : "Törlés"
                danger: net.confirmDelete === row.filePath
                small: true
                onClicked: net.remove(row.filePath)
              }
            }
          }

          Text {
            visible: list.count === 0
            anchors.centerIn: parent
            width: parent.width - 30
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: "Üres mappa.\nHúzz ide fájlokat a feltöltéshez."
            color: net.dim(0.45)
            font.family: Style.font.family
            font.pixelSize: 12
          }
        }

        Text {
          visible: net.root !== ""
          Layout.fillWidth: true
          text: net.confirmDelete ? "A törlés végleges (a megosztáson nincs lomtár)." : "Dupla kattintás: megnyitás · Húzással ki és be másolhatsz"
          elide: Text.ElideRight
          color: net.confirmDelete ? "#e5534b" : net.dim(0.45)
          font.family: Style.font.family
          font.pixelSize: 10
        }
      }
    }
  }

  // ---- small building blocks ----

  component HeadButton: Rectangle {
    id: hb
    property string glyph: ""
    property string tip: ""
    property bool small: false
    property bool danger: false
    readonly property bool hovered: hbMouse.containsMouse
    signal clicked()
    Layout.preferredWidth: small ? 24 : 28
    Layout.preferredHeight: small ? 24 : 28
    radius: small ? 7 : 9
    opacity: enabled ? 1 : 0.35
    color: danger ? "#c42b1c" : hbMouse.containsMouse ? net.dim(0.14) : "transparent"
    Text {
      anchors.centerIn: parent
      text: hb.glyph
      color: hb.danger ? "white" : net.fg
      font.family: Style.font.family
      font.pixelSize: hb.small ? 13 : 15
    }
    MouseArea {
      id: hbMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: hb.clicked()
    }
  }

  component PillButton: Rectangle {
    id: pb
    property string text: ""
    property bool primary: false
    signal clicked()
    Layout.preferredWidth: pbText.implicitWidth + 24
    Layout.preferredHeight: 30
    radius: 15
    color: pb.primary ? (pbMouse.containsMouse ? Qt.lighter(Color.accent, 1.15) : Color.accent)
      : pbMouse.containsMouse ? net.dim(0.14) : net.dim(0.07)
    Text {
      id: pbText
      anchors.centerIn: parent
      text: pb.text
      color: pb.primary ? Color.background : net.fg
      font.family: Style.font.family
      font.pixelSize: 11
      font.weight: Font.DemiBold
    }
    MouseArea {
      id: pbMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: pb.clicked()
    }
  }

  component Field: ColumnLayout {
    id: fld
    property string label: ""
    property string placeholder: ""
    property bool password: false
    property alias text: input.text
    Layout.fillWidth: true
    spacing: 2

    Text {
      text: fld.label
      color: net.dim(0.6)
      font.family: Style.font.family
      font.pixelSize: 10
    }
    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: 28
      radius: 8
      color: net.dim(0.06)
      border.width: input.activeFocus ? 2 : 1
      border.color: input.activeFocus ? Color.accent : net.dim(0.12)

      TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 10
        anchors.rightMargin: 10
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        color: net.fg
        selectionColor: Color.accent
        echoMode: fld.password ? TextInput.Password : TextInput.Normal
        activeFocusOnTab: true
        font.family: Style.font.family
        font.pixelSize: 12
        onActiveFocusChanged: if (activeFocus && net.setTextEntry) net.setTextEntry(true)
        Keys.onReturnPressed: net.saveSettings()
        Keys.onEnterPressed: net.saveSettings()
        Keys.onEscapePressed: {
          input.focus = false
          if (net.setTextEntry) net.setTextEntry(false)
        }

        Text {
          visible: !input.text
          anchors.verticalCenter: parent.verticalCenter
          text: fld.placeholder
          color: net.dim(0.35)
          font: input.font
        }

        MouseArea {
          anchors.fill: parent
          visible: !input.activeFocus
          cursorShape: Qt.IBeamCursor
          onClicked: input.forceActiveFocus()
        }
      }
    }
  }
}
