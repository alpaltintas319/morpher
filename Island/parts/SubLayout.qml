import QtQuick 6.11

// Two equal halves with a faint divider exactly in the middle (Wi-Fi v5).
// Put the left content in `left` (a Column, centered inset) and the wheel in
// `right`.
Item {
  id: l
  // Sized by content:
  // leftNeed = what the left column needs, rightNeed = the wheel block width.
  // Both halves stay equal (divider centered) = the wider of the two + padding.
  property real leftNeed: 190
  property real rightNeed: 160
  property real minHeight: 220
  default property alias leftContent: leftCol.data
  property alias rightContent: rightSlot.data
  property alias leftColumn: leftCol
  width: 2 * Math.round(Math.max(l.leftNeed + 44, l.rightNeed + 36))
  height: Math.max(leftCol.implicitHeight, l.minHeight)
  readonly property real half: Math.round(l.width / 2)
  Column {
    id: leftCol
    x: 22
    width: l.half - 44
    spacing: 12
  }
  Rectangle {
    x: l.half
    width: 1
    height: l.height - 40
    anchors.verticalCenter: parent.verticalCenter
    color: "white"
    opacity: 0.1
  }
  Item {
    id: rightSlot
    x: l.half + 12
    width: l.width - l.half - 12
    height: l.height
  }
}
