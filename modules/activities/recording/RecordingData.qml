import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "../../../Island"
import "../../../core/brain/util"

// Is the screen being recorded (by our recorder) or shared (by any app)?
ActivityData {
  id: root
  activityId: "rec"
  viewKey: "recording"
  activityView: Qt.resolvedUrl("RecordingActivity.qml")
  cardView: Qt.resolvedUrl("RecordingCard.qml")
  readonly property real now: root.panel ? root.panel.nowSec : 0   // seconds, ticks every second

  readonly property bool recording: root.running || root.fake
  readonly property bool active: root.recording || root.sharing
  readonly property real elapsed: root.startedAt > 0 ? Math.max(0, root.now - root.startedAt) : 0

  // What the views show. Keeps the last state after the end, so nothing
  // jumps while they slide out.
  property bool showLive: false
  property bool showRecording: false
  function remember() {
    if (!root.recording && !root.sharing) return
    root.showLive = root.sharing
    root.showRecording = root.recording
  }
  onRecordingChanged: root.remember()
  onSharingChanged: root.remember()
  Component.onCompleted: root.remember()

  function stop() {
    if (root.fake && !root.running) root.fake = false
    else Quickshell.execDetached(["morpher-capture-screenrecording", "--stop-recording"])
  }

  // test fakes: morpher-test-activity rec / share
  property bool fake: false
  property bool fakeShare: false
  onFakeChanged: if (root.fake && !root.running) root.startedAt = Date.now() / 1000

  // ---- recording: the recorder's pid file appears and disappears ----
  property bool running: false
  property real startedAt: 0
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR")
  readonly property string pidName: "morpher-screenrecord-pid"

  // sleeps until the pid file changes; setpriv ends it together with the shell
  Process {
    id: watcher
    running: true
    command: ["setpriv", "--pdeathsig", "TERM", "inotifywait", "-mq", "-e", "create,delete,moved_to,close_write",
      "--include", root.pidName + "$", "--format", "%f", root.runtimeDir]
    stdout: SplitParser { onRead: settle.restart() }
    onExited: watchAgain.restart()
  }
  Timer { id: watchAgain; interval: 3000; onTriggered: watcher.running = true }
  Timer { id: settle; interval: 100; onTriggered: root.check() }
  // a recorder that crashed leaves its pid file behind
  Timer { interval: 10000; repeat: true; running: root.running; onTriggered: root.check() }

  property bool checkAgain: false
  function check() {
    if (status.running) root.checkAgain = true
    else status.running = true
  }
  // prints when the recording started, or nothing
  Process {
    id: status
    running: true
    command: ["bash", "-c", 'morpher-capture-screenrecording --status >/dev/null 2>&1 && { stat -c %Y "$1" 2>/dev/null || echo 0; }',
      "status", root.runtimeDir + "/" + root.pidName]
    stdout: StdioCollector { onStreamFinished: root.apply(this.text.trim()) }
    onExited: {
      if (!root.checkAgain) return
      root.checkAgain = false
      status.running = true
    }
  }
  function apply(answer) {
    if (answer === "") { root.running = false; return }
    const start = parseInt(answer)
    if (start > 0) root.startedAt = start
    else if (!root.running) root.startedAt = Math.floor(Date.now() / 1000)
    root.running = true
  }

  // ---- sharing: the Hyprland portal has one video node per share ----
  readonly property string portalNode: "xdg-desktop-portal-hyprland"
  readonly property string ownRecorder: "gpu-screen-recorder"
  function isPortalNode(node) { return !!node && node.name === root.portalNode && node.type === PwNodeType.VideoSource }

  readonly property var viewers: Pipewire.linkGroups.values
    .filter(link => link.target && root.isPortalNode(link.source)).map(link => link.target)
  PwObjectTracker { objects: root.viewers }   // names are only readable on tracked nodes
  readonly property var viewerNames: root.viewers.map(node => {
    const props = node.properties || {}
    return String(props["application.name"] || props["application.process.binary"] || node.name || "")
  })

  // our own recorder can also read through the portal; that is not a share
  readonly property bool sharing: root.fakeShare
    || (Pipewire.nodes.values.some(node => root.isPortalNode(node))
      && (root.viewerNames.length === 0 || root.viewerNames.some(name => !name.startsWith(root.ownRecorder))))

  // only names worth reading; the others are technical ("webrtc-consume-stream")
  readonly property var knownApps: ["Discord", "Firefox", "Chromium", "Chrome", "Brave", "OBS"]
  readonly property string shareApp: {
    for (const name of root.viewerNames)
      for (const app of root.knownApps)
        if (name.toLowerCase().includes(app.toLowerCase())) return app
    return ""
  }

  function cardMade(card) { card.stop.connect(() => { root.shutCard(); root.stop() }) }
  function fakes() { const on = []; if (root.fake) on.push("rec"); if (root.fakeShare) on.push("share"); return on }
  Command {
    target: "activity.rec"
    enabled: !!root.panel && root.panel.isCardHost
    function fake(): void { root.fake = !root.fake }
    function fakeShare(): void { root.fakeShare = !root.fakeShare }
    function card(): void { if (root.active) root.panel.toggleCard(root.activityId) }
  }
}
