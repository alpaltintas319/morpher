import QtQuick 6.11
import QtQuick.Layouts
import QtQuick.Shapes
import "../../../Island"

// The card of both speed tests (internet, disk): two gauges side by side,
// a title above, "Run Again" and any error below. Each gauge is a 270° arc
// open at the bottom, with a tick ring, an accent arc + needle that glow and
// the figure in the middle. On open both needles swing to full scale and
// back, then follow the readings. Esc / click outside closes, Enter re-runs.
HostedCard {
  id: card

  required property bool running
  required property string leftLabel
  required property string rightLabel
  property string unit: "Mbps"
  property string title: ""
  property string runAgainTooltip: "Measure again"
  property real leftValue: 0
  property real rightValue: 0
  property bool leftLive: false
  property bool rightLive: false
  property string error: ""
  property bool open: false
  // full-scale values the gauges step through, smallest first
  property var scaleStops: [100, 250, 500, 1000, 2500, 5000, 10000]
  property real fullScale: scaleStops[0]
  signal runAgainRequested()

  readonly property int pad: 14
  readonly property real boxWidth: 520
  readonly property color accent: ThemeColors.notchAccent
  readonly property color dim: Qt.rgba(1, 1, 1, 0.55)

  opened: open
  cardItem: keyCatcher
  cardWidth: boxWidth
  cardHeight: column.implicitHeight + pad * 2

  // One scale for both gauges: a reading past 92 % of it moves it up.
  function fitScale(value) {
    var stop = scaleStops.find(s => value <= s * 0.92)
    if (stop === undefined) fullScale = scaleStops[scaleStops.length - 1]
    else if (stop > fullScale) fullScale = stop
  }
  onRunningChanged: if (running) fullScale = scaleStops[0]
  onScaleStopsChanged: fullScale = scaleStops[0]
  onLeftValueChanged: fitScale(leftValue)
  onRightValueChanged: fitScale(rightValue)
  Behavior on fullScale { NumberAnimation { duration: 400; easing.type: Easing.OutCubic } }

  // false right after opening, so the content pops in
  property bool shownIn: false
  onOpenChanged: {
    shownIn = false
    if (open) Qt.callLater(popIn)
  }
  function popIn() {
    if (!open) return
    shownIn = true
    keyCatcher.forceActiveFocus()
    leftGauge.swing()
    rightGauge.swing()
  }

  Item {
    id: keyCatcher
    anchors.fill: parent
    focus: true
    Keys.onEscapePressed: card.closeRequested()
    Keys.onReturnPressed: if (!card.running) card.runAgainRequested()
    Keys.onEnterPressed: if (!card.running) card.runAgainRequested()

    Item {
      width: card.boxWidth
      height: column.implicitHeight + card.pad * 2
      anchors.horizontalCenter: parent.horizontalCenter
      clip: true

      // swallow clicks so they don't count as "outside"
      MouseArea { anchors.fill: parent }

      ColumnLayout {
        id: column
        x: card.pad
        y: card.pad
        width: card.boxWidth - card.pad * 2
        spacing: IslandStyle.space(16)
        opacity: card.shownIn ? 1 : 0
        scale: card.shownIn ? 1 : IslandStyle.popFrom
        Behavior on opacity { IslandFade { shown: card.shownIn } }
        Behavior on scale { IslandPop { } }

        Caption {
          visible: card.title !== ""
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignHCenter
          text: card.title.toUpperCase()
          font.letterSpacing: 2
        }

        Row {
          Layout.alignment: Qt.AlignHCenter
          spacing: IslandStyle.space(48)
          Gauge { id: leftGauge; label: card.leftLabel; value: card.leftValue; live: card.leftLive }
          Gauge { id: rightGauge; label: card.rightLabel; value: card.rightValue; live: card.rightLive }
        }

        // hidden by opacity, not visible, so the layout holds still during a run
        SubButton {
          Layout.alignment: Qt.AlignHCenter
          text: "Run Again"
          tooltipText: card.runAgainTooltip
          bordered: true
          enabled: !card.running
          opacity: card.running ? 0 : 1
          foreground: "white"
          fontFamily: IslandStyle.font
          fontSize: IslandStyle.panelText.bodySmall
          horizontalPadding: IslandStyle.space(14)
          verticalPadding: IslandStyle.space(4)
          onClicked: card.runAgainRequested()
          Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        }

        Text {
          visible: card.error !== ""
          Layout.fillWidth: true
          Layout.maximumWidth: IslandStyle.space(440)
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          textFormat: Text.PlainText
          text: card.error
          color: "#ff6b6b"
          font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.bodySmall }
        }
      }
    }
  }

  // small bold dim text: title, unit, gauge label
  component Caption: Text {
    textFormat: Text.PlainText
    color: card.dim
    font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.caption; bold: true }
  }

  // an arc of the gauge circle, from its start angle
  component GaugeArc: Shape {
    id: arc
    property real span: 270
    property color stroke: "transparent"
    required property Item owner
    anchors.fill: parent
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
      strokeWidth: arc.owner.thickness
      strokeColor: arc.stroke
      fillColor: "transparent"
      capStyle: ShapePath.RoundCap
      PathAngleArc {
        centerX: arc.owner.width / 2
        centerY: arc.owner.height / 2
        radiusX: arc.owner.radius
        radiusY: arc.owner.radius
        startAngle: arc.owner.from
        sweepAngle: arc.span
      }
    }
  }

  // Angles: 0° at 3 o'clock, clockwise; from 135° round 270°, leaving the
  // bottom quarter for the label. `needle` drives arc, needle and figure;
  // during the opening swing the figure keeps the real value.
  component Gauge: Item {
    id: gauge
    required property string label
    required property real value
    required property bool live

    readonly property real size: IslandStyle.space(210)
    readonly property real from: 135
    readonly property real span: 270
    readonly property int tickCount: 46
    readonly property real thickness: IslandStyle.space(4)
    readonly property real radius: size / 2 - thickness
    property real needle: 0
    readonly property real figure: swinging.running ? value : needle
    readonly property real share: card.fullScale > 0 ? Math.max(0, Math.min(1, needle / card.fullScale)) : 0
    readonly property real needleAngle: from + share * span - 270

    width: size
    height: size
    // the gauge not measured yet is dimmed
    opacity: live || value > 0 ? 1 : 0.5
    Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }

    // readings arrive about once a second; glide between them
    Behavior on needle {
      enabled: !swinging.running
      NumberAnimation { duration: 600; easing.type: Easing.OutCubic }
    }
    onValueChanged: if (!swinging.running) needle = value

    function swing() { swinging.restart() }
    SequentialAnimation {
      id: swinging
      NumberAnimation { target: gauge; property: "needle"; to: card.fullScale; duration: 550; easing.type: Easing.InOutCubic }
      NumberAnimation { target: gauge; property: "needle"; to: 0; duration: 650; easing.type: Easing.OutCubic }
      onFinished: gauge.needle = gauge.value
    }

    GaugeArc { owner: gauge; stroke: Qt.rgba(1, 1, 1, 0.10) }

    Repeater {
      model: gauge.tickCount
      Item {
        required property int index
        readonly property bool big: index % 5 === 0
        anchors.fill: parent
        rotation: gauge.from + index / (gauge.tickCount - 1) * gauge.span - 270
        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          y: gauge.thickness * 2 + (parent.big ? 0 : IslandStyle.space(2))
          width: parent.big ? Math.max(2, IslandStyle.space(2)) : 1
          height: IslandStyle.space(parent.big ? 10 : 6)
          radius: width / 2
          color: parent.big ? Qt.rgba(1, 1, 1, 0.3) : IslandStyle.fill
        }
      }
    }

    Loader {
      anchors.fill: lit
      active: gauge.share > 0.004
      sourceComponent: Glow { target: lit; color: card.accent; strength: gauge.live ? 1 : 0.7 }
    }

    // what glows: the value arc and the needle
    Item {
      id: lit
      anchors.fill: parent
      GaugeArc { owner: gauge; span: gauge.span * gauge.share; stroke: gauge.share > 0.004 ? card.accent : "transparent" }
      Item {
        anchors.fill: parent
        rotation: gauge.needleAngle
        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          y: gauge.thickness * 2 + IslandStyle.space(10)
          width: Math.max(2, IslandStyle.space(3))
          height: gauge.size * 0.32
          radius: width / 2
          gradient: Gradient {
            GradientStop { position: 0.0; color: card.accent }
            GradientStop { position: 0.55; color: card.accent }
            GradientStop { position: 1.0; color: "transparent" }
          }
        }
      }
    }

    Column {
      anchors { horizontalCenter: parent.horizontalCenter; top: parent.verticalCenter; topMargin: IslandStyle.space(14) }
      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        // the system's number format; one decimal under 10
        text: gauge.figure.toLocaleString(Qt.locale(), 'f', gauge.figure < 10 ? 1 : 0)
        color: "white"
        font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.display; bold: true }
      }
      Caption {
        anchors.horizontalCenter: parent.horizontalCenter
        text: card.unit
        font.bold: false
      }
    }

    Caption {
      anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
      text: gauge.label
      font.letterSpacing: 1.5
    }
  }
}
