import QtQuick 6.11
import Quickshell.Io
import "../speedtest"
import "../../../core/brain/util"

// Disk speed test on the shared dials: morpher-disk-speedtest prints
// "disk <model>", then "read <MB/s>" every second, then "write <MB/s>"; each
// phase's last line is its average. One run does both and cleans up after
// itself, so closing only has to stop it.
Item {
  id: root
  property var shell: null
  property var manifest: null

  property bool opened: false
  property bool running: false
  property string phase: ""            // "read", "write", ""
  property string disk: ""
  property real read: 0                // MB/s
  property real write: 0
  property string error: ""
  property string stderrText: ""
  property bool stopping: false
  property bool runAfterStop: false

  function open(payloadJson) {
    root.opened = true
    root.run()
  }

  function close() {
    root.opened = false
    root.runAfterStop = false
    root.phase = ""
    root.running = false
    if (test.running) {
      root.stopping = true
      test.running = false
    }
  }

  function dismiss() {
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.manifest?.id || "morpher.disk-speedtest")
    else root.close()
  }

  function run() {
    if (test.running) {
      if (root.stopping) root.runAfterStop = true
      return
    }
    root.error = ""
    root.disk = ""
    root.read = 0
    root.write = 0
    root.stderrText = ""
    root.phase = "read"
    root.running = true
    test.running = true
  }

  function line(text) {
    const parts = String(text).trim().split(/\s+/)
    if (parts.length < 2) return
    if (parts[0] === "disk") { root.disk = parts.slice(1).join(" "); return }
    const value = parseFloat(parts[1])
    if (!isFinite(value) || value < 0) return
    if (parts[0] === "read") { root.phase = "read"; root.read = value }
    else if (parts[0] === "write") { root.phase = "write"; root.write = value }
  }

  Process {
    id: test
    command: [Util.localPath(Qt.resolvedUrl("morpher-disk-speedtest"))]
    stdout: SplitParser { onRead: text => root.line(text) }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        root.stderrText = String(text || "").trim()
        if (root.error !== "" && root.stderrText !== "") root.error = root.stderrText
      }
    }
    onExited: exitCode => {
      if (root.runAfterStop) {
        root.runAfterStop = false
        root.stopping = false
        if (root.opened) Qt.callLater(root.run)
        return
      }
      if (!root.stopping && exitCode !== 0) root.error = root.stderrText || "Disk speed test failed"
      root.stopping = false
      root.phase = ""
      root.running = false
    }
  }

  SpeedDials {
    title: root.disk
    leftLabel: "READ"
    rightLabel: "WRITE"
    unit: "MB/s"
    runAgainTooltip: "Measure again"
    scaleStops: [500, 1000, 2500, 5000, 10000, 15000]
    running: root.running
    leftValue: root.read
    rightValue: root.write
    leftLive: root.running && root.phase === "read"
    rightLive: root.running && root.phase === "write"
    error: root.error
    open: root.opened
    onCloseRequested: root.dismiss()
    onRunAgainRequested: root.run()
  }
}
