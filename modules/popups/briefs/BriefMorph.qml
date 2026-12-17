import QtQuick 6.11
import "../../../Island"

// The brief itself, in the 280 / 320 x 36 island:
//   [glowing icon]      label (centred)      [value]
// charge: green charging glyph | Charging | battery %
// bt: device glyph | device name | its battery % (if it has one)
// btoff: grey device glyph, no glow | device name | Disconnected
// wifi: teal signal glyph | SSID | signal %
// updated: accent check | the update's title | packages
// The content stays on the last kind while fading out.
Item {
  id: root
  required property var panel
  required property BriefData briefs
  property bool shown: false

  anchors.fill: parent
  visible: opacity > 0.01
  opacity: root.shown ? 1 : 0
  Behavior on opacity { NumberAnimation { duration: root.shown ? 260 : 120; easing.type: Easing.OutCubic } }
  scale: root.shown ? 1 : IslandStyle.popFrom
  Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.OutBack } }

  property string kind: ""
  property var dev: null
  property var wifi: ({ ssid: "", signal: 0 })
  property string updTitle: ""
  property int updCount: 0
  function sync() {
    const b = root.briefs
    if (b.kind === "") return
    root.kind = b.kind
    root.dev = b.dev
    root.wifi = b.wifi
    if (b.kind === "updated") { root.updTitle = root.panel.briefs.updates.title; root.updCount = root.panel.briefs.updates.done }
  }
  Connections {
    target: root.briefs
    function onKindChanged() { root.sync() }
    function onDevChanged() { root.sync() }
    function onWifiChanged() { root.sync() }
  }

  readonly property bool isCharge: root.kind === "charge"
  readonly property bool isOff: root.kind === "btoff"
  readonly property bool isWifi: root.kind === "wifi"
  readonly property bool isUpdate: root.kind === "updated"
  readonly property real pct: root.panel.briefs.battery ? root.panel.briefs.battery.percent : 0
  readonly property var wifiIcons: ["\u{f092f}", "\u{f091f}", "\u{f0922}", "\u{f0925}", "\u{f0928}"]
  readonly property var chargingIcons: ["\u{f089c}", "\u{f0086}", "\u{f0087}", "\u{f0088}", "\u{f089d}", "\u{f0089}", "\u{f089e}", "\u{f008a}", "\u{f008b}", "\u{f0085}"]
  // signal colours are fixed; only the update check follows the theme
  readonly property color tint: root.isUpdate ? root.panel.glowColor : root.isCharge ? IslandStyle.good
    : root.isWifi ? IslandStyle.wifi : root.isOff ? "#666" : IslandStyle.bluetooth
  readonly property bool hasValue: root.isUpdate || root.isCharge || root.isOff || root.isWifi || (!!root.dev && !!root.dev.batteryAvailable)
  readonly property string valueText: root.isUpdate ? String(root.updCount) : root.isOff ? "Disconnected"
    : root.isWifi ? Math.round(root.wifi.signal) + "%" : root.isCharge ? Math.round(root.pct) + "%"
    : root.hasValue ? Math.round(root.dev.battery * 100) + "%" : ""
  readonly property string label: root.isUpdate ? root.updTitle : root.isCharge ? "Charging" : root.isWifi ? (root.wifi.ssid || "Wi-Fi")
    : root.dev ? (root.dev.name || root.dev.deviceName || "Bluetooth device") : ""

  readonly property real pad: 12 + 16      // the concave ears + padding, like the OSD

  Item {
    id: iconBox
    x: root.pad
    anchors.verticalCenter: parent.verticalCenter
    width: 20
    height: 22
    Glow { target: glyph; anchors.fill: glyph; color: root.tint; strength: root.isOff ? 0 : root.panel.glowStrength }
    Text {
      id: glyph
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: root.isUpdate ? "\u{f012c}" : root.isCharge ? root.chargingIcons[Math.max(0, Math.min(9, Math.floor(root.pct / 10)))]
        : root.isWifi ? root.wifiIcons[Math.max(0, Math.min(4, Math.floor(root.wifi.signal / 20)))]
        : root.briefs.btGlyph(root.dev ? root.dev.icon : "")
      color: root.tint
      font { family: IslandStyle.iconFont; pixelSize: 17 }
    }
  }

  Text {
    id: valueBox
    anchors { right: parent.right; rightMargin: root.pad; verticalCenter: parent.verticalCenter }
    width: Math.max(36, implicitWidth)
    horizontalAlignment: Text.AlignRight
    visible: root.hasValue
    textFormat: Text.PlainText
    text: root.valueText
    color: root.isOff ? "#888" : "white"
    opacity: root.isOff ? 1 : 0.75
    font { family: IslandStyle.font; weight: Font.DemiBold; pixelSize: IslandStyle.sizeNormal; features: { "tnum": 1 } }
  }

  // centred between icon and value (takes the value's room without one)
  Text {
    anchors.left: iconBox.right
    anchors.leftMargin: 12
    anchors.right: root.hasValue ? valueBox.left : parent.right
    anchors.rightMargin: root.hasValue ? 12 : root.pad
    anchors.verticalCenter: parent.verticalCenter
    horizontalAlignment: Text.AlignHCenter
    elide: Text.ElideRight
    textFormat: Text.PlainText
    text: root.label
    color: root.isOff ? "#aaa" : "white"
    font { family: IslandStyle.font; weight: Font.DemiBold; pixelSize: IslandStyle.sizeNormal }
  }
}
