import QtQuick 6.11
import ".."

// Icon-only action for submenus:
// no color, no glow. White = on, gray = off/unavailable. Selection = `grow`
// (0..1) from the row's workspace-style spring (see SubIconRow); the icon
// scales up with it.
Item {
  id: a
  property color tint: ThemeColors.notchAccent   // kept for API compat, unused
  property string glyph: ""
  property bool lit: false
  property bool selected: false
  property bool unavailable: false
  property real grow: 0
  signal clicked()
  width: body.implicitWidth
  height: body.implicitHeight
  Text {
    id: body
    scale: 1 + 0.42 * a.grow
    textFormat: Text.PlainText
    text: a.glyph
    color: !a.unavailable && a.lit ? "white" : IslandStyle.textFaint
    font.family: IslandStyle.iconFont
    font.pixelSize: 19
  }
  MouseArea { anchors.fill: parent; anchors.margins: -4; cursorShape: Qt.PointingHandCursor; onClicked: a.clicked() }
}
