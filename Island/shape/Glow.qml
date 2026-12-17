import QtQuick 6.11
import QtQuick.Effects

// Two-layer glow (tight + wide), like the island.html study's
// box-shadow: 0 0 5px c, 0 0 14px c. Put it as a SIBLING right before the
// item it lights, with `target` set and `anchors.fill: target`. The target
// still draws itself on top; this only adds the light around it.
Item {
  id: glow
  required property Item target
  property color color: "white"
  property real strength: 1.0
  // wide halo
  MultiEffect {
    anchors.fill: parent
    source: glow.target
    shadowEnabled: true
    shadowColor: glow.color
    shadowBlur: 1.0
    blurMax: 28
    shadowHorizontalOffset: 0
    shadowVerticalOffset: 0
    shadowOpacity: Math.min(1, 0.9 * glow.strength)
    opacity: glow.strength > 0.01 ? 1 : 0
  }
  // tight core
  MultiEffect {
    anchors.fill: parent
    source: glow.target
    shadowEnabled: true
    shadowColor: glow.color
    shadowBlur: 1.0
    blurMax: 8
    shadowHorizontalOffset: 0
    shadowVerticalOffset: 0
    shadowOpacity: Math.min(1, glow.strength)
    opacity: glow.strength > 0.01 ? 1 : 0
  }
}
