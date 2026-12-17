import QtQuick 6.11
import "../../../Island"

// A tray icon and how many files are on the shelf.
Activity {
  id: root
  required property ShelfData shelf
  activityId: "shelf"

  // keeps the last count while sliding out (the shelf is empty by then)
  property int count: 0
  readonly property int liveCount: root.shelf.count
  onLiveCountChanged: if (root.liveCount > 0) root.count = root.liveCount
  Component.onCompleted: root.count = root.liveCount

  Glow { anchors.fill: icon; target: icon; color: root.tint; strength: root.panel.glowStrength }
  Text {
    id: icon
    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
    textFormat: Text.PlainText
    text: "\u{f1296}"          // tray-full
    color: root.tint
    font { family: IslandStyle.iconFont; pixelSize: 17 }
  }
  Text {
    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
    textFormat: Text.PlainText
    text: root.shelf.flash !== "" ? root.shelf.flash : root.count + (root.count === 1 ? " file" : " files")
    color: IslandStyle.text
    font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold; features: ({ "tnum": 1 }) }
  }
}
