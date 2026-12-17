import QtQuick 6.11
import "../../../Island"

// Breathing red dot, then the elapsed time or LIVE.
Activity {
  id: root
  required property RecordingData recording
  activityId: "rec"
  tint: IslandStyle.alert

  Breath { id: breath; low: 0.45; running: root.visible }

  Item {
    width: root.height
    height: root.height
    Glow { anchors.fill: dot; target: dot; color: root.tint; strength: breath.value }
    Rectangle {
      id: dot
      anchors.centerIn: parent
      width: 10
      height: 10
      radius: width / 2
      color: root.tint
      opacity: 0.6 + 0.4 * breath.value
    }
  }

  Text {
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: root.recording.showLive ? "LIVE" : root.panel.fmtClock(root.recording.elapsed)
    color: IslandStyle.text
    font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold; features: ({ "tnum": 1 }) }
  }
}
