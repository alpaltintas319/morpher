import QtQuick 6.11
import QtQuick.Effects
import "../../../Island"
import "../../../core/brain/util"

// What the lock shows: the blurred wallpaper (a video's still frame) and one
// password field in the middle. Lock.qml owns the state; this only draws it.
Item {
  id: root

  property string backgroundPath: ""
  property string videoPosterPath: ""
  property int backgroundVersion: 0
  property bool authenticatingPassword: false
  property string failureMessage: ""
  property int failedAttempts: 0
  property bool inputEnabled: true
  property bool loadBackground: true
  property string passwordText: ""
  property bool syncing: false

  readonly property int fieldWidth: 381
  readonly property int fieldHeight: 67
  readonly property int fieldFontSize: Math.round(IslandStyle.panelText.heading * 1.125)
  readonly property int dotFontSize: Math.round(IslandStyle.panelText.heading * 1.33)
  readonly property int dotSpacing: Math.round(IslandStyle.panelText.heading * 0.19)
  // long passwords shrink the dots instead of clipping, so every key shows
  readonly property real dotScale: dotMetrics.advanceWidth > 0 ? Math.min(1, (input.width - 4) / dotMetrics.advanceWidth) : 1
  readonly property bool failed: failureMessage.length > 0
  readonly property var ring: failed ? ThemeColors.lockBorderError : ThemeColors.lockBorderActive
  readonly property bool video: Util.isVideoPath(backgroundPath)

  signal submitPassword(string password)
  signal passwordTextEdited(string password)
  signal clearFailureRequested()
  signal wakeRequested()

  function focusInput() { input.forceActiveFocus() }

  function syncText() {
    if (input.text === passwordText) return
    syncing = true
    input.text = passwordText
    syncing = false
  }

  // A VT switch (NVIDIA forces one around every suspend) takes the keyboard
  // and Qt drops the field's focus; nothing hands it back, so take it here.
  function refocus() {
    if (inputEnabled && input.enabled && !input.activeFocus) focusInput()
  }

  onPasswordTextChanged: syncText()
  onInputEnabledChanged: if (inputEnabled) Qt.callLater(focusInput)
  Window.onActiveFocusItemChanged: Qt.callLater(refocus)
  Component.onCompleted: {
    syncText()
    if (inputEnabled) Qt.callLater(focusInput)
  }

  TextMetrics {
    id: dotMetrics
    font.family: IslandStyle.panelFont
    font.pixelSize: root.dotFontSize
    font.letterSpacing: root.dotSpacing
    text: "●".repeat(input.text.length)
  }

  Rectangle {
    anchors.fill: parent
    color: ThemeColors.background

    // decoded once, at the lock's own size (the size Lock.qml pre-decodes)
    WallpaperImage {
      id: wallpaper
      objectName: "lockWallpaper"
      anchors.fill: parent
      path: root.loadBackground ? (root.video ? root.videoPosterPath : root.backgroundPath) : ""
      version: root.backgroundVersion
      cached: true
      constrainDecode: true
      decodeSize: Qt.size(width, height)
    }

    MultiEffect {
      anchors.fill: wallpaper
      source: wallpaper
      autoPaddingEnabled: false
      blurEnabled: root.loadBackground && wallpaper.ready
      blur: 1.0
      blurMax: 128
      blurMultiplier: 1.25
      contrast: -0.08
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onClicked: { root.wakeRequested(); root.focusInput() }
      onPositionChanged: root.wakeRequested()
    }

    Rectangle {
      id: field
      readonly property real border: root.ring.width || 0
      width: root.fieldWidth
      height: root.fieldHeight
      anchors.centerIn: parent
      color: ThemeColors.lockBackground
      radius: IslandStyle.windowRadius
      clip: true

      TextInput {
        id: input
        anchors.fill: parent
        anchors.margins: field.border
        anchors.leftMargin: field.border + 18
        anchors.rightMargin: field.border + 18
        verticalAlignment: TextInput.AlignVCenter
        horizontalAlignment: TextInput.AlignHCenter
        activeFocusOnPress: true
        clip: true
        enabled: root.inputEnabled && !root.authenticatingPassword
        readOnly: root.authenticatingPassword
        echoMode: TextInput.Password
        passwordCharacter: "●"
        passwordMaskDelay: 0
        color: ThemeColors.lockText
        selectionColor: ThemeColors.lockSelection
        selectedTextColor: ThemeColors.lockText
        font.family: IslandStyle.panelFont
        font.pixelSize: text.length > 0 ? Math.max(1, Math.floor(root.dotFontSize * root.dotScale)) : root.fieldFontSize
        font.letterSpacing: text.length > 0 ? root.dotSpacing * root.dotScale : 0
        cursorVisible: activeFocus && root.inputEnabled && !root.authenticatingPassword && !root.failed && text.length > 0
        cursorDelegate: Rectangle { width: 2; color: ThemeColors.lockText; visible: input.cursorVisible }

        onTextChanged: {
          if (!root.syncing) root.passwordTextEdited(text)
          if (text.length > 0) {
            root.wakeRequested()
            if (root.failed) root.clearFailureRequested()
          }
        }

        onAccepted: {
          const submitted = root.passwordText
          root.passwordTextEdited("")
          if (submitted.length > 0) root.submitPassword(submitted)
        }

        Keys.onPressed: function(event) {
          root.wakeRequested()
          // A blanked display can stall the compositor while it modesets, so
          // the wake key's release comes late and repeat floods the field.
          // Only Backspace/Delete may repeat.
          if (event.isAutoRepeat && event.key !== Qt.Key_Backspace && event.key !== Qt.Key_Delete) {
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Escape || (event.modifiers & Qt.ControlModifier && event.key === Qt.Key_U)) {
            root.passwordTextEdited("")
            event.accepted = true
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        anchors.fill: input
        visible: input.text.length === 0
        text: root.authenticatingPassword ? "Checking…" : (root.failed ? root.failureMessage : "Enter Password")
        color: root.authenticatingPassword ? ThemeColors.lockText : (root.failed ? ThemeColors.lockTextError : ThemeColors.lockPlaceholder)
        font.family: IslandStyle.panelFont
        font.pixelSize: root.fieldFontSize
        font.italic: !root.authenticatingPassword && root.failed
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
      }

      GradientRing {
        anchors.fill: parent
        colors: root.ring.colors
        angle: root.ring.angle
        borderWidth: root.ring.width
        radius: field.radius
      }
    }
  }
}
