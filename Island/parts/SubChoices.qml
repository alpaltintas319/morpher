import QtQuick 6.11
import ".."

// One line of names (like the Wi-Fi DNS row): in use = accent, keyboard
// focus = white, idle = faint. No glow.
Column {
  // state color; panels set their own (Bluetooth blue, power green, ...)
  property color tint: ThemeColors.notchAccent
  id: c
  property string title: ""
  property var names: []
  property int current: -1
  property int selected: -1      // -1 = not focused
  signal picked(int index)
  spacing: 6
  width: parent ? parent.width : 200
  Text {
    visible: c.title !== ""
    anchors.horizontalCenter: parent.horizontalCenter
    textFormat: Text.PlainText
    text: c.title
    color: IslandStyle.textFaint
    font.family: IslandStyle.font
    font.pixelSize: 9
    font.bold: true
    font.letterSpacing: 1
  }
  Row {
    id: r
    width: parent.width
    Repeater {
      model: c.names
      delegate: Item {
        id: cell
        required property var modelData
        required property int index
        width: r.width / Math.max(1, c.names.length)
        height: 22
        Text {
          anchors.centerIn: parent
          width: parent.width - 4
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          text: String(cell.modelData)
          color: c.current === cell.index ? Qt.lighter(c.tint, 1.25)
               : (c.selected === cell.index ? "white" : IslandStyle.textFaint)
          font.family: IslandStyle.font
          font.pixelSize: 11
          font.weight: c.current === cell.index ? Font.DemiBold : Font.Medium
          elide: Text.ElideRight
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: c.picked(cell.index) }
      }
    }
  }
}
