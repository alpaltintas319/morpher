import QtQuick 6.11
import "../../../Island"

// The next reminder: a ring that empties as it gets closer, and the time
// left. When it fires: a full, breathing ring and "Time's up".
Activity {
  id: root
  required property ReminderData reminders
  activityId: "timer"
  tint: root.reminders.tint

  // Copies that only follow the data while the reminder is in the strip, so
  // the slide-out keeps the last ring and time.
  property bool due: false
  property var next: null
  function follow() {
    if (!root.reminders.wanted) return
    root.due = root.reminders.isDue
    root.next = root.reminders.next
  }
  Connections {
    target: root.reminders
    function onIsDueChanged() { root.follow() }
    function onNextChanged() { root.follow() }
    function onWantedChanged() { root.follow() }
  }
  Component.onCompleted: root.follow()

  readonly property bool ending: root.reminders.ending
  readonly property bool timesUp: root.due && !root.ending
  readonly property real secondsLeft: root.next ? Math.max(0, root.next.at - root.panel.nowSec) : 0
  readonly property real span: root.next ? Math.max(1, Math.min(root.next.total, root.reminders.nearSeconds)) : 1

  Breath { id: breath; low: 0.35; running: root.timesUp && root.visible }

  Glow { anchors.fill: ring; target: ring; color: root.tint; strength: root.timesUp ? breath.value : 0.5 }
  Ring {
    id: ring
    width: root.height
    height: root.height
    anchors.verticalCenter: parent.verticalCenter
    color: root.tint
    frac: root.ending ? 0 : root.timesUp ? 1 : root.secondsLeft / root.span
    Behavior on frac { NumberAnimation { duration: root.ending ? 500 : 900; easing.type: Easing.OutCubic } }
  }

  Text {
    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
    textFormat: Text.PlainText
    text: root.ending ? "0:00" : root.timesUp ? "Time's up" : root.panel.fmtClock(root.secondsLeft)
    color: root.timesUp ? root.tint : IslandStyle.text
    opacity: root.timesUp ? 0.55 + 0.45 * breath.value : 1
    font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold; features: ({ "tnum": 1 }) }
  }
}
