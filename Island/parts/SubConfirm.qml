import QtQuick 6.11
import ".."

// A yes/no question over a card ("Delete entire clipboard history?").
// Left/Right/Tab switch the two buttons, Enter presses one, Esc cancels;
// a click outside the box cancels too. The right button is the dangerous one,
// drawn in the theme's urgent color. Feed keys through handleKey().
Item {
  id: root
  property bool opened: false
  property string message: ""
  property string cancelText: "Cancel"
  property string confirmText: "Confirm"
  property int selected: 1            // 0 = cancel, 1 = confirm
  signal canceled()
  signal confirmed()

  readonly property int line: IslandStyle.borderWidth
  readonly property color danger: ThemeColors.urgent

  function fade(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }
  function press(i) { if (i === 0) root.canceled(); else root.confirmed() }
  function handleKey(event) {
    if (!root.opened) return false
    const k = event.key
    if (k === Qt.Key_Escape) root.canceled()
    else if (k === Qt.Key_Left || k === Qt.Key_Right || k === Qt.Key_Tab || k === Qt.Key_Backtab) root.selected = 1 - root.selected
    else if (k === Qt.Key_Return || k === Qt.Key_Enter) root.press(root.selected)
    else return false
    return true
  }

  visible: opened

  MouseArea { anchors.fill: parent; onClicked: root.canceled() }

  Rectangle {
    id: box
    readonly property real inset: root.line + IslandStyle.space(18)
    width: Math.min(parent.width - IslandStyle.space(32), IslandStyle.space(370))
    height: inset * 2 + question.implicitHeight + IslandStyle.space(20) + IslandStyle.space(34)
    anchors.centerIn: parent
    radius: 10
    color: IslandStyle.background
    border { color: IslandStyle.background; width: root.line }

    MouseArea { anchors.fill: parent }

    Text {
      id: question
      x: box.inset
      y: box.inset
      width: box.width - box.inset * 2
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: root.message
      color: IslandStyle.text
      font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.title }
    }

    Row {
      anchors { right: parent.right; bottom: parent.bottom; margins: box.inset }
      spacing: IslandStyle.space(10)
      Repeater {
        model: [root.cancelText, root.confirmText]
        Rectangle {
          required property int index
          required property string modelData
          readonly property bool picked: root.selected === index
          readonly property bool risky: index === 1
          width: IslandStyle.space(88)
          height: IslandStyle.space(34)
          color: !picked ? "transparent" : (risky ? root.fade(root.danger, 0.22) : IslandStyle.text)
          border.width: root.line
          border.color: risky ? (picked ? root.danger : root.fade(root.danger, 0.56))
                              : (picked ? IslandStyle.background : root.fade(IslandStyle.text, 0.38))
          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: parent.modelData
            color: parent.risky ? (parent.picked ? root.danger : IslandStyle.text)
                                : (parent.picked ? IslandStyle.background : IslandStyle.text)
            font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.caption }
          }
          MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: root.selected = parent.index
            onClicked: root.press(parent.index)
          }
        }
      }
    }
  }
}
