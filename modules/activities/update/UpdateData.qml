import QtQuick 6.11
import Quickshell.Io
import "../../../Island"
import "../../../core/brain/util"

// A system update, read from /var/log/pacman.log while pacman works (tail,
// no root, nothing polled), so one started in any terminal shows up. Only
// full upgrades (-Syu) and yay's AUR installs count, not `pacman -S thing`.
// Morpher never starts or stops pacman itself.
ActivityData {
  id: root
  activityId: "update"
  viewKey: "updates"
  activityView: Qt.resolvedUrl("UpdateActivity.qml")
  cardView: Qt.resolvedUrl("UpdateCard.qml")
  systemCard: true
  readonly property bool listening: !!root.panel && root.panel.isCardHost   // only one screen reads the log

  // "" | download (packages arriving) | run (packages) | hooks (after them)
  // | done | fail (the ghost's chase) | failed (stays until clicked)
  property string phase: ""
  property int total: 0
  property int done: 0
  property string current: ""           // "firefox 147.0-1" or a hook's name
  readonly property bool active: root.phase !== ""
  readonly property bool failing: root.phase === "fail" || root.phase === "failed"
  readonly property real frac: root.phase === "done" ? 1 : root.total > 0 ? Math.min(1, root.done / root.total) : 0
  // no done/total while downloading: pacman's downloader works in folders
  // only the alpm user can read, so nothing shows how far it got
  readonly property string countText: root.phase === "download"
    ? (root.expected > 0 ? root.expected + (root.expected === 1 ? " package" : " packages") : "")
    : root.dlFail ? "" : root.total > 0 ? root.done + "/" + root.total : String(root.done)
  readonly property bool aur: root.kind === "aur"
  readonly property string title: root.phase === "done" ? (root.aur ? "AUR updated" : "Up to date")
    : root.failing ? "Update stopped" : root.phase === "hooks" ? "Finishing"
    : root.phase === "download" ? "Downloading" : root.aur ? "Updating AUR" : "Updating"
  readonly property string detail: root.phase === "done" ? root.done + (root.done === 1 ? " package" : " packages") + " upgraded"
    : root.failing ? "Check the terminal"
    : root.phase === "download" ? "" : root.current

  signal succeeded()                    // for the "Up to date" brief
  signal failedForGood()                // the chase is over: "Failed" waits in the strip

  // what the next transaction is: "" (not an update), "sys" or "aur"
  property string kind: ""
  property int expected: 0
  function read(line) {
    const entry = /^\[[^\]]+\] \[(PACMAN|ALPM)\] (.*)$/.exec(line)
    if (!entry) return
    const text = entry[2]
    if (entry[1] === "PACMAN") {
      if (text.startsWith("Running '")) {
        root.kind = ""
        if (/pacman -U\b.*\/yay\//.test(text)) { root.kind = "aur"; root.expected = (text.match(/\.pkg\.tar/g) || []).length }
      } else if (text === "starting full system upgrade") {
        root.kind = "sys"
        root.expected = 0
        if (!root.fake) { counter.running = true; root.preparing = true }
      }
      return
    }
    let match
    if (text === "transaction started") {
      root.preparing = false
      if (root.kind === "") return
      endLater.stop()
      root.total = root.expected
      root.done = 0
      root.current = ""
      root.phase = "run"
    } else if (root.phase === "run" && (match = /^(upgraded|installed|reinstalled|downgraded) (\S+) \((?:.* -> )?(.*)\)$/.exec(text))) {
      // new dependencies of a system upgrade aren't in the total: name only
      if (match[1] !== "installed" || root.aur) root.done++
      if (root.total > 0 && root.done > root.total) root.total = root.done
      root.current = match[2] + " " + match[3].replace(/^\d+:/, "")
    } else if (root.phase === "run" && text === "transaction completed") {
      root.phase = "hooks"
      root.current = "Running hooks"
    } else if (root.phase === "hooks" && (match = /^running '(?:\d+-)?(.*?)\.hook'/.exec(text))) {
      root.current = match[1]
    } else if (root.phase === "run" && (text === "transaction failed" || text === "transaction interrupted")) {
      root.finish(false)
    }
  }
  function finish(ok) {
    root.phase = ok ? "done" : "fail"
    endLater.restart()
    if (ok) root.succeeded()
  }
  // the download died: the ghosts walk one last lap that ends on "Failed"
  // (PacTrail), the strip's trail calls settleFail() when it stands
  property bool dlFail: false
  function failDownload() {
    root.dlFail = true
    root.finish(false)
  }
  function settleFail() {
    if (root.phase !== "fail") return
    endLater.stop()
    root.phase = "failed"
    root.failedForGood()
  }
  // done: shorter than the 2 s "Up to date" brief, so the strip empties behind it.
  // failed: the chase needs its time (0.2 + 0.9 s run, 0.6 s death, then it
  // stands); after a download the last lap ends it, this only backs it up
  Timer {
    id: endLater
    interval: root.phase !== "fail" ? 1700 : root.dlFail ? 12000 : 2600
    onTriggered: {
      if (root.phase !== "fail") { root.dismiss(); return }
      root.settleFail()
    }
  }
  // a click on "Failed" (a new update replaces it too)
  function dismiss() {
    root.phase = ""
    root.dlFail = false
    root.preparing = false
    root.fake = false
    root.fakeFail = false
  }

  // what the running -Syu is about to upgrade (it has just synced, so no network)
  Process {
    id: counter
    command: ["bash", "-c", "pacman -Qu | grep -vc '\\[ignored\\]'"]
    stdout: SplitParser {
      onRead: line => {
        const n = parseInt(line)
        if (isNaN(n)) return
        root.expected = n
        // a --noconfirm upgrade may already be moving when this answers
        if (root.phase === "run" && root.kind === "sys") root.total = Math.max(n, root.done)
      }
    }
  }
  Process {
    id: log
    command: ["setpriv", "--pdeathsig", "TERM", "tail", "-n0", "-F", "/var/log/pacman.log"]
    running: root.listening
    stdout: SplitParser {
      onRead: line => {
        if (root.phase === "failed") root.fake = false
        if (!root.fake) root.read(line)
      }
    }
    onExited: listenAgain.restart()
  }
  Timer { id: listenAgain; interval: 10000; onTriggered: log.running = root.listening }

  // the log has no "pacman exited" line: while an update runs, check every 2 s
  // that pacman is alive. Gone after the hooks = finished; gone before
  // "transaction completed" = it was killed.
  // Before the transaction (`preparing`: the -Syu prompt, dependency checks)
  // nothing shows. Gone there with updates pending = it stopped before
  // installing (a dependency error, or "n" at the prompt: the log can't tell
  // them apart), so that fails too; nothing pending = nothing to do.
  property bool preparing: false
  Timer {
    interval: 2000
    repeat: true
    running: (root.preparing || root.phase === "run" || root.phase === "hooks") && !root.fake
    onTriggered: if (!alive.running && !counter.running) alive.running = true
  }
  Process {
    id: alive
    command: ["pgrep", "-x", "pacman"]
    onExited: code => {
      if (code !== 1 || root.fake) return
      if (root.phase === "hooks") root.finish(true)
      else if (root.phase === "run") root.finish(false)
      else if (root.preparing) {
        root.preparing = false
        if (root.phase === "download") root.failDownload()
        else if (root.phase === "" && root.expected > 0) root.failEarly()
      }
    }
  }
  // Downloads leave no log line: watch the package cache instead. pacman makes
  // its download-* folder there the moment the upgrade is confirmed. Runs
  // only while an upgrade gets ready.
  Process {
    id: cacheWatch
    running: root.preparing && root.listening && !root.fake
    command: ["setpriv", "--pdeathsig", "TERM", "inotifywait", "-m", "-q", "-e", "create", "-e", "moved_to", "--format", "%f", "/var/cache/pacman/pkg"]
    stdout: SplitParser { onRead: name => root.cacheEvent(name) }
  }
  function cacheEvent(name) {
    if (!root.preparing && !root.fake) return
    if (root.phase !== "" || !(name.startsWith("download-") || /\.pkg\.tar\.(zst|xz)$/.test(name))) return
    root.current = ""
    root.dlFail = false
    root.total = 0
    root.done = 0
    root.phase = "download"
  }
  function failEarly() {
    root.total = root.expected
    root.done = 0
    root.current = ""
    root.finish(false)
  }

  // test: `activity.update fake` plays an invented update through read();
  // `activity.update fakeFail` gets stuck after 5 packages, then fails (~17 s)
  property bool fake: false
  property bool fakeFail: false
  property int fakeStep: 0
  readonly property var fakePackages: ["linux", "mesa", "hyprland", "pipewire", "firefox", "kitty", "python", "qt6-base", "sqlite", "tmux", "curl", "zstd"]
  function fakeRun(fail, dlFail) {
    if (root.fake) { root.dismiss(); return }
    if (root.active) return                      // never over a real one
    root.fake = true
    root.fakeFail = fail
    root.fakeDlFail = !!dlFail
    root.fakeStep = 0
    root.read("[t] [PACMAN] starting full system upgrade")
    root.expected = root.fakePackages.length
    root.cacheEvent("download-fake")
  }
  // fake download: 4 s, then the install starts (or, fakeDownloadFail, it dies)
  property bool fakeDlFail: false
  Timer {
    interval: 4000
    running: root.fake && root.phase === "download"
    onTriggered: {
      if (root.fakeDlFail) root.failDownload()
      else root.read("[t] [ALPM] transaction started")
    }
  }
  Timer {
    interval: 700
    repeat: true
    running: root.fake && (root.phase === "run" || root.phase === "hooks")
    onTriggered: {
      const step = root.fakeStep++, count = root.fakePackages.length
      if (root.fakeFail && step >= 5) { if (step >= 24) root.finish(false) }
      else if (step < count) root.read("[t] [ALPM] upgraded " + root.fakePackages[step] + " (1.0-1 -> 1.1-1)")
      else if (step === count) root.read("[t] [ALPM] transaction completed")
      else if (step < count + 3) root.read("[t] [ALPM] running '30-test-" + (step - count) + ".hook'...")
      else root.finish(true)
    }
  }

  // the chase is over: "Failed" belongs in the strip, in view, until clicked
  onFailedForGood: {
    root.shutCard()
    root.unhide()
    if (root.panel.strip.visOrder.indexOf(root.activityId) < 0) root.panel.strip.forceNewest = root.activityId
    Qt.callLater(root.panel.strip.update)
  }
  function stripClick() { if (root.phase !== "failed") return false; root.dismiss(); return true }
  function stripRightClick() { return root.stripClick() }
  function fakes() { return root.fake ? ["update"] : [] }
  Command {
    target: "activity.update"
    enabled: !!root.panel && root.panel.isCardHost
    function card(): void { if (root.phase === "failed") root.dismiss(); else if (root.active) root.panel.toggleCard(root.activityId) }
    function fake(): void { root.fakeRun(false) }
    function fakeFail(): void { root.fakeRun(true) }
    // test: the download dies after 4 s
    function fakeDownloadFail(): void { root.fakeRun(false, true) }
    // test: an upgrade that stops before installing anything
    function fakeEarlyFail(): void {
      if (root.active) return
      root.fake = true
      root.kind = "sys"
      root.expected = root.fakePackages.length
      root.failEarly()
    }
  }
}
