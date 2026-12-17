import QtQuick 6.11
import Quickshell
import Quickshell.Io

// Steam downloads -> the edge line. Start, total and result come
// from Steam's own log (`tail -F`, nothing polled while idle); while one runs,
// the game's manifest is read once a second for the bytes so far. If that
// number doesn't move (shader caches have none), the line shows "no %".
Item {
  id: root
  visible: false
  required property var jobs
  property bool listening: false
  readonly property string base: Quickshell.env("HOME") + "/.local/share/Steam"
  readonly property int jobId: -2
  readonly property int showAfter: 5000

  property string app: ""               // "" = nothing is downloading
  property real total: 0
  property real began: 0
  property bool shown: false
  property int pct: -1

  function line(l) {
    let m = /AppID (\d+) update started : download (\d+)\/(\d+)/.exec(l)
    if (m) {
      if (Number(m[3]) === 0) return                          // nothing to download
      if (root.app !== m[1]) { root.began = Date.now(); root.shown = false }
      root.app = m[1]; root.total = Number(m[3]); root.pct = -1
      return
    }
    m = /AppID (\d+) scheduler finished : .*\(result ([^,)]+)/.exec(l)
    if (!m || m[1] !== root.app) return
    const r = m[2]
    root.end(r === "No Error" ? "ok" : r === "Suspended" || r === "Still busy" ? "cancel" : "fail", "Steam download: " + r)
  }
  function end(state, info) {
    // last % = -1: the manifest did not move during the download
    console.log("[morpher.notch] steam: " + state + ", shown " + root.shown + ", last % " + root.pct)
    if (root.shown) root.jobs.update(root.jobId, state, 100, "class:steam", info)
    root.app = ""; root.shown = false
  }
  Timer {
    interval: 1000; repeat: true; running: root.app !== ""
    onTriggered: {
      if (!bytesProc.running) bytesProc.running = true
      if (Date.now() - root.began < root.showAfter) return
      root.shown = true
      root.jobs.update(root.jobId, "run", root.pct, "class:steam", "Steam download")
    }
  }
  Process {
    id: bytesProc
    // also: Steam closed in the middle -> no result line ever comes
    command: ["bash", "-c", 'pgrep -x steam >/dev/null || echo gone; grep -oE "\\"Bytes(ToDownload|Downloaded)\\"[[:space:]]+\\"[0-9]+\\"" "$1" 2>/dev/null | tr -d "\\"" | tr "\\n" " "; echo',
      "steam", root.base + "/steamapps/appmanifest_" + root.app + ".acf"]
    stdout: SplitParser { onRead: l => {
      if (l === "gone") { root.end("cancel", ""); return }
      const t = /BytesToDownload\s+(\d+)/.exec(l), d = /BytesDownloaded\s+(\d+)/.exec(l)
      // the manifest must be about THIS download
      if (t && d && Number(t[1]) === root.total && Number(d[1]) > 0) root.pct = Math.min(99, Math.floor(Number(d[1]) / root.total * 100))
    } }
  }
  Process {
    id: tail
    command: ["setpriv", "--pdeathsig", "TERM", "tail", "-n0", "-F", root.base + "/logs/content_log.txt"]
    running: root.listening
    stdout: SplitParser { onRead: l => root.line(l) }
    onExited: again.restart()
  }
  Timer { id: again; interval: 10000; onTriggered: tail.running = root.listening }
}
