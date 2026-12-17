import QtQuick 6.11
import QtQuick.Shapes
import ".."

// Progress line on the notch's own outline: from where the
// left concave corner meets the screen edge, around the bottom, to the same
// spot on the right. Not an activity: it lies above everything in the island
// and follows every size the notch morphs to.
//   running  fills left -> right (0.5 = bottom center)
//   no %     a short piece travels back and forth
//   done     fills, glows brighter, drains from the bottom center to both ends
//   failed   all of it red, pulsing until the user clicks "Failed"
// State comes from JobData (root.panel.edge); the outline = NotchShape.qml.
Item {
  id: root
  required property var panel
  readonly property var jobs: root.panel.edge
  readonly property string look: root.jobs.look          // "" | run | busy | done | fail
  property real topRadius: IslandStyle.topRadius
  property real bottomRadius: IslandStyle.bottomRadius
  readonly property color lineColor: root.look === "fail" ? "#ff3b3b" : root.panel.glowColor

  // visible parts of the path, 0..1: A = [a0, a1], B = [b0, 1]
  property real a0: 0
  property real a1: 0
  property real b0: 1
  property real boost: 0                                   // 0..1, the bright finish
  property real shown: 0
  visible: root.shown > 0.01
  opacity: root.shown * (root.look === "fail" ? breath.value : 1)

  Breath { id: breath; low: 0.3; running: root.look === "fail" }

  function apply() {
    finish.stop(); sweep.stop(); fadeOut.stop()
    if (root.look === "") { if (root.shown > 0) fadeOut.restart(); return }
    if (root.look !== "done") root.boost = root.look === "fail" ? 0.6 : 0
    root.b0 = 1
    root.shown = 1
    if (root.look === "run") { root.a0 = 0; fill.to = root.jobs.frac; fill.restart() }
    else if (root.look === "busy") { fill.stop(); sweep.restart() }
    else if (root.look === "fail") { fill.stop(); root.a0 = 0; root.a1 = 1 }
    else { fill.stop(); finish.restart() }
  }
  onLookChanged: root.apply()
  Connections {
    target: root.jobs
    function onFracChanged() { if (root.look === "run") { fill.to = root.jobs.frac; fill.restart() } }
  }
  NumberAnimation { id: fill; target: root; property: "a1"; duration: 350; easing.type: Easing.OutCubic }
  NumberAnimation {
    id: fadeOut; target: root; property: "shown"; to: 0; duration: 250
    onFinished: { root.a0 = 0; root.a1 = 0; root.b0 = 1; root.boost = 0 }
  }
  SequentialAnimation {
    id: sweep
    loops: Animation.Infinite
    ScriptAction { script: { root.a0 = 0; root.a1 = 0.16 } }
    ParallelAnimation {
      NumberAnimation { target: root; property: "a0"; from: 0; to: 0.84; duration: 1900; easing.type: Easing.InOutSine }
      NumberAnimation { target: root; property: "a1"; from: 0.16; to: 1; duration: 1900; easing.type: Easing.InOutSine }
    }
    ParallelAnimation {
      NumberAnimation { target: root; property: "a0"; from: 0.84; to: 0; duration: 1900; easing.type: Easing.InOutSine }
      NumberAnimation { target: root; property: "a1"; from: 1; to: 0.16; duration: 1900; easing.type: Easing.InOutSine }
    }
  }
  SequentialAnimation {
    id: finish
    ParallelAnimation {
      NumberAnimation { target: root; property: "a0"; to: 0; duration: 350; easing.type: Easing.OutCubic }
      NumberAnimation { target: root; property: "a1"; to: 1; duration: 350; easing.type: Easing.OutCubic }
    }
    NumberAnimation { target: root; property: "boost"; to: 1; duration: 260; easing.type: Easing.OutCubic }
    PauseAnimation { duration: 450 }
    ScriptAction { script: { root.a1 = 0.5; root.b0 = 0.5 } }
    ParallelAnimation {
      NumberAnimation { target: root; property: "a1"; to: 0; duration: 1100; easing.type: Easing.InOutCubic }
      NumberAnimation { target: root; property: "b0"; to: 1; duration: 1100; easing.type: Easing.InOutCubic }
      NumberAnimation { target: root; property: "boost"; to: 0.4; duration: 1100 }
    }
    ScriptAction { script: { root.shown = 0; root.boost = 0; root.jobs.finished() } }
  }

  Glow { target: line; anchors.fill: line; color: root.lineColor; strength: 0.75 + 0.25 * root.boost }
  // the bright finish / failure: a second glow on top
  Glow { target: line; anchors.fill: line; color: root.lineColor; strength: root.boost; visible: root.boost > 0.01 }

  // FIXED size, only the path inside follows the island: MultiEffect keeps its
  // old padding when its source is resized (drew 3 shifted outlines).
  Item {
    id: line
    width: 920                           // widest card (wallpaper picker, 774) + spring overshoot + glow
    height: root.panel.implicitHeight + 8
    x: (root.width - width) / 2
    y: -4                                // room for the stroke's outer half
    layer.enabled: root.visible
    layer.smooth: true
    Shape {
      x: -line.x
      y: 4
      width: root.width
      height: root.height
      preferredRendererType: Shape.CurveRenderer
      EdgePath { trim.start: root.a0; trim.end: root.a1; on: root.a1 - root.a0 > 0.002 }
      EdgePath { trim.start: root.b0; trim.end: 1; on: root.b0 < 0.998 }
    }
  }

  component EdgePath: ShapePath {
    id: ep
    property bool on: true
    readonly property real w: root.width
    readonly property real h: root.height
    readonly property real t: root.topRadius
    readonly property real b: root.bottomRadius
    strokeWidth: 2 + 0.8 * root.boost
    strokeColor: ep.on ? root.lineColor : "transparent"
    fillColor: "transparent"
    capStyle: ShapePath.RoundCap
    startX: 0; startY: 0
    PathArc { x: ep.t; y: ep.t; radiusX: ep.t; radiusY: ep.t; direction: PathArc.Clockwise }
    PathLine { x: ep.t; y: ep.h - ep.b }
    PathArc { x: ep.t + ep.b; y: ep.h; radiusX: ep.b; radiusY: ep.b; direction: PathArc.Counterclockwise }
    PathLine { x: ep.w - ep.t - ep.b; y: ep.h }
    PathArc { x: ep.w - ep.t; y: ep.h - ep.b; radiusX: ep.b; radiusY: ep.b; direction: PathArc.Counterclockwise }
    PathLine { x: ep.w - ep.t; y: ep.t }
    PathArc { x: ep.w; y: 0; radiusX: ep.t; radiusY: ep.t; direction: PathArc.Clockwise }
  }
}
