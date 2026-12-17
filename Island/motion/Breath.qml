import QtQuick 6.11

// Slow breathing for warning glows: `value` swings 1 -> low -> 1 (1.8 s).
// Stepped at 12 a second instead of a NumberAnimation: a running animation
// redraws at the screen's 144 Hz, which costs ~6 % of a core.
Timer {
  id: breath
  property real low: 0.35
  property real value: 1
  property real t0: 0
  interval: 80
  repeat: true
  onRunningChanged: { breath.t0 = Date.now(); breath.value = 1 }
  onTriggered: breath.value = breath.low + (1 - breath.low) * (0.5 + 0.5 * Math.cos((Date.now() - breath.t0) / 900 * Math.PI))
}
