import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../../core/brain/util"
import "../../../core/compositor"

// Idle: screensaver after `idle.screensaver` s, lock after `idle.lock` s
// (settings/shell.json; 0 = off). Stay awake = a state file that turns both off.
// Moving the mouse ends the cycle, except while the screensaver is up: then
// only closing the screensaver window does.
Item {
  id: root

  property var shell: null

  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/morpher/indicators"
  readonly property string stayAwakePath: stateDir + "/stay-awake"
  readonly property var config: shell && shell.shellConfig && shell.shellConfig.idle
    ? shell.shellConfig.idle : (shell && shell.idleConfig ? shell.idleConfig : ({}))
  readonly property int screensaverAfter: seconds(config.screensaver, 150)
  readonly property int lockAfter: seconds(config.lock, 300)
  readonly property bool timersOn: screensaverAfter > 0 || lockAfter > 0
  // the idle monitor fires at the earlier one, timers count the rest
  readonly property int firstIdle: Math.min(screensaverAfter > 0 ? screensaverAfter : Infinity, lockAfter > 0 ? lockAfter : Infinity) || 0
  readonly property int screensaverDelay: screensaverAfter > 0 ? Math.max(0, screensaverAfter - firstIdle) : 0
  readonly property int lockDelay: lockAfter > 0 ? Math.max(0, lockAfter - firstIdle) : 0
  readonly property bool idleEnabled: stayAwakeLoaded && !stayAwake
  readonly property string screensaverClass: "org.morpher.screensaver"

  property bool stayAwake: false
  property bool stayAwakeLoaded: false
  property var pendingPersist: null
  property bool inCycle: false
  property bool screensaverStarted: false
  property string lastEvent: "starting"
  property string lastEventAt: ""
  property var screensaverWindows: ({})
  readonly property int screensaverWindowCount: Object.keys(screensaverWindows).length

  function seconds(value, fallback) {
    const n = Number(value)
    return isFinite(n) && n >= 0 ? Math.floor(n) : fallback
  }

  function log(event, details) {
    lastEventAt = new Date().toISOString()
    lastEvent = event + (details === undefined || details === "" ? "" : ": " + details)
    console.log("morpher idle " + lastEventAt + " " + lastEvent)
  }

  function run(proc, label, command) {
    if (proc.running) { log("process-skip", label + " already running"); return }
    log("process-start", label + " " + command)
    proc.command = ["bash", "-lc", command]
    proc.running = true
  }

  function launchScreensaver() {
    screensaverStarted = true
    graceTimer.restart()
    run(screensaverProc, "screensaver", "[[ $(morpher-shell lock isLocked 2>/dev/null) == \"true\" ]] || morpher-launch-screensaver")
  }

  function lockSystem(reason) {
    log("lock-system", reason || "requested")
    stopTimers()
    inCycle = false
    screensaverStarted = false
    screensaverWindows = ({})
    run(lockProc, "lock", "morpher-system-lock")
  }

  function stopTimers() {
    screensaverTimer.stop()
    lockTimer.stop()
    graceTimer.stop()
  }

  function startCycle() {
    if (inCycle) { log("idle-cycle-already-running"); return }
    log("idle-cycle-start", "screensaver=" + screensaverAfter + " lock=" + lockAfter)
    inCycle = true
    screensaverStarted = false
    screensaverWindows = ({})
    if (screensaverAfter > 0) {
      if (screensaverDelay === 0) launchScreensaver()
      else { screensaverTimer.interval = screensaverDelay * 1000; screensaverTimer.restart() }
    }
    if (lockAfter > 0) {
      if (lockDelay === 0) lockSystem("lock-timeout-immediate")
      else { lockTimer.interval = lockDelay * 1000; lockTimer.restart() }
    }
  }

  function cancelCycle(reason) {
    log("idle-cycle-cancel", reason || "requested")
    stopTimers()
    if (inCycle) run(wakeProc, "wake", "morpher-system-wake")
    inCycle = false
    screensaverStarted = false
    screensaverWindows = ({})
  }

  function setScreensaverWindow(address, open) {
    const key = String(address || "")
    if (!key) return
    const next = Object.assign({}, screensaverWindows)
    if (open) next[key] = true
    else delete next[key]
    screensaverWindows = next
  }

  function onWindowOpened(address, windowClass) {
    if (windowClass !== screensaverClass) return
    setScreensaverWindow(address, true)
    graceTimer.stop()
  }

  function onWindowClosed(address) {
    if (!screensaverWindows[address]) return
    setScreensaverWindow(address, false)
    if (idleEnabled && inCycle && screensaverStarted && screensaverWindowCount === 0) cancelCycle("screensaver-dismissed")
  }

  function onIdleChanged() {
    log("idle-monitor", monitor.isIdle ? "idle" : "active")
    if (!idleEnabled || !timersOn) return
    if (monitor.isIdle) { startCycle(); return }
    if (!inCycle) return
    if (screensaverStarted && (screensaverWindowCount > 0 || graceTimer.running)) {
      log("idle-monitor-active", "screensaver cycle remains armed")
      return
    }
    cancelCycle("activity")
  }

  function statusJson() {
    return JSON.stringify({
      enabled: idleEnabled, stayAwake: stayAwake, stayAwakeStateLoaded: stayAwakeLoaded, stayAwakeStatePath: stayAwakePath,
      idle: monitor.isIdle, inIdleCycle: inCycle, screensaverStarted: screensaverStarted,
      screensaver: screensaverAfter, lock: lockAfter, screensaverDelay: screensaverDelay, lockDelay: lockDelay,
      screensaverWindows: screensaverWindowCount,
      timers: { screensaver: screensaverTimer.running, lock: lockTimer.running, screensaverLaunchGrace: graceTimer.running },
      processes: { screensaver: screensaverProc.running, lock: lockProc.running, wake: wakeProc.running },
      lastEvent: lastEvent, lastEventAt: lastEventAt
    })
  }

  function persist(on) {
    if (writer.running) { pendingPersist = on; return }
    writer.command = ["bash", "-c", on
      ? "mkdir -p \"$HOME/.local/state/morpher/indicators\" && touch \"$HOME/.local/state/morpher/indicators/stay-awake\""
      : "rm -f \"$HOME/.local/state/morpher/indicators/stay-awake\""]
    writer.running = true
  }

  // returns the idle state after the change, as the IPC answers it
  function applyStayAwake(on, save, reason) {
    const changed = !stayAwakeLoaded || stayAwake !== on
    if (save) persist(on)
    stayAwake = on
    stayAwakeLoaded = true
    if (changed) {
      log("stay-awake", (on ? "enabled" : "disabled") + (reason ? " " + reason : ""))
      if (on) cancelCycle("stay-awake")
      else Qt.callLater(onIdleChanged)
    }
    return on ? "disabled" : "enabled"
  }

  function setIdleEnabled(value) { return applyStayAwake(!value, true, "ipc") }

  onTimersOnChanged: if (!timersOn) cancelCycle("idle-timers-disabled")

  IdleMonitor {
    id: monitor
    enabled: root.idleEnabled && root.timersOn
    timeout: Math.max(1, root.firstIdle)
    respectInhibitors: true
    onIsIdleChanged: root.onIdleChanged()
  }

  Timer { id: screensaverTimer; onTriggered: if (root.screensaverAfter > 0) root.launchScreensaver() }
  Timer { id: lockTimer; onTriggered: if (root.idleEnabled && root.inCycle && root.lockAfter > 0) root.lockSystem("lock-timeout") }
  // the screensaver got 3 s to open a window; none and the user is back = end the cycle
  Timer {
    id: graceTimer
    interval: 3000
    onTriggered: if (root.idleEnabled && root.inCycle && root.screensaverStarted && root.screensaverWindowCount === 0 && !monitor.isIdle) root.cancelCycle("screensaver-not-running")
  }

  Connections {
    target: Compositor
    function onWindowOpened(address, windowClass) { root.onWindowOpened(address, windowClass) }
    function onWindowClosed(address) { root.onWindowClosed(address) }
  }

  Process { id: screensaverProc; onExited: (code, status) => root.log("process-exit", "screensaver exitCode=" + code + " status=" + status) }
  Process { id: lockProc; onExited: (code, status) => root.log("process-exit", "lock exitCode=" + code + " status=" + status) }
  Process { id: wakeProc; onExited: (code, status) => root.log("process-exit", "wake exitCode=" + code + " status=" + status) }

  Process {
    id: probe
    command: ["bash", "-c", "mkdir -p \"$HOME/.local/state/morpher/indicators\"; [[ -f $HOME/.local/state/morpher/indicators/stay-awake ]] && echo yes || echo no"]
    stdout: SplitParser { onRead: line => root.applyStayAwake(String(line).trim() === "yes", false, "state-file") }
    onExited: dirWatch.reload()
  }

  Process {
    id: writer
    onExited: {
      if (root.pendingPersist !== null) { const p = root.pendingPersist; root.pendingPersist = null; root.persist(p) }
      else if (!probe.running) probe.running = true
    }
  }

  FileView {
    id: dirWatch
    path: root.stateDir
    watchChanges: true
    printErrors: false
    onFileChanged: if (!probe.running) probe.running = true
  }

  Command {
    target: "idle"
    function status(): string { return root.statusJson() }
    function debug(): string { return root.statusJson() }
    function enable(): string { return root.setIdleEnabled(true) }
    function disable(): string { return root.setIdleEnabled(false) }
    function toggle(): string { return root.setIdleEnabled(!root.idleEnabled) }
  }

  Component.onCompleted: {
    log("service-ready")
    probe.running = true
  }
}
