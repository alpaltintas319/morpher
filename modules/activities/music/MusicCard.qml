import QtQuick 6.11
import Quickshell.Widgets
import "../../../Island"

// The player: art, title and artist, the bars, a progress bar to click and
// seek, and previous / play-pause / next. Stays open while paused.
Card {
  id: root
  required property MusicData music
  padBottom: 14
  contentHeight: 136

  readonly property var player: root.music.cardPlayer
  readonly property bool playing: !!root.player && root.player.isPlaying
  readonly property string artUrl: root.player && root.player.trackArtUrl ? root.player.trackArtUrl : ""
  readonly property color quiet: IslandStyle.cardDetail

  // MPRIS doesn't push the position: ask for it while the card is open
  Timer {
    interval: 500
    repeat: true
    running: root.open && root.player !== null
    onTriggered: if (root.player) root.player.positionChanged()
  }
  function minutes(sec) {
    if (!isFinite(sec) || sec < 0) sec = 0
    const m = Math.floor(sec / 60), s = Math.floor(sec % 60)
    return m + ":" + (s < 10 ? "0" : "") + s
  }

  // ---- art, title and artist, bars ----
  ClippingRectangle {
    id: art
    width: 58
    height: 58
    radius: 12
    color: "#2a2a2a"
    Image {
      anchors.fill: parent
      source: root.artUrl
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      sourceSize { width: 160; height: 160 }
    }
    Text {                       // no album art: a note
      anchors.centerIn: parent
      visible: root.artUrl === ""
      text: "\u{f075a}"
      color: "#bbb"
      font { family: IslandStyle.iconFont; pixelSize: IslandStyle.sizeBig }
    }
  }
  Column {
    anchors { left: art.right; leftMargin: 12; right: bars.left; rightMargin: 12; verticalCenter: art.verticalCenter }
    spacing: 3
    Text {
      width: parent.width
      textFormat: Text.PlainText
      elide: Text.ElideRight
      text: root.player && root.player.trackTitle ? root.player.trackTitle : "Nothing playing"
      color: IslandStyle.text
      font { family: IslandStyle.font; pixelSize: 15; weight: Font.Bold }
    }
    Text {
      width: parent.width
      textFormat: Text.PlainText
      elide: Text.ElideRight
      text: !root.player ? "" : root.player.trackArtist || root.player.identity || ""
      color: root.quiet
      font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal }
    }
  }
  Glow { anchors.fill: bars; target: bars; color: root.tint; strength: root.panel.glowStrength }
  Row {
    id: bars
    anchors { right: parent.right; verticalCenter: art.verticalCenter }
    height: 18
    spacing: 3
    Repeater {
      model: root.music.barCount
      delegate: Rectangle {
        required property int index
        width: 3
        radius: 1.5
        color: root.tint
        anchors.verticalCenter: parent.verticalCenter
        height: 4 + (root.playing ? (root.music.levels[index] || 0) / 100 : 0) * 14     // flat when paused
        Behavior on height { NumberAnimation { duration: 90; easing.type: Easing.OutCubic } }
      }
    }
  }

  // ---- progress: click to seek ----
  Item {
    id: progress
    anchors { top: art.bottom; topMargin: 14 }
    width: parent.width
    height: 14
    readonly property bool known: root.player !== null && root.player.lengthSupported && root.player.length > 0
    readonly property real frac: progress.known ? Math.max(0, Math.min(1, root.player.position / root.player.length)) : 0

    component Time: Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      color: root.quiet
      font { family: IslandStyle.font; pixelSize: 11; features: ({ "tnum": 1 }) }
    }
    Time { id: elapsedTime; anchors.left: parent.left; text: progress.known ? root.minutes(root.player.position) : "--:--" }
    Time { id: lengthTime; anchors.right: parent.right; text: progress.known ? root.minutes(root.player.length) : "--:--" }
    Rectangle {
      id: track
      anchors { left: elapsedTime.right; leftMargin: 10; right: lengthTime.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
      height: 5
      radius: 2.5
      color: "#2a2c36"
      Glow { anchors.fill: played; target: played; color: root.tint; strength: root.panel.glowStrength * 0.6 }
      Rectangle {
        id: played
        width: track.width * progress.frac
        height: parent.height
        radius: parent.radius
        color: root.tint
        Behavior on width { NumberAnimation { duration: 450; easing.type: Easing.Linear } }
      }
      MouseArea {
        anchors.fill: parent
        anchors.margins: -6
        enabled: progress.known && root.player.canSeek
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: mouse => root.player.position = Math.max(0, Math.min(1, (mouse.x - 6) / track.width)) * root.player.length
      }
    }
  }

  // ---- previous, play / pause, next ----
  Row {
    anchors { top: progress.bottom; topMargin: 6; horizontalCenter: parent.horizontalCenter }
    spacing: 18
    Repeater {
      model: ["prev", "toggle", "next"]
      delegate: Item {
        id: button
        required property string modelData
        readonly property bool toggle: button.modelData === "toggle"
        readonly property bool can: root.player !== null && (button.modelData === "prev" ? root.player.canGoPrevious
          : button.modelData === "next" ? root.player.canGoNext : root.player.canTogglePlaying)
        width: 44
        height: 36
        Rectangle {
          anchors.fill: parent
          radius: IslandStyle.radiusButton
          color: IslandStyle.text
          opacity: buttonMouse.containsMouse && button.can ? 0.08 : 0
          Behavior on opacity { NumberAnimation { duration: 120 } }
        }
        Text {
          anchors.centerIn: parent
          text: button.modelData === "prev" ? "\u{f04ae}" : button.modelData === "next" ? "\u{f04ad}"
            : root.playing ? "\u{f03e4}" : "\u{f040a}"          // pause / play
          color: button.can ? IslandStyle.text : "#555"
          font { family: IslandStyle.iconFont; pixelSize: button.toggle ? 24 : 20 }
        }
        MouseArea {
          id: buttonMouse
          anchors.fill: parent
          hoverEnabled: true
          onClicked: {
            if (!button.can) return
            if (button.modelData === "prev") root.player.previous()
            else if (button.modelData === "next") root.player.next()
            else root.player.togglePlaying()
          }
        }
      }
    }
  }
}
