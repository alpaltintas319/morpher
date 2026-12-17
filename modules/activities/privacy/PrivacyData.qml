import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../../../Island"
import "../../../core/brain/util"

// Which apps are using the microphone and the camera right now.
ActivityData {
  id: root
  activityId: "privacy"
  viewKey: "privacy"
  activityView: Qt.resolvedUrl("PrivacyActivity.qml")
  cardView: Qt.resolvedUrl("PrivacyCard.qml")

  readonly property color micTint: IslandStyle.good
  readonly property color camTint: IslandStyle.bluetooth

  readonly property var micApps: {
    const names = root.micUsers.slice()
    if (root.fakeMic) names.push("Test mic")
    return names.sort()
  }
  readonly property var camApps: root.fakeCam ? root.camUsers.concat(["Test camera"]) : root.camUsers
  readonly property bool micOn: root.micApps.length > 0
  readonly property bool camOn: root.camApps.length > 0
  readonly property bool active: root.micOn || root.camOn

  // test fakes: morpher-test-activity mic / cam
  property bool fakeMic: false
  property bool fakeCam: false

  // ---- microphone: an active link from a real input (not a monitor, not
  // another stream) into an app's stream. A paused stream has no active link.
  readonly property var links: Pipewire.linkGroups.values
  readonly property var recordingLinks: root.links.filter(link =>
    link.source && link.target && !link.source.isSink && !link.source.isStream && link.target.isStream)
  PwObjectTracker { objects: root.links }                                  // keeps link state live
  PwObjectTracker { objects: root.recordingLinks.map(link => link.target) }  // keeps app names readable

  function appName(stream) {
    const props = stream.properties || {}
    const app = props["application.name"] || ""
    // Discord's voice engine calls itself "WEBRTC VoiceEngine"; its program name reads better
    if (app && !/^webrtc/i.test(app)) return app
    return props["application.process.binary"] || app || stream.description || stream.name || "Unknown"
  }
  readonly property var micUsers: {
    const names = []
    for (const link of root.recordingLinks) {
      if (link.state !== PwLinkState.Active) continue
      const name = root.appName(link.target)
      if (!names.includes(name)) names.push(name)
    }
    return names
  }

  // ---- camera: wake on any open or close of a video device, then ask who has it
  property var camUsers: []
  Process {
    id: camWatcher
    running: true
    command: ["bash", "-c", "exec setpriv --pdeathsig TERM inotifywait -mq -e open,close /dev/video*"]
    stdout: SplitParser { onRead: camSettle.restart() }
    onExited: camWatchAgain.restart()
  }
  Timer { id: camWatchAgain; interval: 30000; onTriggered: camWatcher.running = true }   // no camera plugged in yet
  Timer { id: camSettle; interval: 250; onTriggered: root.checkCam() }                  // one check per burst

  property bool camCheckAgain: false
  function checkCam() {
    if (camCheck.running) root.camCheckAgain = true
    else camCheck.running = true
  }
  Process {
    id: camCheck
    running: true
    command: ["bash", "-c", "for pid in $(fuser /dev/video* 2>/dev/null); do cat /proc/$pid/comm 2>/dev/null; done"]
    stdout: StdioCollector {
      onStreamFinished: {
        const names = [...new Set(this.text.split("\n").map(line => line.trim()).filter(line => line))].sort()
        if (JSON.stringify(names) !== JSON.stringify(root.camUsers)) root.camUsers = names
      }
    }
    onExited: {
      if (!root.camCheckAgain) return
      root.camCheckAgain = false
      camCheck.running = true
    }
  }

  function fakes() { const on = []; if (root.fakeMic) on.push("mic"); if (root.fakeCam) on.push("cam"); return on }
  Command {
    target: "activity.privacy"
    enabled: !!root.panel && root.panel.isCardHost
    function fakeMic(): void { root.fakeMic = !root.fakeMic }
    function fakeCam(): void { root.fakeCam = !root.fakeCam }
  }
}
