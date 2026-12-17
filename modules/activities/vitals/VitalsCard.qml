import QtQuick 6.11
import "../../../Island"

// Five live traces with their numbers. A click on a row shows its top
// process on the bottom line.
Card {
  id: root
  required property VitalsData vitals
  wantedWidth: 484
  padY: 14
  readonly property int headHeight: 24
  readonly property int labelWidth: 48
  readonly property int numberWidth: 100
  readonly property int rowsHeight: 144
  readonly property var rows: [
    { key: "cpu", label: "CPU", y: 0, h: 32 },
    { key: "gpu", label: "GPU", y: 34, h: 26 },
    { key: "ram", label: "RAM", y: 62, h: 26 },
    { key: "net", label: "NET", y: 90, h: 26 },
    { key: "bat", label: "BAT", y: 118, h: 26 }
  ]
  contentHeight: root.headHeight + root.rowsHeight + 22

  function number(key) {
    const v = root.vitals
    if (key === "cpu") return Math.round(v.cpu) + "%  " + Math.round(v.temp) + "°"
    if (key === "gpu") return !v.gpuAwake ? "asleep" : v.gpuKnown ? Math.round(v.gpu) + "%  " + Math.round(v.gpuTemp) + "°" : "awake"
    if (key === "ram") return v.ramUsed.toFixed(1) + " / " + v.ramTotal.toFixed(1) + " GB"
    if (key === "net") return "↓ " + (v.netDown >= 1e6 ? (v.netDown / 1e6).toFixed(1) + " MB/s" : Math.round(v.netDown / 1e3) + " KB/s")
    if (!v.hasBattery) return "none"
    return v.batteryWatts < 0.1 ? "on AC" : (v.onBattery ? "−" : "+") + v.batteryWatts.toFixed(1) + " W"
  }

  // critical: a slow red flash over the whole island, inside its curves
  behind: Island {
    id: flash
    anchors.fill: parent
    fill: IslandStyle.alert
    opacity: 0
    SequentialAnimation on opacity {
      running: root.open && root.vitals.level === "crit"
      loops: Animation.Infinite
      NumberAnimation { from: 0.14; to: 0; duration: 960; easing.type: Easing.OutCubic }
      PauseAnimation { duration: 640 }
      onRunningChanged: if (!running) flash.opacity = 0
    }
  }

  Text {
    textFormat: Text.PlainText
    text: "Vitals"
    color: "#cfd2de"
    font { family: IslandStyle.font; pixelSize: IslandStyle.sizeCardTitle; weight: Font.DemiBold }
  }
  Text {
    anchors.right: parent.right
    textFormat: Text.PlainText
    text: root.vitals.level === "crit" ? "Critical · " + Math.round(root.vitals.temp) + "°C"
      : root.vitals.level === "warn" ? "Running hot · " + Math.round(root.vitals.temp) + "°C" : "Normal"
    color: root.vitals.color
    font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold; features: ({ "tnum": 1 }) }
  }

  Item {
    id: table
    y: root.headHeight
    width: parent.width
    height: root.rowsHeight

    Repeater {
      model: root.rows
      delegate: Rectangle {
        id: row
        required property var modelData
        x: -8
        y: row.modelData.y
        width: table.width + 16
        height: row.modelData.h
        radius: IslandStyle.radiusButton
        color: rowMouse.containsMouse || root.vitals.topKey === row.modelData.key ? "#12131a" : "transparent"
        Text {
          x: 8
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: row.modelData.label
          color: "#8b90a8"
          font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail; weight: Font.DemiBold }
        }
        Text {
          anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
          textFormat: Text.PlainText
          text: root.number(row.modelData.key)
          color: "#e6e8f2"
          font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold; features: ({ "tnum": 1 }) }
        }
        MouseArea {
          id: rowMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.vitals.askTop(row.modelData.key)
        }
      }
    }

    // the heartbeat has its own canvas: its glow turns orange / red with it
    Glow { anchors.fill: heartbeat; target: heartbeat; color: root.vitals.color; strength: 0.7 * root.panel.glowStrength }
    VitalsTrace {
      id: heartbeat
      vitals: root.vitals
      rows: [root.rows[0]]
      x: root.labelWidth
      width: table.width - root.labelWidth - root.numberWidth - 8
      height: root.rows[0].h
    }
    Glow { anchors.fill: others; target: others; color: root.vitals.okColor; strength: 0.7 * root.panel.glowStrength }
    VitalsTrace {
      id: others
      vitals: root.vitals
      rows: root.rows.slice(1)
      x: root.labelWidth
      width: heartbeat.width
      height: root.rowsHeight
    }
  }

  Text {
    anchors.bottom: parent.bottom
    textFormat: Text.PlainText
    text: root.vitals.topText !== "" ? root.vitals.topText : "Click a trace to see its top process"
    color: root.vitals.topText !== "" ? "#cfd2de" : "#7c8199"
    font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail }
  }
}
