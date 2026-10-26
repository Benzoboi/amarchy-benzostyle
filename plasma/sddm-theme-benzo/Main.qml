import QtQuick 2.0
import SddmComponents 2.0

// benzo: the Omarchy login screen plus a session switch under the password
// box (GNOME, Omarchy, or Plasma when installed). Up/Down or a click on the
// name changes it; GNOME is the default every time, so a reboot or logout
// always leads back to it.
Rectangle {
  id: root
  width: 640
  height: 480
  color: "#1a1b26"

  property string currentUser: userModel.lastUser
  property bool loginFailed: false

  // Session names come through the model's "name" role (Qt.DisplayRole is
  // empty in SDDM's session model), collected by the Repeater below.
  property var names: []
  function sessionName(i) {
    return names[i] || ""
  }

  // The sessions offered: GNOME (not GNOME Classic) first, then Omarchy (the
  // uwsm one), then Plasma (Wayland).
  // The plain Hyprland entries stay hidden; with no match, all are offered.
  property var choices: {
    var omarchy = -1, uwsm = -1, plasma = -1, gnome = -1, all = []
    for (var i = 0; i < names.length; i++) {
      var name = sessionName(i)
      all.push(i)
      if (name.indexOf("Omarchy") !== -1 && omarchy < 0)
        omarchy = i
      else if (name.indexOf("uwsm") !== -1 && uwsm < 0)
        uwsm = i
      else if (name.indexOf("Plasma") !== -1 && name.indexOf("X11") === -1 && plasma < 0)
        plasma = i
      else if (name === "GNOME" && gnome < 0)
        gnome = i
    }
    var picked = []
    if (gnome >= 0)
      picked.push(gnome)
    if (omarchy >= 0 || uwsm >= 0)
      picked.push(omarchy >= 0 ? omarchy : uwsm)
    if (plasma >= 0)
      picked.push(plasma)
    return picked.length > 0 ? picked : all
  }
  property int choice: 0
  property int sessionIndex: choices.length > 0 ? choices[choice % choices.length] : sessionModel.lastIndex

  Repeater {
    model: sessionModel
    delegate: Item {
      Component.onCompleted: {
        var n = root.names.slice()
        n[index] = (model.name || "").toString()
        root.names = n
      }
    }
  }

  function cycle(step) {
    if (choices.length > 1)
      choice = (choice + step + choices.length) % choices.length
  }

  function label(i) {
    var name = sessionName(i)
    if (name.indexOf("Omarchy") !== -1 || name.indexOf("uwsm") !== -1)
      return "Omarchy"
    if (name.indexOf("Plasma") !== -1)
      return "KDE Plasma"
    return name
  }

  Connections {
    target: sddm
    function onLoginFailed() {
      root.loginFailed = true
      password.text = ""
      password.focus = true
    }
    function onLoginSucceeded() {
      root.loginFailed = false
    }
  }

  Column {
    anchors.centerIn: parent
    spacing: 40

    Image {
      id: logo
      source: "logo.png"
      width: Math.min(sourceSize.width, root.width * 0.8)
      height: sourceSize.width > 0 ? Math.round(width * sourceSize.height / sourceSize.width) : 0
      fillMode: Image.PreserveAspectFit
      anchors.horizontalCenter: parent.horizontalCenter
    }

    Row {
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: 15

      Image {
        source: root.loginFailed ? "lock-failed.png" : "lock.png"
        width: 34
        height: 38
        fillMode: Image.PreserveAspectFit
        anchors.verticalCenter: parent.verticalCenter
      }

      Item {
        width: entry.width
        height: entry.height

        Image {
          id: entry
          source: root.loginFailed ? "entry-failed.png" : "entry.png"
          anchors.centerIn: parent
        }

        Row {
          anchors.left: parent.left
          anchors.leftMargin: 20
          anchors.verticalCenter: parent.verticalCenter
          spacing: 5

          Repeater {
            model: Math.min(password.text.length, 21)

            Image {
              source: "bullet.png"
              width: 7
              height: 7
            }
          }
        }

        TextInput {
          id: password
          anchors.fill: parent
          anchors.leftMargin: 20
          anchors.rightMargin: 20
          verticalAlignment: TextInput.AlignVCenter
          echoMode: TextInput.Password
          font.family: "JetBrainsMono Nerd Font"
          font.pixelSize: 24
          font.letterSpacing: 5
          passwordCharacter: "•"
          color: "transparent"
          selectionColor: "transparent"
          selectedTextColor: "transparent"
          cursorDelegate: Item {}
          focus: true

          onTextChanged: root.loginFailed = false

          Keys.onPressed: {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
              sddm.login(root.currentUser, password.text, root.sessionIndex)
              event.accepted = true
            } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
              root.cycle(event.key === Qt.Key_Down ? 1 : -1)
              event.accepted = true
            }
          }
        }
      }
    }

    Text {
      id: session
      objectName: "sessionLabel"
      anchors.horizontalCenter: parent.horizontalCenter
      visible: root.choices.length > 1
      text: "▴  " + root.label(root.sessionIndex) + "  ▾"
      color: sessionMouse.containsMouse ? "#c0caf5" : "#7aa2f7"
      font.family: "JetBrainsMono Nerd Font"
      font.pixelSize: 18

      MouseArea {
        id: sessionMouse
        anchors.fill: parent
        anchors.margins: -10
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          root.cycle(1)
          password.forceActiveFocus()
        }
      }
    }
  }

  Component.onCompleted: password.forceActiveFocus()
}
