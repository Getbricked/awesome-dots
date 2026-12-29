import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

Rectangle {
    id: root

    width: 1920
    height: 1080

    property string accent: "#87ceeb"
    property string textMain: "#cdd6f4"
    property string textMuted: "#a6adc8"
    property string errorColor: "#f38ba8"
    property string fieldBase: "#313244"
    property date now: new Date()
    property bool loggingIn: false
    property string errorText: ""
    property int sessionIndex: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : (sessionModel.count > 0 ? 0 : -1)

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: root.now = new Date()
    }

    Image {
        id: background
        anchors.fill: parent
        source: config.background
        fillMode: Image.PreserveAspectCrop
        asynchronous: false
        cache: true
    }

    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0.059, 0.063, 0.098, 0.55) }
            GradientStop { position: 0.35; color: Qt.rgba(0.059, 0.063, 0.098, 0.05) }
            GradientStop { position: 0.70; color: Qt.rgba(0.059, 0.063, 0.098, 0.15) }
            GradientStop { position: 1.0; color: Qt.rgba(0.059, 0.063, 0.098, 0.78) }
        }
    }

    Column {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Math.round(root.height * 0.075)
        spacing: Math.round(root.height * 0.006)

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(root.now, "HH:mm")
            color: root.textMain
            font.family: "JetBrains Mono"
            font.pixelSize: Math.round(root.height * 0.072)
            font.weight: Font.Light
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Qt.formatDateTime(root.now, "dddd, d MMMM yyyy")
            color: root.textMuted
            font.family: "JetBrains Mono"
            font.pixelSize: Math.round(root.height * 0.022)
            font.weight: Font.Normal
        }
    }

    Rectangle {
        id: loginCard
        width: Math.min(root.width * 0.38, 520)
        height: form.implicitHeight + 44
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Math.round(root.height * 0.06)
        radius: 14
        color: Qt.rgba(0.118, 0.118, 0.180, 0.80)
        border.width: 1
        border.color: Qt.rgba(0.529, 0.808, 0.922, 0.55)

        ColumnLayout {
            id: form
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 22
            spacing: 14

            TextField {
                id: userField
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                text: userModel.lastUser || ""
                placeholderText: "Username"
                color: root.textMain
                placeholderTextColor: root.textMuted
                selectionColor: root.accent
                selectedTextColor: "#11111b"
                font.family: "JetBrains Mono"
                font.pixelSize: 15
                selectByMouse: true
                leftPadding: 16
                rightPadding: 16
                background: Rectangle {
                    radius: 9
                    color: root.fieldBase
                    opacity: userField.activeFocus ? 0.95 : 0.72
                    border.width: 1
                    border.color: userField.activeFocus ? root.accent : Qt.rgba(0.42, 0.44, 0.53, 0.5)
                }
                onAccepted: passField.forceActiveFocus()
                onActiveFocusChanged: if (activeFocus) selectAll()
            }

            TextField {
                id: passField
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                echoMode: TextInput.Password
                placeholderText: "Password"
                color: root.textMain
                placeholderTextColor: root.textMuted
                selectionColor: root.accent
                selectedTextColor: "#11111b"
                font.family: "JetBrains Mono"
                font.pixelSize: 15
                selectByMouse: true
                leftPadding: 16
                rightPadding: 16
                background: Rectangle {
                    radius: 9
                    color: root.fieldBase
                    opacity: passField.activeFocus ? 0.95 : 0.72
                    border.width: 1
                    border.color: passField.activeFocus ? root.accent : Qt.rgba(0.42, 0.44, 0.53, 0.5)
                }
                onAccepted: root.doLogin()
                onTextChanged: if (root.errorText !== "") root.errorText = ""
            }

            Button {
                id: loginButton
                Layout.fillWidth: true
                Layout.preferredHeight: 42
                enabled: !root.loggingIn
                hoverEnabled: true
                onClicked: root.doLogin()

                contentItem: Text {
                    text: root.loggingIn ? "Signing in..." : "Sign in"
                    color: "#11111b"
                    font.family: "JetBrains Mono"
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                background: Rectangle {
                    radius: 9
                    color: root.accent
                    opacity: !loginButton.enabled ? 0.5 : (loginButton.hovered ? 1.0 : 0.88)
                }
            }

            Text {
                Layout.fillWidth: true
                visible: root.errorText !== ""
                text: root.errorText
                color: root.errorColor
                font.family: "JetBrains Mono"
                font.pixelSize: 12
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }
        }
    }

    function doLogin() {
        if (root.loggingIn)
            return

        var user = userField.text.trim()
        if (user.length === 0) {
            root.errorText = "Enter your username"
            userField.forceActiveFocus()
            return
        }

        root.errorText = ""
        root.loggingIn = true
        sddm.login(user, passField.text, root.sessionIndex)
    }

    Connections {
        target: sddm

        function onLoginFailed() {
            root.loggingIn = false
            root.errorText = "Incorrect username or password"
            passField.text = ""
            passField.forceActiveFocus()
        }

        function onLoginSucceeded() {
            root.loggingIn = false
            root.errorText = ""
        }

        function onInformationMessage(message) {
            root.loggingIn = false
            root.errorText = message || ""
        }
    }

    Component.onCompleted: {
        if (userField.text.length > 0)
            passField.forceActiveFocus()
        else
            userField.forceActiveFocus()
    }
}
