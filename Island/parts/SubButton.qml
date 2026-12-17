import QtQuick 6.11
import QtQuick.Controls
import ".."

// A text button drawn like the theme's controls ([controls] in the theme's
// shell.toml): border when bordered, fill on hover and press, tooltip.
Rectangle {
  id: root

  property string text: ""
  property string tooltipText: ""
  property bool bordered: false
  property color foreground: ThemeColors.foreground
  property color background: "transparent"
  property string fontFamily: IslandStyle.panelFont
  property real fontSize: IslandStyle.panelText.body
  property real horizontalPadding: IslandStyle.space(10)
  property real verticalPadding: IslandStyle.panelSpacing.controlPaddingY

  signal clicked()
  signal rightClicked()

  readonly property bool hot: mouseArea.containsMouse
  readonly property int normalBorderWidth: Math.max(0, Math.round(IslandStyle.controlNumber("normal-border-width", 1)))
  readonly property int hoverBorderWidth: Math.max(0, Math.round(IslandStyle.controlNumber("hover-cursor-border-width", normalBorderWidth)))
  readonly property int selectedBorderWidth: Math.max(0, Math.round(IslandStyle.controlNumber("selected-border-width", 0)))
  readonly property int reservedBorder: Math.max(hoverBorderWidth, selectedBorderWidth, bordered ? normalBorderWidth : 0)
  readonly property color hoverColor: IslandStyle.controlColor("hover-cursor-color", foreground, foreground)
  readonly property color pressedColor: IslandStyle.controlColor("pressed-color", foreground, hoverColor)

  implicitWidth: (text !== "" ? label.implicitWidth : 0) + horizontalPadding * 2 + reservedBorder * 2
  implicitHeight: label.implicitHeight + verticalPadding * 2 + reservedBorder * 2
  radius: IslandStyle.windowRadius

  color: mouseArea.pressed ? IslandStyle.withAlpha(pressedColor, IslandStyle.controlAlpha("pressed-fill-alpha", 0.22))
    : hot ? IslandStyle.withAlpha(hoverColor, IslandStyle.controlAlpha("hover-cursor-fill-alpha", 0.08))
    : background
  Behavior on color { ColorAnimation { duration: 120 } }

  border.width: hot ? hoverBorderWidth : (bordered ? normalBorderWidth : 0)
  border.color: hot
    ? IslandStyle.withAlpha(IslandStyle.controlColor("hover-cursor-border", foreground, hoverColor), IslandStyle.controlAlpha("hover-cursor-border-alpha", 0.25))
    : IslandStyle.withAlpha(IslandStyle.controlColor("normal-border", foreground, IslandStyle.controlColor("normal-color", foreground, foreground)), IslandStyle.controlAlpha("normal-border-alpha", 0.4))

  scale: mouseArea.pressed ? 0.97 : 1
  Behavior on scale {
    NumberAnimation { duration: 160; easing.type: Easing.Bezier; easing.bezierCurve: [0.23, 1.0, 0.32, 1.0, 1.0, 1.0] }
  }

  ToolTip {
    visible: root.tooltipText !== "" && mouseArea.containsMouse
    text: root.tooltipText
    delay: 400
    padding: 0
    background: Rectangle {
      color: ThemeColors.tooltipBackground
      border.width: Math.max(1, root.normalBorderWidth)
      border.color: ThemeColors.tooltipBorder
    }
    contentItem: Text {
      textFormat: Text.PlainText
      text: root.tooltipText
      color: ThemeColors.tooltipText
      font.family: root.fontFamily
      font.pixelSize: IslandStyle.panelText.bodySmall
      leftPadding: Math.max(1, root.normalBorderWidth) + IslandStyle.space(10)
      rightPadding: Math.max(1, root.normalBorderWidth) + IslandStyle.space(10)
      topPadding: Math.max(1, root.normalBorderWidth) + IslandStyle.panelSpacing.controlPaddingY
      bottomPadding: Math.max(1, root.normalBorderWidth) + IslandStyle.panelSpacing.controlPaddingY
    }
  }

  Text {
    id: label
    anchors.centerIn: parent
    textFormat: Text.PlainText
    visible: root.text !== ""
    text: root.text
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    width: Math.max(0, Math.min(implicitWidth, root.width - root.horizontalPadding - root.reservedBorder * 2))
    fontSizeMode: Text.HorizontalFit
    minimumPixelSize: Math.round(root.fontSize * 0.75)
    elide: Text.ElideRight
  }

  MouseArea {
    id: mouseArea
    anchors.fill: parent
    scale: 1 / root.scale
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: mouse => mouse.button === Qt.RightButton ? root.rightClicked() : root.clicked()
  }
}
