import QtQuick 6.11
import "../../../Island"

// Low battery: a breathing orange battery icon and the percent. Stays until
// the charger is plugged in.
Activity {
  id: root
  required property BatteryData battery
  activityId: "battery"
  tint: IslandStyle.warning

  // empty to full, one icon per 10 %
  readonly property var icons: ["\u{f007a}", "\u{f007b}", "\u{f007c}", "\u{f007d}", "\u{f007e}",
    "\u{f007f}", "\u{f0080}", "\u{f0081}", "\u{f0082}", "\u{f0079}"]
  readonly property int level: Math.max(0, Math.min(9, Math.floor(root.battery.percent / 10)))

  Breath { id: breath; low: 0.35; running: root.visible }

  Glow { anchors.fill: icon; target: icon; color: root.tint; strength: breath.value }
  Text {
    id: icon
    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
    textFormat: Text.PlainText
    text: root.icons[root.level]
    color: root.tint
    font { family: IslandStyle.iconFont; pixelSize: 18 }
  }

  Text {
    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
    textFormat: Text.PlainText
    text: Math.round(root.battery.percent) + "%"
    color: root.tint
    opacity: 0.55 + 0.45 * breath.value
    font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold; features: ({ "tnum": 1 }) }
  }
}
