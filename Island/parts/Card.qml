import QtQuick 6.11
import ".."

// Big view of a module. Gives fade, pop and padding; the module adds its
// content and contentHeight. The island takes wantedWidth x wantedHeight.
Item {
  id: base
  required property var panel          // the island window
  property bool open: false
  property color tint: base.panel.glowColor
  property real padX: IslandStyle.cardPadSide
  property real padY: IslandStyle.cardPad
  property real padBottom: base.padY
  property real contentHeight: IslandStyle.rowHeight
  default property alias content: body.data
  property alias behind: under.data        // fills the whole island, under the content

  readonly property real sideInset: IslandStyle.topRadius + base.padX
  readonly property real wantedHeight: base.padY + base.contentHeight + base.padBottom
  property real wantedWidth: IslandStyle.cardWidth

  anchors.fill: parent
  opacity: base.open ? 1 : 0
  visible: opacity > 0.01
  Behavior on opacity { IslandFade { shown: base.open } }

  Item {
    id: under
    anchors.fill: parent
  }

  Item {
    id: body
    x: base.sideInset
    y: base.padY
    width: base.width - 2 * base.sideInset
    height: base.contentHeight
    scale: base.open ? 1 : IslandStyle.popFrom
    Behavior on scale { IslandPop {} }
  }
}
