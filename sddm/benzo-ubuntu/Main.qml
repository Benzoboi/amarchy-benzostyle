import QtQuick 2.0
import SddmComponents 2.0

// benzo: clean Ubuntu-style login (aubergine gradient, round avatar, pill
// password field) with the GNOME / Omarchy session switch. Up/Down or a click
// on the session name changes it; GNOME is the default.
Rectangle {
  id: root
  width: 640
  height: 480

  property string currentUser: userModel.lastUser
  property bool loginFailed: false
  property var names: []

  function sessionName(i) { return names[i] || "" }

  property var choices: {
    var omarchy = -1, gnome = -1, all = []
    for (var i = 0; i < names.length; i++) {
      var name = sessionName(i)
      all.push(i)
      if ((name.indexOf("Omarchy") !== -1 || name.indexOf("uwsm") !== -1) && omarchy < 0)
        omarchy = i
      else if (name === "GNOME" && gnome < 0)
        gnome = i
    }
    var picked = []
    if (gnome >= 0) picked.push(gnome)
    if (omarchy >= 0) picked.push(omarchy)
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
    return name
  }

  function doLogin() {
    sddm.login(root.currentUser, password.text, root.sessionIndex)
  }

  Connections {
    target: sddm
    function onLoginFailed() {
      root.loginFailed = true
      password.text = ""
      password.focus = true
    }
    function onLoginSucceeded() { root.loginFailed = false }
  }

  gradient: Gradient {
    GradientStop { position: 0.0; color: "#4a1a3f" }
    GradientStop { position: 0.55; color: "#2c001e" }
    GradientStop { position: 1.0; color: "#1c0014" }
  }

  Text {
    anchors.top: parent.top
    anchors.right: parent.right
    anchors.margins: 24
    text: Qt.formatDateTime(new Date(), "ddd HH:mm")
    color: "#ffffff"
    opacity: 0.85
    font.family: "Ubuntu"
    font.pixelSize: 16
  }

  Column {
    anchors.centerIn: parent
    spacing: 18

    Rectangle {
      id: avatar
      width: 96
      height: 96
      radius: 48
      anchors.horizontalCenter: parent.horizontalCenter
      color: "#e95420"

      Text {
        anchors.centerIn: parent
        text: (root.currentUser || "?").charAt(0).toUpperCase()
        color: "#ffffff"
        font.family: "Ubuntu"
        font.pixelSize: 44
      }
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      text: root.currentUser
      color: "#ffffff"
      font.family: "Ubuntu"
      font.pixelSize: 22
    }

    Rectangle {
      width: 300
      height: 44
      radius: 22
      anchors.horizontalCenter: parent.horizontalCenter
      color: Qt.rgba(1, 1, 1, 0.14)
      border.width: 2
      border.color: root.loginFailed ? "#ff6b5a" : (password.activeFocus ? "#e95420" : Qt.rgba(1, 1, 1, 0.25))

      TextInput {
        id: password
        anchors.left: parent.left
        anchors.right: go.left
        anchors.verticalCenter: parent.verticalCenter
        anchors.leftMargin: 18
        echoMode: TextInput.Password
        passwordCharacter: "•"
        font.family: "Ubuntu"
        font.pixelSize: 18
        color: "#ffffff"
        focus: true
        onTextChanged: root.loginFailed = false

        Keys.onPressed: {
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.doLogin()
            event.accepted = true
          } else if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) {
            root.cycle(event.key === Qt.Key_Down ? 1 : -1)
            event.accepted = true
          }
        }
      }

      Text {
        anchors.left: parent.left
        anchors.leftMargin: 18
        anchors.verticalCenter: parent.verticalCenter
        visible: password.text.length === 0
        text: "Password"
        color: "#ffffff"
        opacity: 0.55
        font.family: "Ubuntu"
        font.pixelSize: 18
      }

      Rectangle {
        id: go
        width: 34
        height: 34
        radius: 17
        anchors.right: parent.right
        anchors.rightMargin: 5
        anchors.verticalCenter: parent.verticalCenter
        color: "#e95420"

        Text {
          anchors.centerIn: parent
          text: "→"
          color: "#ffffff"
          font.pixelSize: 20
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: root.doLogin()
        }
      }
    }

    Text {
      anchors.horizontalCenter: parent.horizontalCenter
      visible: root.loginFailed
      text: "Sorry, that didn't work. Please try again."
      color: "#ff9b8f"
      font.family: "Ubuntu"
      font.pixelSize: 14
    }
  }

  Text {
    id: session
    anchors.bottom: parent.bottom
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottomMargin: 28
    visible: root.choices.length > 1
    text: "▴  " + root.label(root.sessionIndex) + "  ▾"
    color: sessionMouse.containsMouse ? "#ffffff" : "#d9c2d1"
    font.family: "Ubuntu"
    font.pixelSize: 16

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

  Component.onCompleted: password.forceActiveFocus()
}
