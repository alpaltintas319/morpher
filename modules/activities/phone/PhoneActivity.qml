import QtQuick 6.11
import "../../../Island"

// The phone in the strip: its battery while idle, the caller while it rings,
// the call time while talking, "Missed" after a missed call, a breathing
// orange warning when its battery is low.
Activity {
  id: root
  required property PhoneData phone
  activityId: "phone"

  // keeps its look while sliding out; catches up on a change that came
  // during the slide (talking -> idle -> talking within 2 s once kept the
  // idle look for a whole call)
  property string mode: "idle"
  readonly property string liveMode: root.phone.mode
  onLiveModeChanged: if (!root.slot.leaving) root.mode = root.liveMode
  readonly property bool sliding: root.slot.leaving
  onSlidingChanged: if (!root.sliding) root.mode = root.liveMode
  Component.onCompleted: root.mode = root.liveMode

  readonly property bool inCall: root.mode === "ringing" || root.mode === "call"
  tint: root.mode === "low" ? IslandStyle.warning : root.inCall ? root.phone.callTint
    : root.mode === "missed" ? root.phone.missedTint : root.panel.glowColor
  readonly property bool breathing: root.mode === "low" || root.mode === "ringing"
  readonly property string value: {
    const p = root.phone
    if (root.mode === "ringing") return p.callName || p.callNumber || "Calling"
    if (root.mode === "call") return root.panel.fmtClock(p.callSince > 0 ? root.panel.nowSec - p.callSince : 0)
    if (root.mode === "missed") return "Missed"
    return p.charge >= 0 ? p.charge + "%" : ""
  }

  Breath { id: breath; low: 0.35; running: root.visible && root.breathing }

  Glow { anchors.fill: icon; target: icon; visible: root.mode !== "idle"; color: root.tint; strength: breath.value }
  Text {
    id: icon
    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
    textFormat: Text.PlainText
    text: root.inCall ? "\u{f03f2}" : root.mode === "missed" ? "\u{f03fa}" : "\u{f011c}"   // phone, phone-missed, cellphone
    color: root.tint
    font { family: IslandStyle.iconFont; pixelSize: 17 }
  }
  Text {
    anchors { left: icon.right; leftMargin: 8; right: parent.right; verticalCenter: parent.verticalCenter }
    horizontalAlignment: Text.AlignRight
    elide: Text.ElideRight
    textFormat: Text.PlainText
    text: root.value
    color: root.mode === "idle" ? Qt.rgba(1, 1, 1, 0.55) : root.mode === "low" || root.mode === "missed" ? root.tint : IslandStyle.text
    opacity: root.breathing ? 0.55 + 0.45 * breath.value : 1
    font {
      family: IslandStyle.font
      pixelSize: IslandStyle.sizeNormal
      weight: root.mode === "idle" ? Font.Medium : Font.DemiBold
      features: ({ "tnum": 1 })
    }
  }
}
