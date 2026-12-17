import QtQuick 6.11
import "../../Island"

// Per-activity strip state. NotchWindow's updateStrip() drives
// these; the activity's visual reads p/effP/presence/leave/collapse.
// Slots: 0 = left half, 1 = right half, -1 / 2 = off the edges.
Item {
  id: s
  required property string sid
  visible: false

  property bool anim: true
  property real p: 2          // animated slot position
  property real t: 2          // its target (edge stretch uses |p - t|)
  Behavior on p { enabled: s.anim; IslandSpring { epsilon: 0.002 } }

  // presence: in the strip, or leaving while others stay (posFade/leave fade it)
  property real presence: 0
  Behavior on presence { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

  // leave 0 -> 1: shrink (left leaver: into the divider; last one: in place)
  property real leave: 0
  property bool collapse: false
  NumberAnimation { id: leaveAnim; target: s; property: "leave"; from: 0; to: 1; duration: 240; easing.type: Easing.OutCubic }
  readonly property bool leaving: leaveAnim.running
  readonly property real effP: s.p + (s.collapse ? 0 : 0.5) * s.leave

  function jump(v) { s.anim = false; s.t = v; s.p = v; s.anim = true }
  function go(v) { s.t = v; s.p = v }
  function startLeave(collapse) { s.collapse = collapse; leaveAnim.restart() }
  function resetLeave() { leaveAnim.stop(); enterAnim.stop(); s.leave = 0; s.collapse = false }
  // grow IN PLACE (e.g. an idle phone coming back): leave 1 -> 0 after a
  // short pause, so the leaver on the same side is out of the way first
  SequentialAnimation {
    id: enterAnim
    PauseAnimation { duration: 140 }
    NumberAnimation { target: s; property: "leave"; to: 0; duration: 260; easing.type: Easing.OutCubic }
  }
  function enterGrow() { leaveAnim.stop(); s.collapse = true; s.leave = 1; enterAnim.restart() }
}
