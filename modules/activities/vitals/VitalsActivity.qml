import QtQuick 6.11
import "../../../Island"

// The CPU heartbeat and the temperature.
Activity {
  id: root
  required property VitalsData vitals
  activityId: "vitals"

  Binding { target: root.vitals; property: "activityVisible"; value: root.visible }

  Glow { anchors.fill: heartbeat; target: heartbeat; color: root.vitals.color; strength: 0.7 * root.panel.glowStrength }
  VitalsTrace {
    id: heartbeat
    vitals: root.vitals
    rows: [{ key: "cpu", y: 0, h: root.height }]
    samples: 105                     // 1.75 s of heartbeat
    anchors { left: parent.left; right: temp.left; rightMargin: 8 }
    height: root.height
  }
  Text {
    id: temp
    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
    textFormat: Text.PlainText
    text: Math.round(root.vitals.temp) + "°"
    color: root.vitals.level === "ok" ? IslandStyle.text : root.vitals.color
    font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold; features: ({ "tnum": 1 }) }
  }
}
