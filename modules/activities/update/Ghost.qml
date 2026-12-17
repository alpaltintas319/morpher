import QtQuick 6.11
import QtQuick.Shapes
import "../../../Island"

// A ghost: red for a failed update, the four colors while downloading.
// size = half its width; look = where the eyes go, -1 left to 1 right.
Item {
  id: ghost
  property real glowStrength: 1
  property real size: 6
  property real look: 0
  property color color: IslandStyle.alert
  width: ghost.size * 2
  height: ghost.size * 2 + 1

  Glow { anchors.fill: body; target: body; color: ghost.color; strength: ghost.visible ? 0.6 * ghost.glowStrength : 0 }
  Shape {
    id: body
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    readonly property real third: ghost.size / 3
    readonly property real hem: ghost.height
    ShapePath {
      strokeWidth: -1
      fillColor: ghost.color
      startX: 0
      startY: ghost.size
      PathArc { x: ghost.size * 2; y: ghost.size; radiusX: ghost.size; radiusY: ghost.size }
      // the wavy hem
      PathLine { x: body.third * 6; y: body.hem }
      PathLine { x: body.third * 5; y: body.hem - 2.4 }
      PathLine { x: body.third * 4; y: body.hem }
      PathLine { x: body.third * 3; y: body.hem - 2.4 }
      PathLine { x: body.third * 2; y: body.hem }
      PathLine { x: body.third; y: body.hem - 2.4 }
      PathLine { x: 0; y: body.hem }
    }
  }
  component Eye: Rectangle { y: ghost.size - 2.4; width: 2.8; height: 2.8; radius: 1.4; color: "#000000" }
  Eye { x: ghost.size - 3.9 + ghost.look * 0.5 }
  Eye { x: ghost.size + 1.1 + ghost.look * 0.5 }
}
