import QtQuick 6.11
import ".."

// One glyph in the island strip (control center icons, a panel's own icon).
// The glyph is drawn by its ink, scaled to barIconSize and centered, and
// shrinks a little while a mouse button is down.
Item {
  id: root

  property var bar: null
  property string text: ""
  property bool active: false
  property bool useActiveColor: true
  property string tooltipText: ""
  property real slotSize: IslandStyle.barIconSlot

  readonly property bool vertical: bar ? bar.vertical : false
  readonly property int barSize: bar ? bar.barSize : IslandStyle.barSize("size-horizontal", 26)
  readonly property color glyphColor: active && useActiveColor
    ? (bar ? bar.urgent : ThemeColors.urgent)
    : (bar ? bar.barForeground : ThemeColors.foreground)

  signal pressed(int button)
  signal wheelMoved(int delta)

  // also called by the control center to press the button without a click
  function triggerPress(button) {
    if (bar) bar.hideTooltip(root)
    pressed(button)
  }

  visible: text !== ""
  opacity: text === "" ? 0 : 1
  Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
  onVisibleChanged: if (!visible && bar) bar.hideTooltip(root)

  implicitWidth: vertical ? barSize : slotSize
  implicitHeight: vertical ? slotSize : barSize

  Item {
    readonly property real size: Math.max(IslandStyle.barIconSize, IslandStyle.barIconCanvas)
    width: size
    height: size
    x: (root.width - width) / 2
    y: (root.height - height) / 2
    scale: mouse.pressedButtons ? 0.9 : 1
    Behavior on scale {
      NumberAnimation { duration: 160; easing.type: Easing.Bezier; easing.bezierCurve: [0.23, 1.0, 0.32, 1.0, 1.0, 1.0] }
    }

    InkGlyph {
      anchors.fill: parent
      text: root.text
      fontFamily: root.bar ? root.bar.fontFamily : IslandStyle.panelFont
      fontSize: IslandStyle.barIconFont
      paintedSize: IslandStyle.barIconSize
      color: root.glyphColor
    }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onEntered: if (root.bar) root.bar.showTooltip(root, root.tooltipText)
    onExited: if (root.bar) root.bar.hideTooltip(root)
    onClicked: m => root.triggerPress(m.button)
    onWheel: w => root.wheelMoved(w.angleDelta.y)
  }
}
