import QtQuick 6.11
import QtQuick.Shapes
import ".."

// Progress ring (island.html timer): track circle + arc from 12 o'clock,
// clockwise, `frac` of the way round.
Item {
  id: root
  property real frac: 1
  property color color: IslandStyle.warning
  property color trackColor: "#3a3312"   // dark yellow (reminder)
  property real thickness: 3
  implicitWidth: 22
  implicitHeight: 22

  readonly property real r: (Math.min(width, height) - thickness) / 2

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      strokeColor: root.trackColor
      strokeWidth: root.thickness
      fillColor: "transparent"
      PathAngleArc {
        centerX: root.width / 2; centerY: root.height / 2
        radiusX: root.r; radiusY: root.r
        startAngle: 0; sweepAngle: 360
      }
    }
    ShapePath {
      // empty ring: no arc (the round cap alone drew a dot at 12 o'clock)
      strokeColor: root.frac > 0.01 ? root.color : "transparent"
      strokeWidth: root.thickness
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathAngleArc {
        centerX: root.width / 2; centerY: root.height / 2
        radiusX: root.r; radiusY: root.r
        startAngle: -90
        sweepAngle: 360 * Math.max(0, Math.min(1, root.frac))
      }
    }
  }
}
