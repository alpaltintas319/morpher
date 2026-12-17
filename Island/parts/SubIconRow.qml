import QtQuick 6.11
import ".."

// Row of SubIcons with the workspace-pill selection motion:
// one spring-animated focus position; the icon under it grows and the growth
// flows into the next one while moving. Children read `weight(i)`.
Row {
  id: r
  property bool focused: false
  property int current: 0
  spacing: 24
  property real focusPos: r.current
  property real focusAmt: r.focused ? 1 : 0
  Behavior on focusPos { IslandSpring { epsilon: 0.002 } }
  Behavior on focusAmt { IslandSpring { epsilon: 0.002 } }
  function weight(i) { return Math.max(0, 1 - Math.abs(i - r.focusPos)) * r.focusAmt }
}
