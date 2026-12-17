import QtQuick 6.11
import Quickshell
import "../../../Island"

// New reminder, typed into the island itself: first the minutes, then an
// optional message. Enter goes on, Esc clears the text, then closes.
Item {
  id: root
  anchors.fill: parent
  required property var panel
  property bool open: false
  signal close()
  readonly property color tint: IslandStyle.reminder

  property string step: "minutes"       // "minutes", then "message"
  property string minutes: ""
  property string typed: ""
  readonly property bool askingMinutes: root.step === "minutes"
  // the island's width: the line plus the side ears, kept between 220 and 520
  readonly property real wantedWidth: Math.max(220, Math.min(520, line.implicitWidth + 28 + 2 * IslandStyle.topRadius))

  onOpenChanged: if (root.open) { root.step = "minutes"; root.minutes = ""; root.typed = "" }

  function enter() {
    if (root.askingMinutes) {
      const value = root.typed.trim()
      if (!value) { root.close(); return }
      if (!/^[0-9]+$/.test(value) || Number(value) <= 0) {
        Quickshell.execDetached(["morpher-notification-send", "Invalid reminder", "Enter the number of minutes"])
        return
      }
      root.minutes = value
      root.step = "message"
      root.typed = ""
      return
    }
    const command = ["morpher-reminder", root.minutes]
    if (root.typed.length > 0) command.push(root.typed)
    root.close()
    Quickshell.execDetached(command)
  }
  function clearOrClose() {
    if (root.typed !== "") root.typed = ""
    else root.close()
  }
  // true when the key was used here
  function typeKey(event) {
    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { root.enter(); return true }
    if (event.key === Qt.Key_Backspace) {
      root.typed = (event.modifiers & Qt.ControlModifier) ? "" : root.typed.slice(0, -1)
      return true
    }
    const ch = event.text
    if (ch && ch.length === 1 && ch.charCodeAt(0) >= 32 && ch.charCodeAt(0) !== 127) {
      if (!root.askingMinutes || /[0-9]/.test(ch)) root.typed += ch   // minutes: digits only
      return true
    }
    return false
  }

  Item {
    anchors.fill: parent
    clip: true
    opacity: root.open ? 1 : 0
    visible: opacity > 0
    Behavior on opacity { NumberAnimation { duration: root.open ? 220 : 90; easing.type: Easing.OutCubic } }

    Row {
      id: line
      anchors.centerIn: parent
      spacing: 10
      Item {
        width: icon.implicitWidth
        height: IslandStyle.idleHeight
        Glow { anchors.fill: icon; target: icon; color: root.tint; strength: 0.8 }
        Text {
          id: icon
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.askingMinutes ? "󰔛" : "󰍩"
          color: Qt.lighter(root.tint, 1.1)
          font { family: IslandStyle.iconFont; pixelSize: IslandStyle.sizeTitle }
        }
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.askingMinutes ? "Remind in" : "In " + root.minutes + " min"
        color: IslandStyle.textFaint
        font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal }
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, 340)
        textFormat: Text.PlainText
        elide: Text.ElideLeft
        text: root.typed !== "" ? root.typed + (root.askingMinutes ? " min" : "")
          : root.askingMinutes ? "minutes" : "message"
        color: root.typed !== "" ? IslandStyle.text : IslandStyle.textDetail
        font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: root.typed !== "" ? Font.DemiBold : Font.Medium }
      }
      Row {   // step dots
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5
        Repeater {
          model: 2
          Rectangle {
            required property int index
            width: 5
            height: 5
            radius: 2.5
            color: IslandStyle.text
            opacity: (index === 0) === root.askingMinutes ? 1 : 0.25
          }
        }
      }
    }
  }
}
