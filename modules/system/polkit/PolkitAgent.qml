import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Services.Polkit
import Quickshell.Wayland
import "../../../Island"

// The polkit agent: when an app asks for admin rights, a password card in the
// middle of a dimmed screen, with what is asking shown above it. A wrong
// password flashes red and shakes the card; Escape cancels.
Item {
  id: root

  readonly property string fontFamily: Quickshell.env("MORPHER_MENU_FONT") || IslandStyle.panelFont
  readonly property color accent: ThemeColors.polkitAccent
  readonly property color background: ThemeColors.polkitBackground
  readonly property color foreground: ThemeColors.polkitText
  readonly property color errorColor: ThemeColors.polkitTextError
  readonly property var ring: wrong ? ThemeColors.polkitBorderError : ThemeColors.polkitBorder
  readonly property int radius: IslandStyle.windowRadius
  readonly property int padding: IslandStyle.panelSpacing.panelPadding
  readonly property int fieldHeight: Math.max(IslandStyle.space(42), IslandStyle.spacing("control-height", 28))

  property bool closing: false        // kept on screen for the close animation
  property bool submitted: false
  property bool wrong: false          // the red flash after a failed attempt
  property string message: ""
  property bool responseRequired: false
  property bool responseVisible: false
  property int shakeOffset: 0

  readonly property bool shown: agent.isActive || closing
  readonly property int cardHeight: panel.height > 0 ? Math.min(fieldHeight + padding * 2, panel.height - IslandStyle.screenGap * 2) : fieldHeight + padding * 2
  readonly property int cardWidth: Math.min(IslandStyle.space(312), Math.max(IslandStyle.space(260), panel.width - IslandStyle.screenGap * 2))

  // "Authentication is needed to run `x` as ..." -> "Authorize running 'x'"
  function label(text) {
    text = String(text || "")
    if (!text) return "Authentication is needed..."
    const m = text.match(/^Authentication is (?:needed|required) to run [`']([^`']+)[`'] as /i)
    return m ? "Authorize running '" + m[1] + "'" : text
  }

  function reset() {
    message = ""
    responseRequired = false
    responseVisible = false
    wrong = false
    submitted = false
    field.text = ""
  }

  function sync() {
    const flow = agent.flow
    if (!flow) return
    message = String(flow.message || "")
    responseRequired = !!flow.isResponseRequired
    responseVisible = !!flow.responseVisible
    if (responseRequired) submitted = false
  }

  function begin() {
    closeTimer.stop()
    closing = false
    submitted = false
    field.text = ""
    sync()
    Qt.callLater(refocus)
  }

  function refocus() {
    if (shown) field.forceActiveFocus()
  }

  function submit() {
    const flow = agent.flow
    if (!flow || !flow.isResponseRequired) return
    submitted = true
    wrong = false
    flow.submit(field.text)
    field.text = ""
    keys.forceActiveFocus()
  }

  function cancel() {
    const flow = agent.flow
    field.text = ""
    submitted = false
    close()
    if (flow) flow.cancelAuthenticationRequest()
  }

  function close() {
    closing = true
    closeTimer.restart()
  }

  function failed() {
    submitted = false
    wrong = true
    field.text = ""
    wrongTimer.restart()
    shake.restart()
    Qt.callLater(refocus)
  }

  Timer { id: closeTimer; interval: 300; onTriggered: { root.closing = false; root.reset() } }
  Timer { id: wrongTimer; interval: 1200; onTriggered: root.wrong = false }

  SequentialAnimation {
    id: shake
    NumberAnimation { target: root; property: "shakeOffset"; to: -8; duration: 35; easing.type: Easing.OutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 8; duration: 50; easing.type: Easing.InOutQuad }
    NumberAnimation { target: root; property: "shakeOffset"; to: 0; duration: 55; easing.type: Easing.OutQuad }
  }

  PolkitAgent {
    id: agent
    path: "/org/morpher/PolkitAgent"
    onAuthenticationRequestStarted: root.begin()
    onIsActiveChanged: {
      if (isActive) root.sync()
      else if (!root.closing) root.reset()
    }
    onIsRegisteredChanged: {
      if (isRegistered) console.log("morpher polkit agent registered")
      else console.warn("morpher polkit agent is not registered; another agent may be running")
    }
  }

  Connections {
    target: agent.flow
    function onIsResponseRequiredChanged() {
      root.sync()
      if (!agent.flow || !agent.flow.isResponseRequired) field.text = ""
      Qt.callLater(root.refocus)
    }
    function onInputPromptChanged() { root.sync() }
    function onResponseVisibleChanged() { root.sync() }
    function onSupplementaryMessageChanged() { root.sync() }
    function onFailedChanged() { root.sync() }
    function onAuthenticationFailed() { root.sync(); root.failed() }
    function onAuthenticationSucceeded() { root.close() }
    function onAuthenticationRequestCancelled() { root.close() }
  }

  PanelWindow {
    id: panel
    visible: root.shown
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "morpher-polkit"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    Rectangle { anchors.fill: parent; color: ThemeColors.polkitScrim }
    MouseArea { anchors.fill: parent; onClicked: root.refocus() }

    Rectangle {
      id: card
      readonly property int inset: (root.ring.width || 0) + root.padding
      width: root.cardWidth
      height: root.cardHeight
      radius: root.radius
      anchors.centerIn: parent
      anchors.horizontalCenterOffset: root.shakeOffset
      color: root.background

      GradientRing {
        anchors.fill: parent
        colors: root.ring.colors
        angle: root.ring.angle
        borderWidth: root.ring.width
        radius: card.radius
      }

      MouseArea { anchors.fill: parent; onClicked: root.refocus() }

      // holds the keys while the field is read-only (checking, wrong)
      Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.priority: Keys.BeforeItem
        Keys.onPressed: event => {
          if (event.key === Qt.Key_Escape) {
            root.cancel()
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            if (root.responseRequired) root.submit()
            event.accepted = true
          }
        }
      }

      Row {
        anchors.fill: parent
        anchors.margins: card.inset
        spacing: IslandStyle.space(14)

        Text {
          text: ""
          color: root.wrong ? root.errorColor : root.accent
          font.family: root.fontFamily
          font.pixelSize: IslandStyle.panelText.iconLarge
          width: IslandStyle.space(26)
          height: root.fieldHeight
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }

        Item {
          width: parent.width - IslandStyle.space(40)
          height: root.fieldHeight

          TextInput {
            id: field
            anchors.fill: parent
            verticalAlignment: TextInput.AlignVCenter
            activeFocusOnPress: true
            clip: true
            selectionColor: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45)
            selectedTextColor: root.foreground
            font.family: root.fontFamily
            font.pixelSize: IslandStyle.panelText.iconLarge
            echoMode: root.responseVisible ? TextInput.Normal : TextInput.Password
            passwordCharacter: "•"
            color: root.wrong ? root.errorColor : root.foreground
            cursorVisible: activeFocus && !root.submitted && !root.wrong
            readOnly: root.submitted || root.wrong
            enabled: root.shown
            onAccepted: root.submit()
            Keys.onPressed: event => {
              if (event.key === Qt.Key_Escape) {
                root.cancel()
                event.accepted = true
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: field.text.length === 0
            text: root.wrong ? "Wrong" : (root.submitted ? "Checking..." : "Enter password")
            color: root.wrong ? root.errorColor : root.foreground
            opacity: root.wrong ? 1 : 0.36
            font.family: root.fontFamily
            font.pixelSize: IslandStyle.panelText.iconLarge
            elide: Text.ElideRight
          }

          // a caret for the empty field (TextInput draws none before text)
          Rectangle {
            width: Math.max(1, IslandStyle.space(2))
            height: IslandStyle.space(24)
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            color: root.wrong ? root.errorColor : root.foreground
            visible: field.activeFocus && field.text.length === 0 && !root.submitted && !root.wrong
          }

          MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onClicked: field.forceActiveFocus()
          }
        }
      }
    }

    // what is asking
    Rectangle {
      width: Math.min(reason.implicitWidth + IslandStyle.space(24), panel.width - IslandStyle.screenGap * 2)
      height: IslandStyle.space(28)
      anchors.horizontalCenter: card.horizontalCenter
      anchors.bottom: card.top
      anchors.bottomMargin: IslandStyle.space(10)
      radius: root.radius
      color: root.background

      Text {
        id: reason
        textFormat: Text.PlainText
        anchors.fill: parent
        anchors.leftMargin: IslandStyle.space(12)
        anchors.rightMargin: IslandStyle.space(12)
        text: root.label(root.message)
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: IslandStyle.panelText.bodySmall
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideMiddle
      }
    }
  }
}
