import QtQuick 6.11
import "../../../Island"

// "Updating" with the current package and done/total, and Pac-Man on the
// full-width trail below. Shows the result for a moment, then closes itself.
Card {
  id: root
  required property UpdateData updates
  wantedWidth: 354
  padX: 18
  padY: 0
  contentHeight: 72

  // keeps the last text while closing (the data is empty by then)
  property string title: ""
  property string detail: ""
  property string count: ""
  function follow() {
    if (!root.updates.active) return
    root.title = root.updates.title
    root.detail = root.updates.detail
    root.count = root.updates.countText
  }
  Connections {
    target: root.updates
    function onPhaseChanged() { root.follow() }
    function onDoneChanged() { root.follow() }
    function onTotalChanged() { root.follow() }
    function onCurrentChanged() { root.follow() }
    function onExpectedChanged() { root.follow() }
  }

  Column {
    id: texts
    y: 8
    anchors { left: parent.left; right: countBox.left; rightMargin: 12 }
    spacing: 1
    Text {
      width: parent.width
      textFormat: Text.PlainText
      elide: Text.ElideRight
      text: root.title
      color: IslandStyle.text
      font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold }
    }
    Text {
      width: parent.width
      textFormat: Text.PlainText
      elide: Text.ElideRight
      text: root.detail
      color: "#8b90a8"
      font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail }
    }
  }
  // the number, cut from the right while the ghost passes below it
  Item {
    id: countBox
    x: parent.width - count.width
    width: count.width
    height: 45
    Item {
      clip: trail.failed
      height: parent.height
      width: Math.max(0, Math.min(count.width, trail.wipeX - countBox.x))
      Text {
        id: count
        y: texts.y + (texts.height - height) / 2
        textFormat: Text.PlainText
        text: root.count
        color: "#cfd2de"
        font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold; features: ({ "tnum": 1 }) }
      }
    }
  }
  // the black body (padX beside the content): the ghost is only seen inside it
  Item {
    x: -root.padX
    width: parent.width + 2 * root.padX
    height: parent.height
    clip: trail.failed || trail.downloading
    PacTrail {
      id: trail
      updates: root.updates
      glowStrength: root.panel.glowStrength
      big: true
      x: root.padX
      y: 45
      width: parent.width - 2 * root.padX
      height: 20
      edge: root.padX
    }
  }
}
