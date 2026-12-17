import QtQuick 6.11
import "../../../Island"

// Right side of the Morpher menu while the search starts with `=`:
// expression | big result | hint | example chips. Typing, Enter (copy) and Esc stay in MenuCard; the maths is
// in Calc.js, with qalc as fallback for units.
Item {
  id: pane
  required property var menu        // MenuCard

  readonly property string expr: pane.menu.filterText.slice(1)
  readonly property bool hasResult: pane.menu.calcResult.length > 0
  readonly property bool empty: pane.expr.trim().length === 0
  readonly property var examples: ["4.7k || 10k", "1k + 2.2k || 2.2k", "1/(2*pi*10k*100n)", "db(10)", "sqrt(2)*230"]

  Column {
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.leftMargin: 8
    anchors.rightMargin: 6
    anchors.verticalCenter: parent.verticalCenter
    spacing: 5

    Text {
      width: parent.width
      textFormat: Text.PlainText
      text: "= " + pane.expr
      color: "#8b90a8"
      font.family: "monospace"
      font.pixelSize: IslandStyle.sizeNormal
      elide: Text.ElideLeft
    }

    Item {
      width: parent.width
      height: 38
      Text {
        id: result
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: pane.hasResult ? pane.menu.calcResult : pane.empty ? "Try an example" : (pane.menu.calcError || "…")
        color: pane.hasResult ? "white" : pane.empty || pane.menu.calcError === "Incomplete" ? Qt.rgba(1, 1, 1, 0.45) : "#f7768e"
        font.family: IslandStyle.font
        font.weight: pane.hasResult ? Font.Bold : Font.DemiBold
        font.pixelSize: pane.hasResult ? 30 : 15
        font.features: { "tnum": 1 }
        fontSizeMode: Text.HorizontalFit      // long results shrink instead of cutting digits off
        minimumPixelSize: 13
        elide: Text.ElideRight
      }
    }

    Text {
      textFormat: Text.PlainText
      text: "Enter copies the result"
      color: ThemeColors.notchAccent
      opacity: pane.hasResult ? 1 : 0.4
      Behavior on opacity { NumberAnimation { duration: 150 } }
      font.family: IslandStyle.font
      font.pixelSize: IslandStyle.sizeDetail
    }

    Flow {
      width: parent.width
      topPadding: 4
      spacing: 5
      Repeater {
        model: pane.examples
        delegate: Rectangle {
          id: chip
          required property string modelData
          width: chipText.implicitWidth + 14
          height: 22
          radius: 7
          color: chipMouse.containsMouse ? "#23252f" : "#17181f"
          Text {
            id: chipText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: chip.modelData
            color: "#cfd2de"
            font.family: "monospace"
            font.pixelSize: 11
          }
          MouseArea {
            id: chipMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pane.menu.setFilter("=" + chip.modelData)
          }
        }
      }
    }
  }
}
