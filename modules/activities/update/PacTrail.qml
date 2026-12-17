import QtQuick 6.11
import QtQuick.Shapes
import "../../../Island"

// Update progress as Pac-Man: he moves left to right with the progress and
// eats the dots on his way. While the packages download he isn't there yet:
// the dots wait and the four ghosts run over them, left to right, in a loop.
//   chewing  = packages are going in, or the hooks at the end run
//   standing = nothing finished for 10 s (one big package, or stuck)
//   ghost    = the update failed: it comes in from the far right, wipes the
//              number and the dots as it passes, Pac-Man dies where he
//              stands and the ghost stops there
// Cheap on purpose: every shape and its glow is drawn once, then only moved
// and turned. Used small in the strip and large in the card.
Item {
  id: root
  required property UpdateData updates
  property real glowStrength: 1
  property bool big: false
  // his own arcade colors, not the theme: lemon, to differ from the reminder yellow
  readonly property color pacColor: "#ffe600"
  readonly property color dotColor: "#ffb8ae"

  // follows the data only while there is an update, so fading out keeps the look
  property string phase: "run"
  property real goal: 0
  property real lastBite: 0              // ms: a new package or a new phase
  property real failedAt: 0
  function follow() {
    if (!root.updates.active) return
    if (root.updates.phase === "fail" && !root.failed) root.failedAt = Date.now()
    root.phase = root.updates.phase
    root.goal = root.updates.phase === "hooks" ? 1 : root.updates.frac
  }
  Component.onCompleted: { root.lastBite = Date.now(); root.follow(); root.shownAt = root.goal }
  Connections {
    target: root.updates
    function onPhaseChanged() { if (root.updates.phase === "run" || root.updates.phase === "download") root.shownAt = 0; root.lastBite = Date.now(); root.follow() }
    function onDoneChanged() { root.lastBite = Date.now(); root.follow() }
    function onTotalChanged() { root.follow() }
  }

  property real shownAt: 0               // eased progress, 0 to 1
  property real mouth: 0                 // 0 shut, 1 wide open
  property real lastTick: 0
  property real failTime: 0              // seconds since the failure
  // the ghost runs from `reach` px right of the trail (over the number) to
  // him. It starts behind the black body's edge (`edge` px further), already
  // running; the parent clips there, like looking through a window.
  // UpdateData's end timer must outlast the run and the death together.
  property real reach: 0
  property real edge: 0
  readonly property real runFor: 0.9
  readonly property real dieAt: 0.2 + root.runFor
  readonly property real ghostStop: Math.min(root.width - root.radius, root.pacX + root.radius * 1.5)
  readonly property real ghostStart: root.width + root.reach + root.edge + root.radius
  readonly property real ghostX: !root.failed ? root.ghostStart
    : root.ghostStart + (root.ghostStop - root.ghostStart) * Math.max(0, Math.min(1, (root.failTime - 0.2) / root.runFor))
  // everything right of this is wiped (the parents cut their number with it)
  readonly property real wipeX: root.failed && !root.updates.dlFail ? root.ghostX : 1e6
  readonly property real dying: root.failed ? Math.max(0, root.failTime - root.dieAt) : 0     // seconds
  Timer {
    interval: root.failed ? 16 : 50
    repeat: true
    running: root.visible && root.updates.active
    onRunningChanged: root.lastTick = Date.now()
    onTriggered: {
      const now = Date.now(), dt = Math.min(0.1, (now - root.lastTick) / 1000)
      root.lastTick = now
      root.shownAt += (root.goal - root.shownAt) * (1 - Math.exp(-7 * dt))
      const chewing = root.phase === "hooks" || (root.phase === "run" && now - root.lastBite < 10000)
      const open = chewing ? Math.abs(Math.cos(now / 1000 * 9)) : 0.12
      root.mouth += (open - root.mouth) * Math.min(1, dt * 25)
      root.failTime = root.failed ? (now - root.failedAt) / 1000 : 0
    }
  }

  readonly property bool failed: root.phase === "fail" || root.phase === "failed"
  readonly property bool downloading: root.phase === "download"
  // the download's look: also while a failed download plays its last lap
  readonly property bool dlLook: root.downloading || root.updates.dlFail
  readonly property real radius: root.big ? 8 : 7
  readonly property real pacX: root.radius + 1 + root.shownAt * (root.width - 2 * root.radius - 2)
  readonly property real step: root.big ? 13 : 10

  // dots, counted from the right end; the first one is the power pellet
  Repeater {
    model: Math.max(0, Math.floor((root.width - 3 - root.radius) / root.step) + 1)
    delegate: Rectangle {
      required property int index
      readonly property real centerX: root.width - 3 - index * root.step
      readonly property bool pellet: index === 0
      // while downloading he isn't there: the whole trail has its dots
      visible: (root.dlLook || centerX > root.pacX + root.radius * 0.75) && centerX < root.wipeX
      width: pellet ? 5.2 : 3
      height: width
      radius: width / 2
      x: centerX - width / 2
      y: (root.height - height) / 2
      color: root.dotColor
      // the last lap of a failed download takes the dots away
      opacity: (pellet ? 1 : 0.75) * (parade.last ? Math.max(0, 1 - parade.s / parade.outAt) : 1)
    }
  }

  // Pac-Man is two half discs; turning them apart opens the mouth
  component Half: Shape {
    id: half
    property bool lower: false
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      strokeWidth: -1
      fillColor: root.pacColor
      startX: 0
      startY: root.radius
      PathArc {
        x: root.radius * 2
        y: root.radius
        radiusX: root.radius
        radiusY: root.radius
        direction: half.lower ? PathArc.Counterclockwise : PathArc.Clockwise
      }
    }
  }
  Item {
    id: pac
    x: root.pacX - root.radius
    y: (root.height - height) / 2
    width: root.radius * 2
    height: width
    // arcade death: the mouth opens all the way (0.4 s), then he folds up
    readonly property real gape: Math.min(1, root.dying / 0.4)
    readonly property real gone: Math.max(0, Math.min(1, (root.dying - 0.35) / 0.25))
    readonly property real jaw: 2 + root.mouth * 36 + pac.gape * (84 - root.mouth * 36)
    scale: 1 - pac.gone
    visible: pac.gone < 1 && !root.dlLook
    Glow { anchors.fill: core; target: core; color: root.pacColor; strength: 0.6 * root.glowStrength }
    // black core: gives the glow its shape and fills the open mouth with black
    Rectangle { id: core; anchors.fill: parent; anchors.margins: 0.5; radius: width / 2; color: "#000000" }
    Half { rotation: -pac.jaw }
    Half { lower: true; rotation: pac.jaw }
  }

  // the download: from behind the left edge of the black body (`edge` px left
  // of the trail) to behind the right one (`reach` + `edge` px right of it).
  // Red walks last. If the download dies, the lap that runs ends, then one
  // last lap: red, "Failed" and a second red stop where the strip's "Failed"
  // stands (with `word`; the card has no word, there all walk out), the
  // others walk on and leave.
  property bool word: false
  property bool drives: false             // the strip's trail tells the data when it stands
  Item {
    id: parade
    anchors.fill: parent
    readonly property bool on: root.dlLook && root.updates.active
    visible: parade.on
    readonly property var colors: ["#ffb8ff", "#00e5ff", "#ffb852", "#ff2a2a"]
    readonly property real size: root.radius - 1
    readonly property real gap: 2 * parade.size + 14
    readonly property real from: -root.edge - 2 * parade.size
    readonly property real lap: root.width + root.reach + 2 * root.edge + 2 * parade.size + 4 * parade.gap
    readonly property real speed: 100       // px per second
    property real pos: 0
    property real lastAt: -1                // pos where the last lap starts, -1 = none yet
    readonly property bool last: parade.lastAt >= 0 && parade.pos >= parade.lastAt
    readonly property real s: parade.pos - parade.lastAt
    // where "Failed" stands: as UpdateActivity's ending draws it
    readonly property real side: failWord.width / 2 + 8 + parade.size
    readonly property real redStop: root.width / 2 + parade.side
    readonly property real redCenter: parade.last
      ? Math.min(parade.from + parade.size + parade.s - 3 * parade.gap, root.word ? parade.redStop : 1e6) : 0
    readonly property real outAt: root.width + root.reach + 2 * root.edge + 2 * parade.size + (root.word ? 0 : 3 * parade.gap)
    readonly property bool stands: parade.last && parade.s > Math.max(parade.outAt, parade.redStop - parade.from + 3 * parade.gap) + 15
    onOnChanged: if (parade.on && !root.updates.dlFail) { parade.pos = 0; parade.lastAt = -1 }
    Connections {
      target: root.updates
      function onDlFailChanged() {
        if (root.updates.dlFail && parade.lastAt < 0) parade.lastAt = Math.ceil(parade.pos / parade.lap) * parade.lap
      }
    }
    Component.onCompleted: if (root.updates.dlFail) parade.lastAt = 0
    onStandsChanged: if (parade.stands && root.drives) root.updates.settleFail()
    FrameAnimation {
      running: parade.on && !parade.stands
      onTriggered: parade.pos += Math.min(0.1, frameTime) * parade.speed
    }
    Repeater {
      model: 4
      Ghost {
        required property int index
        readonly property bool red: index === 3
        readonly property bool halted: red && root.word && parade.last && parade.redCenter >= parade.redStop
        glowStrength: root.glowStrength
        size: parade.size
        color: parade.colors[index]
        look: halted ? -1 : 1
        x: parade.last ? (red ? parade.redCenter - parade.size : parade.from + parade.s - index * parade.gap)
          : parade.from + (parade.pos - index * parade.gap + parade.lap) % parade.lap
        y: (root.height - height) / 2 + (halted ? 0 : Math.sin(parade.pos / 6 + index) * 0.8)
      }
    }
    Text {
      id: failWord
      visible: root.word && parade.last
      x: parade.redCenter - parade.side - width / 2
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: "Failed"
      color: IslandStyle.alert
      font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold }
    }
    Ghost {
      visible: root.word && parade.last
      glowStrength: root.glowStrength
      size: parade.size
      look: 1
      x: parade.redCenter - 2 * parade.side - parade.size
      readonly property bool halted: parade.redCenter >= parade.redStop
      y: (root.height - height) / 2 + (halted ? 0 : Math.sin(parade.pos / 6 + 4) * 0.8)
    }
  }

  Ghost {
    id: ghost
    glowStrength: root.glowStrength
    size: root.radius - 1
    look: -1
    visible: root.failed && !root.updates.dlFail
    x: root.ghostX - ghost.size
    // bobs while it runs
    y: (root.height - height) / 2 + (root.failTime < root.dieAt ? Math.sin(root.failTime * 16) * 0.8 : 0)
  }
}
