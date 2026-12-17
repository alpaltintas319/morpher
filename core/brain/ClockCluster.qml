import QtQuick 6.11
import QtQuick.Effects
import "../../Island"
import "../compositor"

// Clock (collapsed) + hover row:
//  - collapsed: centered clock only.
//  - hover: clock fades out; date alone on the left, workspace pills on the
//    right. Pills: occupied = white + glow, empty = grey. The focused pill is
//    slightly bigger and the gaps next to it open up while the outer gaps
//    squeeze (row width stays fixed). One spring-animated `focusPos` drives
//    all of it, so switching 1 -> 4 flows through 2 and 3.
Item {
  id: root
  required property var panel
  anchors.fill: parent

  readonly property bool hoverContext: root.panel.hovering && root.panel.openCard === "" && !root.panel.showingAlert && !root.panel.expanded && !root.panel.trayMenuOpen
    && !root.panel.inputOpen && !root.panel.cardActive && !root.panel.showingPreview && !root.panel.showingOsd && !root.panel.showingBrief
  readonly property bool collapsedContext: !root.panel.hovering && root.panel.openCard === "" && !root.panel.showingAlert && !root.panel.expanded && !root.panel.trayMenuOpen
    && !root.panel.inputOpen && !root.panel.cardActive && !root.panel.showingPreview && !root.panel.showingOsd && !root.panel.showingBrief
  // Workspace switch while collapsed: island keeps its collapsed
  // size, clock fades out, pills fade in where the clock was and the focus
  // bulge springs old -> new; NotchWindow's badge timer (1.5 s) ends it.
  readonly property bool wsFlash: root.collapsedContext && root.panel.showingWorkspaceBadge
  // pointer on the clock next to an activity: same swap, same
  // size: the running job's % / "Failed", or the pills when there is no job
  readonly property bool peek: root.collapsedContext && root.panel.clockHover && !root.wsFlash
  readonly property bool jobPeek: root.peek && root.panel.edge.active
  readonly property bool pillsAtClock: root.wsFlash || (root.peek && !root.panel.edge.active)
  readonly property bool clockShown: root.collapsedContext && !root.wsFlash && !root.peek
  // where the clock's center is (collapsed center, or left-half center when split)
  readonly property real clockCenterX: (1 - root.panel.splitAmt) * (root.width / 2) + root.panel.splitAmt * (root.width / 4 + 6)
  Connections {
    target: Compositor
    function onFocusedWorkspaceIdChanged() {
      if (Compositor.focusedWorkspaceId > 0) root.panel.showWorkspaceBadge(Compositor.focusedWorkspaceId)
    }
  }

  // Island size while hovering (NotchWindow reads these).
  readonly property real sideMargin: 18
  readonly property real rowGap: 44
  readonly property real hoverWidthWanted: Math.ceil(sideMargin * 2 + clockDate.implicitWidth + rowGap + pills.rowWidth
    + (root.panel.edge.active ? jobLabel.implicitWidth + 18 : 0))
  readonly property real hoverHeightWanted: 36

  Text {
    textFormat: Text.PlainText
    id: clock
    visible: opacity > 0.01
    // strip: slot clockP (0 = left half, -1 = scrolled out left)
    property real baseOpacity: root.clockShown ? 1 : 0
    Behavior on baseOpacity { NumberAnimation { duration: root.clockShown ? 220 : 120; easing.type: Easing.OutCubic } }
    opacity: clock.baseOpacity * root.panel.strip.posFade(root.panel.strip.clockP)
    scale: root.wsFlash || root.peek ? IslandStyle.popFrom : 1
    Behavior on scale { IslandPop {} }
    color: "white"
    font.family: IslandStyle.font
    font.weight: Font.Medium
    font.pixelSize: 15
    property string currentTime: ""
    property string currentDate: ""
    text: currentTime
    // centered in the left part when the island is split (divider)
    // split: slides from centered to the left part (divider at center)
    // centered in the left half (body 12..W-12 -> left-half center W/4 + 6)
    x: (1 - root.panel.splitAmt) * ((root.width - width) / 2) + root.panel.splitAmt * (root.panel.strip.slotX(root.panel.strip.clockP) - width / 2)
    y: (root.height - height) / 2   // follows the island (27, or 36 when split)

    Timer {
      interval: 1000
      running: true
      repeat: true
      triggeredOnStart: true
      onTriggered: {
        clock.currentTime = Qt.formatDateTime(new Date(), "hh:mm AP")
        clock.currentDate = Qt.formatDateTime(new Date(), "ddd, MMM d")
      }
    }
  }

  // ---- hover: date on the left ----
  Text {
    textFormat: Text.PlainText
    id: clockDate
    visible: opacity > 0.01
    opacity: root.hoverContext ? 1 : 0
    scale: root.hoverContext ? 1 : IslandStyle.popFrom
    Behavior on opacity { IslandFade { shown: root.hoverContext } }
    Behavior on scale { IslandPop {} }
    color: "white"
    font.family: IslandStyle.font
    font.weight: Font.Medium
    font.pixelSize: IslandStyle.sizeNormal
    x: root.sideMargin
    anchors.verticalCenter: parent.verticalCenter
    text: clock.currentDate
  }

  // ---- long job: % or "Failed"; click = go to its window ----
  Text {
    textFormat: Text.PlainText
    id: jobLabel
    readonly property bool shown: (root.hoverContext && root.panel.edge.active) || root.jobPeek
    // keeps its last text and place while it fades out
    property string lastText: ""
    property bool lastFailed: false
    property bool atClock: false
    function sync() {
      if (root.panel.edge.active) { jobLabel.lastText = root.panel.edge.label; jobLabel.lastFailed = root.panel.edge.failed }
      if (jobLabel.shown) jobLabel.atClock = root.jobPeek
    }
    onShownChanged: jobLabel.sync()
    Connections { target: root.panel.edge; function onLabelChanged() { jobLabel.sync() } }
    text: jobLabel.lastText
    color: jobLabel.lastFailed ? "#ff3b3b" : root.panel.glowColor
    font.family: IslandStyle.font
    font.weight: Font.DemiBold
    font.pixelSize: 15
    font.features: { "tnum": 1 }
    visible: opacity > 0.01
    opacity: jobLabel.shown ? 1 : 0
    scale: jobLabel.shown ? 1 : IslandStyle.popFrom
    Behavior on opacity { IslandFade { shown: jobLabel.shown } }
    Behavior on scale { IslandPop {} }
    x: jobLabel.atClock ? root.clockCenterX - width / 2
      : (clockDate.x + clockDate.width + root.width - root.sideMargin - pills.rowWidth - width) / 2
    anchors.verticalCenter: parent.verticalCenter
    MouseArea {
      anchors.fill: parent
      anchors.margins: -10
      enabled: jobLabel.shown
      onClicked: root.panel.edge.jump()
    }
  }

  // ---- hover: workspace pills on the right ----
  Item {
    id: pills
    readonly property int count: 5
    readonly property real pillW: 4
    readonly property real pillH: 12
    readonly property real growW: 1.5     // focused pill: +1.5 px wide
    readonly property real growH: 4       // focused pill: +4 px tall
    readonly property real baseGap: 9
    readonly property real gapBias: 0.35  // ~2 px wider gaps next to focus
    readonly property real rowWidth: count * pillW + (count - 1) * baseGap + growW

    readonly property int focusedId: Compositor.focusedWorkspaceId || 1
    readonly property bool focusInRow: focusedId >= 1 && focusedId <= count
    // Spring-animated, fractional "where the focus is" (0-based index) and
    // how strong the bulge is (0 when focused ws is outside 1..5).
    property real focusPos: focusInRow ? focusedId - 1 : 0
    property real focusAmt: focusInRow ? 1 : 0
    Behavior on focusPos { IslandSpring { epsilon: 0.002 } }
    Behavior on focusAmt { IslandSpring { epsilon: 0.002 } }

    function weight(i) { return Math.max(0, 1 - Math.abs(i - focusPos)) * focusAmt }
    function wOf(i) { return pillW + growW * weight(i) }
    function hOf(i) { return pillH + growH * weight(i) }
    // Gaps share whatever width the pills leave; gaps near the focus get a
    // bigger share, so the outer ones squeeze.
    readonly property var layoutX: {
      let pillsW = 0
      for (let i = 0; i < count; i++) pillsW += wOf(i)
      const raw = []
      let rawSum = 0
      for (let j = 0; j < count - 1; j++) {
        const d = Math.abs(j + 0.5 - focusPos)
        const r = 1 + gapBias * Math.max(0, 1 - d / 1.5) * focusAmt
        raw.push(r)
        rawSum += r
      }
      const gapTotal = rowWidth - pillsW
      const xs = []
      let x = 0
      for (let i = 0; i < count; i++) {
        xs.push(x)
        x += wOf(i) + (i < count - 1 ? gapTotal * raw[i] / rawSum : 0)
      }
      return xs
    }

    width: rowWidth
    height: pillH + growH
    // hover: right side; workspace flash: where the clock sits
    // Remember where they were shown: fading out after a ws flash they must
    // stay in the clock's slot, not jump to the hover spot on the right and
    // fade out over the music/timer. Hover moves them back right.
    property bool atClock: false
    Connections {
      target: root
      function onPillsAtClockChanged() { if (root.pillsAtClock) pills.atClock = true }
      function onHoverContextChanged() { if (root.hoverContext) pills.atClock = false }
    }
    x: pills.atClock ? root.clockCenterX - width / 2 : root.width - root.sideMargin - width
    anchors.verticalCenter: parent.verticalCenter
    visible: opacity > 0.01
    readonly property bool shown: root.hoverContext || root.pillsAtClock
    opacity: shown ? 1 : 0
    scale: shown ? 1 : IslandStyle.popFrom
    Behavior on opacity { IslandFade { shown: pills.shown } }
    Behavior on scale { IslandPop {} }

    Repeater {
      model: pills.count
      delegate: Item {
        id: wsSlot
        required property int index
        readonly property int wsNum: index + 1
        readonly property bool hasWindow: Compositor.windowCount(wsSlot.wsNum) > 0

        x: pills.layoutX[index]
        width: pills.wOf(index)
        height: pills.height

        Glow {
          target: pill
          anchors.fill: pill
          color: root.panel.glowColor
          strength: wsSlot.hasWindow ? root.panel.glowStrength : 0
          Behavior on strength { NumberAnimation { duration: 250 } }
        }
        Rectangle {
          id: pill
          anchors.centerIn: parent
          width: parent.width
          height: pills.hOf(wsSlot.index)
          radius: width / 2
          color: wsSlot.hasWindow ? root.panel.glowColor : "#999"
          Behavior on color { ColorAnimation { duration: 250 } }

        }

        MouseArea {
          anchors.fill: parent
          anchors.margins: -4
          onClicked: Compositor.focusWorkspace(wsSlot.wsNum)
        }
      }
    }
  }
}
