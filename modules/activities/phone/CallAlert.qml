import QtQuick 6.11
import "../../../Island"

// Incoming call, over everything: the caller's initial, name and number, a
// red decline and a green answer icon. Esc or a click on the empty part
// hides it; the call goes on in the phone activity.
// Not a Card: its sides differ (18 px left, 14 px right).
Item {
  id: root
  required property var panel
  required property PhoneData phone
  readonly property int wantedWidth: IslandStyle.cardWidth
  readonly property int wantedHeight: 84
  readonly property bool open: root.phone.alerting

  anchors.fill: parent
  opacity: root.open ? 1 : 0
  visible: opacity > 0.01
  Behavior on opacity { IslandFade { shown: root.open } }

  readonly property string caller: root.phone.callName || root.phone.callNumber || "Incoming call"
  readonly property string initial: {
    const name = (root.phone.callName || "").trim()
    return name.length > 0 ? name.charAt(0).toUpperCase() : "#"
  }

  Item {
    x: IslandStyle.topRadius + 18
    width: root.width - 2 * (IslandStyle.topRadius + 14)
    height: root.wantedHeight
    scale: root.open ? 1 : IslandStyle.popFrom
    Behavior on scale { IslandPop {} }

    Rectangle {
      id: avatar
      width: 46
      height: 46
      radius: 23
      anchors.verticalCenter: parent.verticalCenter
      color: root.phone.callTint
      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.initial
        color: IslandStyle.background
        font { family: IslandStyle.font; pixelSize: 18; weight: Font.DemiBold }
      }
    }

    Column {
      anchors { left: avatar.right; leftMargin: 14; right: decline.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
      spacing: 2
      Text {
        width: parent.width
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: root.caller
        color: IslandStyle.text
        font { family: IslandStyle.font; pixelSize: 15; weight: Font.DemiBold }
      }
      Text {
        width: parent.width
        visible: root.phone.callName !== "" && root.phone.callNumber !== ""
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: root.phone.callNumber
        color: IslandStyle.cardDetail
        font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail; features: ({ "tnum": 1 }) }
      }
    }

    component CallButton: Item {
      id: button
      property string icon
      property color tint
      property string action
      width: 44
      height: 44
      anchors.verticalCenter: parent.verticalCenter
      Glow { anchors.fill: buttonIcon; target: buttonIcon; color: button.tint; strength: buttonMouse.containsMouse ? 1.4 : 1 }
      Text {
        id: buttonIcon
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: button.icon
        color: button.tint
        font { family: IslandStyle.iconFont; pixelSize: IslandStyle.sizeBig }
        scale: buttonMouse.pressed ? 0.9 : buttonMouse.containsMouse ? 1.08 : 1
        Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
      }
      MouseArea { id: buttonMouse; anchors.fill: parent; hoverEnabled: true; onClicked: root.phone.callAction(button.action) }
    }
    CallButton {
      id: decline
      anchors { right: answer.left; rightMargin: 6 }
      icon: "\u{f03f5}"                    // phone-hangup
      tint: root.phone.missedTint
      action: "decline"
    }
    CallButton {
      id: answer
      anchors.right: parent.right
      icon: "\u{f03f2}"                    // phone
      tint: root.phone.callTint
      action: "answer"
    }
  }
}
