import QtQuick 6.11
import ".."

// Small view of a module in the strip next to the clock. Gives the place,
// fading and size; the module adds only its content.
Item {
  id: base
  required property var panel          // the island window
  required property string activityId  // its slot in the strip
  property color tint: base.panel.glowColor

  readonly property var slot: base.panel.strip.slotOf(base.activityId)
  readonly property real covered: base.panel.strip.stripHidden(base.slot.p)   // workspace number on top

  property real calm: base.panel.isCollapsedState ? 1 : 0
  Behavior on calm { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
  opacity: base.calm * base.slot.presence * base.panel.strip.posFade(base.slot.effP) * (1 - base.slot.leave) * (1 - base.covered)
  visible: opacity > 0.01
  scale: base.panel.strip.leaveScale(base.slot.leave) * (1 - 0.06 * base.covered)

  anchors.horizontalCenter: parent.horizontalCenter
  anchors.horizontalCenterOffset: base.panel.strip.itemOffset(base.activityId)
  anchors.verticalCenter: parent.verticalCenter
  width: (base.panel.islandWidth - 2 * IslandStyle.topRadius) / 2 - 2 * IslandStyle.activityPad
  height: IslandStyle.activityHeight
}
