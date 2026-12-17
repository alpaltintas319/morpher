import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../core/brain/util"

// Internet speed test through morpher-network-speedtest (Ookla): download,
// then upload, read live as "down <Mbps>" / "up <Mbps>" lines, shown on the shared dials. Opening it
// starts a run; closing it stops the traffic. The payload may name the
// connection ({"connection": "MyWifi"}), else it is looked up; with
// {"returnTo": "core.network"} closing reopens that panel.
Item {
  id: root
  property var shell: null
  property var manifest: null

  property bool opened: false
  property string connection: ""
  property string returnTo: ""
  property bool running: false
  property string phase: ""            // "down", "up", ""
  property real download: 0            // Mbps
  property real upload: 0
  property string error: ""
  property string stderrText: ""
  property bool stopping: false        // our own stop, not a failure
  property bool runAfterStop: false

  function open(payloadJson) {
    let payload = {}
    try { payload = JSON.parse(payloadJson || "{}") || {} } catch (e) {}
    root.returnTo = payload.returnTo !== undefined ? String(payload.returnTo) : ""
    if (payload.connection !== undefined) root.connection = String(payload.connection)
    else {
      root.connection = ""
      status.running = false
      status.running = true
    }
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

  // hide() tears this panel down: read returnTo first, reopen detached
  function dismiss() {
    const back = root.returnTo
    root.returnTo = ""
    if (back !== "") Quickshell.execDetached(["bash", "-c", "sleep 0.3; morpher-shell shell summon " + back + " '{}'"])
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.manifest?.id || "morpher.speedtest")
    else root.close()
  }

  function run() {
    if (test.running) {                // the stop is still on its way: run after it
      if (root.stopping) root.runAfterStop = true
      return
    }
    root.error = ""
    root.download = 0
    root.upload = 0
    root.running = true
    root.stopping = false
    root.phase = "down"
    root.stderrText = ""
    test.command = [Util.localPath(Qt.resolvedUrl("morpher-network-speedtest"))]
    test.running = true
  }

  function finish() {
    root.phase = ""
    root.running = false
    root.stopping = false
  }

  function reading(line) {
    const m = String(line).match(/^(down|up)\s+([0-9.]+)/)
    if (!m || !root.running) return
    const value = parseFloat(m[2])
    if (!isFinite(value) || value < 0) return
    if (!(root.phase === "up" && m[1] === "down")) root.phase = m[1]   // the closing averages repeat "down"
    if (m[1] === "down") root.download = value
    else root.upload = value
  }

  Process {
    id: test
    stdout: SplitParser { onRead: line => root.reading(line) }
    // exit and stderr come in any order: a generic message is replaced once
    // the real one arrives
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
      if (!root.stopping && exitCode !== 0) {
        root.error = root.stderrText || "Speed test failed"
        root.phase = ""
        root.running = false
        return
      }
      root.finish()
    }
  }

  // the connection's name: "wifi<TAB>SSID" or "ethernet<TAB>device"
  Process {
    id: status
    command: ["morpher-network-status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const fields = String(text || "").trim().split("\t")
        if (fields[0] === "wifi") root.connection = fields[1] || "Wi-Fi"
        else if (fields[0] === "ethernet") root.connection = "Ethernet"
      }
    }
  }

  SpeedDials {
    title: root.connection
    leftLabel: "DOWNLOAD"
    rightLabel: "UPLOAD"
    runAgainTooltip: "Measure again via Ookla Speedtest"
    running: root.running
    leftValue: root.download
    rightValue: root.upload
    leftLive: root.running && root.phase === "down"
    rightLive: root.running && root.phase === "up"
    error: root.error
    open: root.opened
    onCloseRequested: root.dismiss()
    onRunAgainRequested: root.run()
  }
}
