import QtQuick 6.11
import ".."

// label ........ value  (white .6 / white)
Item {
  id: d
  property string label: ""
  property string value: ""
  property bool urgent: false
  width: parent ? parent.width : 200
  height: 15
  Text {
    anchors.left: parent.left
    anchors.verticalCenter: parent.verticalCenter
    textFormat: Text.PlainText
    text: d.label
    color: IslandStyle.textDetail
    font.family: IslandStyle.font
    font.pixelSize: IslandStyle.sizeSmall
  }
  Text {
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    width: Math.min(implicitWidth, d.width * 0.6)
    horizontalAlignment: Text.AlignRight
    textFormat: Text.PlainText
    text: d.value
    color: d.urgent ? "#ff6b6b" : "white"
    font.family: IslandStyle.font
    font.pixelSize: IslandStyle.sizeSmall
    elide: Text.ElideLeft
  }
}
