import QtQuick 6.11
import ".."

// Thin level bar: label left, percent right, white fill. Focus = brighter.
// `level` (0..1, optional) draws a faint live meter under it (mic peak).
Column {
  id: s
  property string label: ""
  property string glyph: ""
  property real value: 0
  property real maxValue: 2.0
  property bool muted: false
  property bool selected: false
  property real level: -1
  // custom right-hand text (e.g. "12px"); empty = percent of value
  property string valueText: ""
  signal moved(real v)
  signal toggled()
  spacing: 5
  width: parent ? parent.width : 200

  Item {
    width: parent.width
    height: 16
    Text {
      id: g
      anchors.left: parent.left
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: s.glyph
      color: s.selected ? "white" : IslandStyle.textDetail
      opacity: s.muted ? 0.5 : 1
      font.family: IslandStyle.iconFont
      font.pixelSize: IslandStyle.sizeNormal
      MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: s.toggled() }
    }
    Text {
      anchors.left: g.right
      anchors.leftMargin: 8
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: s.label
      color: s.selected ? "white" : IslandStyle.textDetail
      font.family: IslandStyle.font
      font.pixelSize: 11
      font.weight: s.selected ? Font.DemiBold : Font.Medium
    }
    Text {
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: s.muted ? "Muted" : (s.valueText !== "" ? s.valueText : Math.round(s.value * 100) + "%")
      color: s.selected ? "white" : IslandStyle.textDetail
      font.family: IslandStyle.font
      font.pixelSize: IslandStyle.sizeSmall
    }
  }
  Item {
    width: parent.width
    height: 8
    Rectangle {
      id: track
      width: parent.width
      height: 4
      radius: 2
      anchors.verticalCenter: parent.verticalCenter
      color: IslandStyle.fill
      Rectangle {
        width: parent.width * Math.max(0, Math.min(s.maxValue, s.value)) / s.maxValue
        height: parent.height
        radius: parent.radius
        color: "white"
        opacity: s.muted ? 0.3 : (s.selected ? 1 : 0.7)
      }
    }
    MouseArea {
      anchors.fill: parent
      anchors.topMargin: -4
      anchors.bottomMargin: -4
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onPressed: mouse => {
        if (mouse.button === Qt.RightButton) { s.toggled(); return }
        s.moved(Math.max(0, Math.min(s.maxValue, (mouse.x / width) * s.maxValue)))
      }
      onPositionChanged: mouse => { if (pressed) s.moved(Math.max(0, Math.min(s.maxValue, (mouse.x / width) * s.maxValue))) }
    }
  }
  Rectangle {
    visible: s.level >= 0
    width: parent.width
    height: 2
    radius: 1
    color: Qt.rgba(1, 1, 1, 0.08)
    Rectangle {
      height: parent.height
      radius: 1
      width: parent.width * Math.max(0, Math.min(1, s.level))
      color: Qt.rgba(1, 1, 1, s.muted ? 0.15 : 0.45)
      Behavior on width { NumberAnimation { duration: 70 } }
    }
  }
}
