import QtQuick 6.11
import QtQuick.Shapes
import ".."

// The island's background — a "notch" with concave top corners (flat top
// merging into the screen edge) and convex bottom corners. Pure QtQuick.Shapes
// geometry with no theme or service dependencies.
Shape {
  id: panelShape
  preferredRendererType: Shape.CurveRenderer
  property real topRadius: IslandStyle.topRadius
  property real bottomRadius: IslandStyle.bottomRadius
  property color fill: IslandStyle.background
  ShapePath {
    strokeWidth: 0
    fillColor: panelShape.fill
    startX: 0
    startY: 0
    // top-left Notch corner
    PathArc {
      x: panelShape.topRadius
      y: panelShape.topRadius
      radiusX: panelShape.topRadius
      radiusY: panelShape.topRadius
      direction: PathArc.Clockwise
    }
    // left edge down
    PathLine { x: panelShape.topRadius; y: panelShape.height - panelShape.bottomRadius }
    // bottom-left CONVEX rounded corner
    PathArc {
      x: panelShape.topRadius + panelShape.bottomRadius
      y: panelShape.height
      radiusX: panelShape.bottomRadius
      radiusY: panelShape.bottomRadius
      direction: PathArc.Counterclockwise
    }
    // bottom edge
    PathLine { x: panelShape.width - panelShape.topRadius - panelShape.bottomRadius; y: panelShape.height }
    // bottom-right CONVEX rounded corner
    PathArc {
      x: panelShape.width - panelShape.topRadius
      y: panelShape.height - panelShape.bottomRadius
      radiusX: panelShape.bottomRadius
      radiusY: panelShape.bottomRadius
      direction: PathArc.Counterclockwise
    }
    // right edge up
    PathLine { x: panelShape.width - panelShape.topRadius; y: panelShape.topRadius }
    // top-right Notch corner
    PathArc {
      x: panelShape.width
      y: 0
      radiusX: panelShape.topRadius
      radiusY: panelShape.topRadius
      direction: PathArc.Clockwise
    }
    PathLine { x: 0; y: 0 }
  }
}
