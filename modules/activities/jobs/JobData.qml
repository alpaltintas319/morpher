import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../Island"
import "../../../core/brain/util"
import "../../../core/compositor"

// Long jobs for the edge line. `track <command>` (bin/track)
// reports here through IPC `activity.jobs report <pid> <state> <pct> <window> <info>`:
//   state  run | ok | fail | cancel      pct  0..100, -1 = unknown
//   window Hyprland address the job was started in, or class:<window class>
//          (Firefox: settings/apps/firefox/morpher.cfg, Steam: SteamData.qml)
//   info   command name; on fail its last output lines
// One line, so one job shows: a failed one first (it waits for the user's
// click), else the newest.
ActivityData {
  id: root
  drivesEdge: true

  property var list: []                 // { id, state, pct, window, info, at }
  readonly property var current: {
    const l = root.list
    for (let i = l.length - 1; i >= 0; i--) if (l[i].state === "ok") return l[i]     // finish animation
    for (let i = l.length - 1; i >= 0; i--) if (l[i].state === "fail") return l[i]
    return l.length > 0 ? l[l.length - 1] : null
  }
  readonly property bool active: root.current !== null && root.current.state !== "ok"
  readonly property bool failed: root.current !== null && root.current.state === "fail"
  readonly property string look: root.current === null ? "" : root.current.state === "ok" ? "done"
    : root.current.state === "fail" ? "fail" : root.current.pct < 0 ? "busy" : "run"
  readonly property real frac: root.current === null ? 0 : Math.max(0, Math.min(1, root.current.pct / 100))

  // hover text: "42%", no % = time so far, "Failed"
  property real now: Date.now()
  Timer { interval: 1000; repeat: true; triggeredOnStart: true; running: root.look === "busy"; onTriggered: root.now = Date.now() }
  readonly property string label: {
    if (!root.active) return ""
    if (root.failed) return "Failed"
    if (root.current.pct >= 0) return Math.floor(root.current.pct) + "%"
    const s = Math.max(0, Math.floor((root.now - root.current.at) / 1000))
    return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0")
  }

  function update(id, state, pct, window, info) {
    const old = root.list.find(j => j.id === id)
    if (!old && state !== "run" && state !== "fail") return
    const rest = root.list.filter(j => j.id !== id)
    if (state === "cancel") { root.list = rest; return }
    const job = { id: id, state: state, pct: pct, window: window, info: info, at: old ? old.at : Date.now() }
    // same place in the list, so "newest" = started last
    root.list = old ? root.list.map(j => j.id === id ? job : j) : rest.concat([job])
  }
  // EdgeLine: the finish animation is over
  function finished() { root.list = root.list.filter(j => j.state !== "ok") }

  // click on the % / "Failed": go to the window it runs in. A failed job is
  // done with after that. Window gone: say what it printed last instead.
  function jump() {
    const j = root.current
    if (!j || j.state === "ok") return
    Quickshell.execDetached(["bash", "-c",
      'if [[ $1 == class:steam ]]; then steam steam://open/downloads >/dev/null 2>&1 & sleep 0.6; fi; '
      + '"$4" focus-window "$1" || notify-send -a Morpher "$2" "$3"',
      "job-jump", j.window, j.state === "fail" ? "Job failed, its window is closed" : "The job's window is closed", j.info, Compositor.command])
    if (j.state === "fail") root.list = root.list.filter(x => x.id !== j.id)
  }

  // `track` killed hard (kill -9) can't report its end: look every 5 s
  Timer {
    interval: 5000; repeat: true
    running: root.list.some(j => j.state === "run" && j.id > 0)
    onTriggered: if (!aliveProc.running) { aliveProc.command = ["bash", "-c", 'for p; do [ -d "/proc/$p" ] || echo "$p"; done', "jobs"]
      .concat(root.list.filter(j => j.state === "run" && j.id > 0).map(j => String(j.id))); aliveProc.running = true }
  }
  Process { id: aliveProc; stdout: SplitParser { onRead: l => {
    const j = root.list.find(x => x.id === parseInt(l))
    if (j && j.state === "run") root.update(j.id, "cancel", 0, "", "")
  } } }

  // ---- debug: `activity.jobs fake <ok|fail|busy> <window>` (id -1); again = stop ----
  readonly property bool fake: root.list.some(j => j.id === -1)
  property string fakeKind: ""
  property string fakeWindow: ""
  property real fakePct: 0
  function fakeRun(kind, window) {
    if (root.fake) { root.update(-1, "cancel", 0, "", ""); return }
    root.fakeKind = kind; root.fakeWindow = window; root.fakePct = 0
    root.update(-1, "run", kind === "busy" ? -1 : 0, window, "Test job")
  }
  Timer {
    interval: 400; repeat: true
    running: root.list.some(j => j.id === -1 && j.state === "run")
    onTriggered: {
      root.fakePct += 2.5
      const end = root.fakePct >= (root.fakeKind === "fail" ? 60 : 100)
      root.update(-1, !end ? "run" : root.fakeKind === "fail" ? "fail" : "ok", root.fakeKind === "busy" && !end ? -1 : root.fakePct,
        root.fakeWindow, end ? "Test job: invented error" : "Test job")
    }
  }

  SteamData { jobs: root; listening: !!root.panel && root.panel.isCardHost }

  function fakes() { return root.fake ? ["job"] : [] }
  Command {
    target: "activity.jobs"
    enabled: !!root.panel && root.panel.isCardHost
    function report(id: int, state: string, pct: int, window: string, info: string): void { root.update(id, state, pct, window, info) }
    function jump(): void { root.jump() }
    function fake(kind: string, window: string): void { root.fakeRun(kind, window) }
  }
}
