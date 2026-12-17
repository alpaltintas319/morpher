import QtQuick 6.11
import "../../../Island"

// What is being captured and for how long, with a Stop button. A share has no
// Stop: it ends in the app that started it.
Card {
  id: root
  required property RecordingData recording
  signal stop()
  tint: IslandStyle.alert

  readonly property string detail: {
    const parts = []
    if (root.recording.showLive) parts.push("LIVE")
    if (root.recording.showLive && root.recording.shareApp) parts.push(root.recording.shareApp)
    if (root.recording.showRecording) parts.push("Recording", root.panel.fmtClock(root.recording.elapsed))
    return parts.join(" · ")
  }

  Item {
    id: dotBox
    anchors.verticalCenter: parent.verticalCenter
    width: 26
    height: 26
    Glow { anchors.fill: dot; target: dot; color: root.tint; strength: root.panel.glowStrength }
    Rectangle {
      id: dot
      anchors.centerIn: parent
      width: 12
      height: 12
      radius: width / 2
      color: root.tint
    }
  }

  Column {
    anchors { left: dotBox.right; right: stopButton.left; margins: 12; verticalCenter: parent.verticalCenter }
    spacing: 2
    Text {
      textFormat: Text.PlainText
      text: root.recording.showLive ? "Screen sharing" : "Screen recording"
      color: IslandStyle.text
      font { family: IslandStyle.font; pixelSize: IslandStyle.sizeCardTitle; weight: Font.DemiBold }
    }
    Text {
      textFormat: Text.PlainText
      text: root.detail
      color: IslandStyle.cardDetail
      font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail; features: ({ "tnum": 1 }) }
    }
  }

  Rectangle {
    id: stopButton
    visible: root.recording.showRecording
    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
    width: stopLabel.implicitWidth + 28
    height: 26
    radius: IslandStyle.radiusRow
    color: stopMouse.containsMouse ? Qt.lighter(root.tint, 1.15) : root.tint
    Behavior on color { ColorAnimation { duration: 120 } }
    Text {
      id: stopLabel
      anchors.centerIn: parent
      text: "Stop"
      color: IslandStyle.background
      font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail; weight: Font.DemiBold }
    }
    MouseArea {
      id: stopMouse
      anchors.fill: parent
      hoverEnabled: true
      onClicked: root.stop()
    }
  }
}
