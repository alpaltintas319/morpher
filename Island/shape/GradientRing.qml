import QtQuick 6.11
import QtQuick.Shapes

// A rounded border ring filled with a linear gradient (Hyprland-style
// "colorA colorB 45deg" borders). One color = a solid ring.
Item {
  id: root

  property var colors: []
  property real angle: 0
  property real borderWidth: 1
  property real radius: 0

  readonly property var stops: colors && colors.length ? colors : ["transparent"]
  function stopColor(i) { return i < stops.length ? stops[i] : stops[stops.length - 1] }
  function stopAt(i) { return stops.length <= 1 ? (i === 0 ? 0 : 1) : (i >= stops.length ? 1 : i / (stops.length - 1)) }

  // the gradient line through the center at `angle`, long enough to span the box
  readonly property real rad: angle * Math.PI / 180
  readonly property real reach: (Math.abs(width * Math.cos(rad)) + Math.abs(height * Math.sin(rad))) / 2

  function roundRect(x, y, w, h, r) {
    r = Math.max(0, Math.min(r, w / 2, h / 2))
    return "M " + (x + r) + " " + y + " H " + (x + w - r)
      + " A " + r + " " + r + " 0 0 1 " + (x + w) + " " + (y + r) + " V " + (y + h - r)
      + " A " + r + " " + r + " 0 0 1 " + (x + w - r) + " " + (y + h) + " H " + (x + r)
      + " A " + r + " " + r + " 0 0 1 " + x + " " + (y + h - r) + " V " + (y + r)
      + " A " + r + " " + r + " 0 0 1 " + (x + r) + " " + y + " Z"
  }

  visible: borderWidth > 0 && width > 0 && height > 0
  z: 100000

  Shape {
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      fillRule: ShapePath.OddEvenFill
      strokeWidth: 0
      strokeColor: "transparent"
      fillGradient: LinearGradient {
        x1: root.width / 2 - Math.cos(root.rad) * root.reach
        y1: root.height / 2 - Math.sin(root.rad) * root.reach
        x2: root.width / 2 + Math.cos(root.rad) * root.reach
        y2: root.height / 2 + Math.sin(root.rad) * root.reach
        GradientStop { position: root.stopAt(0); color: root.stopColor(0) }
        GradientStop { position: root.stopAt(1); color: root.stopColor(1) }
        GradientStop { position: root.stopAt(2); color: root.stopColor(2) }
        GradientStop { position: root.stopAt(3); color: root.stopColor(3) }
      }
      PathSvg {
        path: root.roundRect(0, 0, root.width, root.height, root.radius) + " "
          + root.roundRect(root.borderWidth, root.borderWidth, root.width - 2 * root.borderWidth,
                           root.height - 2 * root.borderWidth, Math.max(0, root.radius - root.borderWidth))
      }
    }
  }
}
