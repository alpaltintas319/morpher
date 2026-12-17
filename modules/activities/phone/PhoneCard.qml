import QtQuick 6.11
import "../../../Island"

// The phone, then (only when they apply) the call with its buttons, one row
// per missed call, and the actions: Ring, Send clipboard, Send file. Files
// from the phone go to the shelf, not here.
Card {
  id: root
  required property PhoneData phone

  readonly property int headHeight: 40
  readonly property int rowHeight: 44
  readonly property bool hasCall: root.phone.callState !== ""
  contentHeight: root.headHeight + (root.hasCall ? root.rowHeight : 0) + root.phone.missed.length * root.rowHeight + root.rowHeight

  readonly property string status: {
    const p = root.phone
    if (!p.connected) return "Not connected"
    const parts = []
    if (p.charge >= 0) parts.push(p.charge + "%" + (p.chargeIsOld ? " · last known" : p.charging ? " · charging" : ""))
    if (p.network !== "") parts.push(p.network)
    return parts.join(" · ") || "Connected"
  }

  component Chip: Rectangle {
    id: chip
    property string label
    property string icon: ""
    property color fill: Qt.rgba(1, 1, 1, 0.08)
    property color ink: IslandStyle.text
    signal clicked()
    width: chipContent.implicitWidth + 22
    height: 26
    radius: IslandStyle.radiusRow
    color: chipMouse.containsMouse ? Qt.lighter(chip.fill, chip.fill.a < 0.5 ? 2 : 1.15) : chip.fill
    Behavior on color { ColorAnimation { duration: 120 } }
    Row {
      id: chipContent
      anchors.centerIn: parent
      spacing: 5
      Text {
        visible: chip.icon !== ""
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: chip.icon
        color: chip.ink
        font { family: IslandStyle.iconFont; pixelSize: IslandStyle.sizeNormal }
      }
      Text {
        visible: chip.label !== ""
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: chip.label
        color: chip.ink
        font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail; weight: Font.DemiBold }
      }
    }
    MouseArea { id: chipMouse; anchors.fill: parent; hoverEnabled: true; onClicked: chip.clicked() }
  }

  component Line: Item {
    id: line
    property string icon
    property color tint: "#cfd2de"
    property bool glow: false
    property string title
    property string detail
    default property alias chips: chipRow.data
    width: parent.width
    height: root.rowHeight
    Item {
      id: iconBox
      width: 26
      height: 26
      anchors.verticalCenter: parent.verticalCenter
      Glow { anchors.fill: iconText; target: iconText; visible: line.glow; color: line.tint; strength: root.panel.glowStrength }
      Text {
        id: iconText
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: line.icon
        color: line.tint
        font { family: IslandStyle.iconFont; pixelSize: 19 }
      }
    }
    Column {
      anchors { left: iconBox.right; leftMargin: 12; right: chipRow.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
      spacing: 2
      Text {
        width: parent.width
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: line.title
        color: IslandStyle.text
        font { family: IslandStyle.font; pixelSize: IslandStyle.sizeCardTitle; weight: Font.DemiBold }
      }
      Text {
        width: parent.width
        visible: line.detail !== ""
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: line.detail
        color: IslandStyle.cardDetail
        font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail; features: ({ "tnum": 1 }) }
      }
    }
    Row {
      id: chipRow
      anchors { right: parent.right; verticalCenter: parent.verticalCenter }
      spacing: 6
    }
  }

  Column {
    width: parent.width

    Line {
      height: root.headHeight
      icon: "\u{f011c}"                    // cellphone
      tint: root.tint
      glow: root.phone.connected
      title: root.phone.name || "Phone"
      detail: root.status
    }

    Line {
      visible: root.hasCall
      icon: "\u{f03f2}"                    // phone
      tint: root.phone.callTint
      glow: true
      title: root.phone.callName || root.phone.callNumber || "Unknown caller"
      detail: root.phone.callState === "ringing" ? "Ringing"
        : "On call · " + root.panel.fmtClock(root.phone.callSince > 0 ? root.panel.nowSec - root.phone.callSince : 0)
      Chip {
        visible: root.phone.callState === "ringing"
        icon: "\u{f03f5}"; label: "Decline"; fill: root.phone.missedTint; ink: IslandStyle.background
        onClicked: root.phone.callAction("decline")
      }
      Chip {
        visible: root.phone.callState === "ringing"
        icon: "\u{f03f2}"; label: "Answer"; fill: root.phone.callTint; ink: IslandStyle.background
        onClicked: root.phone.callAction("answer")
      }
      Chip {
        visible: root.phone.callState === "talking"
        icon: "\u{f03f5}"; label: "Hang up"; fill: root.phone.missedTint; ink: IslandStyle.background
        onClicked: root.phone.callAction("hangup")
      }
    }

    Repeater {
      model: root.phone.missed
      delegate: Line {
        required property var modelData
        icon: "\u{f03fa}"                  // phone-missed
        tint: root.phone.missedTint
        glow: true
        title: "Missed call · " + (modelData.name || modelData.number || "Unknown")
        detail: Qt.formatDateTime(new Date(modelData.at * 1000), "hh:mm") + (modelData.name && modelData.number ? " · " + modelData.number : "")
      }
    }

    Item {
      width: parent.width
      height: root.rowHeight
      Row {
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6
        Chip { icon: "\u{f009e}"; label: "Ring"; onClicked: root.phone.command("ring") }
        Chip { icon: "\u{f014c}"; label: "Send clipboard"; onClicked: root.phone.command("clipboard") }
        Chip { icon: "\u{f048a}"; label: "Send file"; onClicked: root.phone.command("file") }
      }
    }
  }
}
