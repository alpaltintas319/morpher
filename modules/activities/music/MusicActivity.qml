import QtQuick 6.11
import Quickshell.Widgets
import "../../../Island"

// Album art on the left, four bars dancing with the sound on the right. Music
// from the phone shows a note and the phone instead of the bars.
// Unlike the other activities it hides at once when the island opens, and is
// as wide as it needs to be.
Item {
  id: root
  required property var panel
  required property MusicData music
  readonly property color tint: root.panel.glowColor

  readonly property bool idleIsland: { const p = root.panel
    return !p.expanded && !p.hovering && !p.showingPreview && !p.trayMenuOpen && !p.showingDrillIn && !p.showingOsd
      && !p.showingBrief && p.openCard === "" && !p.showingAlert && !p.inputOpen && !p.cardActive }
  Binding { target: root.music; property: "barsOnScreen"; value: root.idleIsland && root.music.active && !root.panel.strip.isHidden("music") }

  readonly property var slot: root.panel.strip.slotOf("music")
  readonly property real covered: root.panel.strip.stripHidden(root.slot.p)       // workspace number on top
  visible: root.idleIsland
  opacity: root.slot.presence * root.panel.strip.posFade(root.slot.effP) * (1 - root.slot.leave) * (1 - root.covered)
  scale: root.panel.strip.leaveScale(root.slot.leave) * (1 - 0.06 * root.covered)
  Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

  anchors.horizontalCenter: parent.horizontalCenter
  anchors.horizontalCenterOffset: root.panel.strip.itemOffset("music")
  anchors.verticalCenter: parent.verticalCenter
  width: Math.max(art.width + 8 + (root.music.fromPhone ? phone.width : bars.width),
    (root.panel.islandWidth - 2 * IslandStyle.topRadius) / 2 - 2 * IslandStyle.activityPad)
  height: root.maxBar

  readonly property var player: root.music.stripPlayer
  readonly property string artUrl: root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""

  ClippingRectangle {
    id: art
    width: IslandStyle.activityHeight
    height: IslandStyle.activityHeight
    radius: IslandStyle.radiusSmall
    color: "#2a2a2a"
    anchors.verticalCenter: parent.verticalCenter
    Image {
      anchors.fill: parent
      source: root.artUrl
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      sourceSize { width: 64; height: 64 }
    }
    Text {                         // no album art: a note
      anchors.centerIn: parent
      visible: root.artUrl === ""
      text: "\u{f075a}"
      color: "#bbb"
      font { family: IslandStyle.iconFont; pixelSize: 11 }
    }
  }

  Row {
    id: phone
    visible: root.music.fromPhone
    x: root.width - width
    anchors.verticalCenter: parent.verticalCenter
    spacing: 7
    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: "\u{f075a}"            // note
      color: IslandStyle.text
      font { family: IslandStyle.iconFont; pixelSize: 15 }
    }
    Item {
      width: phoneIcon.implicitWidth
      height: phoneIcon.implicitHeight
      anchors.verticalCenter: parent.verticalCenter
      Glow { anchors.fill: phoneIcon; target: phoneIcon; color: root.tint; strength: root.panel.glowStrength }
      Text {
        id: phoneIcon
        textFormat: Text.PlainText
        text: "\u{f011c}"          // phone
        color: root.tint
        font { family: IslandStyle.iconFont; pixelSize: IslandStyle.sizeTitle }
      }
    }
  }

  readonly property real minBar: 4
  readonly property real maxBar: 18
  Glow { anchors.fill: bars; target: bars; visible: !root.music.fromPhone; color: root.tint; strength: root.panel.glowStrength }
  Row {
    id: bars
    visible: !root.music.fromPhone
    x: root.width - width
    anchors.verticalCenter: parent.verticalCenter
    height: root.maxBar
    spacing: 3
    Repeater {
      model: root.music.barCount
      delegate: Rectangle {
        required property int index
        width: 3
        radius: 1.5
        color: root.tint
        anchors.verticalCenter: parent.verticalCenter
        height: root.minBar + (root.music.levels[index] / 100) * (root.maxBar - root.minBar)
        Behavior on height { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
      }
    }
  }
}
