import QtQuick 6.11
import "../../../Island"
import "../../../core/brain/bus"

// The OSD in the island (280 x 36, fixed so digits never resize it):
//   [icon] [==== bar ====] [number]      or      [icon] message
// The glow grows with the value and is 0 at 0.
Item {
  id: root
  required property var panel          // for the glow colour
  property bool shown: false
  readonly property real wantedWidth: 280
  readonly property real wantedHeight: 36

  readonly property var osd: MorpherBus.osd
  readonly property bool hasProgress: !!root.osd && root.osd.hasProgress
  readonly property real frac: root.osd && root.osd.maxValue > 0
    ? Math.max(0, Math.min(1, root.osd.value / root.osd.maxValue)) : 0
  // volume sends max 200 with the real percent: show it as is
  readonly property int number: !root.osd ? 0
    : (root.osd.maxValue === 200 ? root.osd.value : Math.round(root.frac * 100))

  visible: root.shown
  opacity: visible ? 1 : 0
  Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
  anchors.centerIn: parent
  width: parent.width
  height: parent.height

  // body spans 12..W-12 (concave ears)
  readonly property real pad: 12 + 16
  readonly property real gap: 12

  // ---- progress OSDs (volume, brightness, ...) ----
  Item {
    anchors.fill: parent
    visible: root.hasProgress

    Text {
      id: icon
      textFormat: Text.PlainText
      x: root.pad
      width: 20
      anchors.verticalCenter: parent.verticalCenter
      horizontalAlignment: Text.AlignHCenter
      text: root.osd ? root.osd.icon : ""
      color: "white"
      font.family: IslandStyle.iconFont
      font.pixelSize: 17
    }

    Text {
      id: num
      textFormat: Text.PlainText
      // 3 digits fit (up to 200 %)
      width: 30
      x: root.width - root.pad - width
      anchors.verticalCenter: parent.verticalCenter
      horizontalAlignment: Text.AlignRight
      text: root.number
      color: "white"
      font.family: IslandStyle.font
      font.weight: Font.DemiBold
      font.pixelSize: 14
      font.features: { "tnum": 1 }
    }

    Item {
      id: track
      x: icon.x + icon.width + root.gap
      width: num.x - root.gap - x
      height: 6
      anchors.verticalCenter: parent.verticalCenter

      Rectangle { anchors.fill: parent; radius: IslandStyle.radiusBar; color: "#262833" }
      Glow {
        target: fill
        anchors.fill: fill
        color: root.panel.glowColor
        strength: root.frac > 0 ? root.panel.glowStrength * (0.4 + 0.6 * root.frac) : 0
        visible: root.frac > 0
      }
      Rectangle {
        id: fill
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        height: parent.height
        radius: IslandStyle.radiusBar
        color: root.panel.glowColor
        width: parent.width * root.frac
        visible: width > 0.5
        Behavior on width { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
      }
    }
  }

  // ---- message-only OSDs (mic muted, capslock, ...): icon + text, centered ----
  Row {
    anchors.centerIn: parent
    visible: !root.hasProgress
    spacing: 10
    Text {
      textFormat: Text.PlainText
      anchors.verticalCenter: parent.verticalCenter
      text: root.osd ? root.osd.icon : ""
      color: "white"
      font.family: IslandStyle.iconFont
      font.pixelSize: IslandStyle.sizeTitle
    }
    Text {
      textFormat: Text.PlainText
      anchors.verticalCenter: parent.verticalCenter
      elide: Text.ElideRight
      maximumLineCount: 1
      width: Math.min(implicitWidth, root.width - 2 * root.pad - 30)
      text: root.osd ? root.osd.message : ""
      color: "white"
      font.family: IslandStyle.font
      font.pixelSize: IslandStyle.sizeDetail
    }
  }
}
