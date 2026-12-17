import QtQuick 6.11
import "../../../Island"

// Downloading: the dots wait and the four ghosts run over them (PacTrail),
// no count. Installing: Pac-Man eating his way to the right, with done/total
// (or %). When the update fails: the ghost catches him, then "Failed"
// between two ghosts until clicked.
Activity {
  id: root
  required property UpdateData updates
  activityId: "update"
  readonly property real margin: IslandStyle.activityPad     // from here to the edge of the black body

  // keeps the last look while sliding out (the data is empty by then)
  property string label: ""
  property bool ended: false
  property real ghostFrom: 0              // where the chasing ghost stood
  function follow() {
    const u = root.updates
    if (!u.active) return
    const over = u.phase === "failed"
    if (over && !root.ended && u.dlFail) { endIn.stop(); ending.go = 1; ending.word = 1; root.ended = true }   // the last lap already brought them
    else if (over && !root.ended) { root.ghostFrom = trail.x - root.margin + trail.ghostX; root.ended = true; endIn.restart() }
    else if (!over) { endIn.stop(); root.ended = false }
    root.label = u.phase === "done" ? "Done" : u.total > 99 ? Math.floor(u.frac * 100) + "%" : u.countText
  }
  Connections {
    target: root.updates
    function onPhaseChanged() { root.follow() }
    function onDoneChanged() { root.follow() }
    function onTotalChanged() { root.follow() }
  }
  readonly property bool downloading: root.updates.phase === "download" || root.updates.dlFail

  // this half of the black body: the ghost is only seen inside it, never over the wallpaper
  Item {
    z: 1                                   // the ghost runs over the number
    x: -root.margin
    width: root.width + 2 * root.margin
    height: root.panel.islandHeight
    anchors.verticalCenter: parent.verticalCenter
    clip: trail.failed || trail.downloading

    // the ending: the ghost walks to its place, a second one comes in from
    // behind the right edge, "Failed" appears between them
    Item {
      id: ending
      x: root.margin
      width: root.width
      height: parent.height
      visible: root.ended
      property real go: 1                  // 0 to 1: both ghosts on their way
      property real word: 1                // 0 to 1: the text
      readonly property real side: failed.width / 2 + 8 + leftGhost.size
      SequentialAnimation {
        id: endIn
        PropertyAction { target: ending; property: "word"; value: 0 }
        NumberAnimation { target: ending; property: "go"; from: 0; to: 1; duration: 600; easing.type: Easing.OutCubic }
        NumberAnimation { target: ending; property: "word"; to: 1; duration: 220; easing.type: Easing.OutCubic }
      }
      Ghost {
        id: leftGhost
        glowStrength: root.panel.glowStrength
        look: 1
        readonly property real place: ending.width / 2 - ending.side
        x: root.ghostFrom + (leftGhost.place - root.ghostFrom) * ending.go - leftGhost.size
        anchors.verticalCenter: parent.verticalCenter
      }
      Ghost {
        id: rightGhost
        glowStrength: root.panel.glowStrength
        look: -1
        readonly property real place: ending.width / 2 + ending.side
        readonly property real start: ending.width + root.margin + rightGhost.size
        x: rightGhost.start + (rightGhost.place - rightGhost.start) * ending.go - rightGhost.size
        anchors.verticalCenter: parent.verticalCenter
      }
      Text {
        id: failed
        anchors.centerIn: parent
        opacity: ending.word
        textFormat: Text.PlainText
        text: "Failed"
        color: IslandStyle.alert
        font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold }
      }
    }

    PacTrail {
      id: trail
      updates: root.updates
      glowStrength: root.panel.glowStrength
      visible: !root.ended
      x: root.margin
      width: root.width - (root.downloading ? 0 : count.width + 7)
      height: root.height
      anchors.verticalCenter: parent.verticalCenter
      reach: root.downloading ? 0 : count.width + 7
      word: true
      drives: true
      edge: root.margin
    }
  }

  // the number, cut from the right while the ghost runs over it
  Item {
    id: countBox
    x: root.width - count.width
    width: count.width
    height: parent.height
    visible: !root.ended && !root.downloading
    Item {
      clip: trail.failed
      height: parent.height
      width: Math.max(0, Math.min(count.width, trail.wipeX - countBox.x))
      Text {
        id: count
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: root.label
        color: IslandStyle.text
        font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold; features: ({ "tnum": 1 }) }
      }
    }
  }
}
