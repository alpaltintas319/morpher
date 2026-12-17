import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../Island"
import "../../../core/brain/util"
import "../../../core/compositor"

// The paired phone over KDE Connect: battery, network, calls, files.
// One `gdbus monitor` on org.kde.kdeconnect tells about every change.
// KDE Connect sends no "call ended" and can't answer or hang up: both go
// over adb (phone-adb.sh, wireless debugging) when the phone is reachable
// that way; otherwise the end is guessed from kdeconnectd closing its own
// call notification, with timers as a last safety net.
// Test fakes: `morpher-shell -q activity.phone fake <cmd> <a> <b>` (see fakeCommand()).
ActivityData {
  id: root
  activityId: "phone"
  viewKey: "phone"
  activityView: Qt.resolvedUrl("PhoneActivity.qml")
  cardView: Qt.resolvedUrl("PhoneCard.qml")
  alertView: Qt.resolvedUrl("CallAlert.qml")
  // the idle phone yields: it takes a slot only when nothing else is in the strip
  yields: root.mode === "idle"
  cardTakesKeys: true
  readonly property bool listening: !!root.panel && root.panel.isCardHost    // only one screen talks to the phone
  readonly property int lowAt: { const b = root.module("battery"); return b ? b.lowAt : 20 }   // percent
  readonly property var notifications: root.panel ? root.panel.notifService : null   // kdeconnectd's call notification

  readonly property color callTint: IslandStyle.good
  readonly property color missedTint: IslandStyle.alert

  // ---- the phone ----
  property string deviceId: ""
  property string name: ""
  property bool reachable: false
  property int charge: -1               // percent, -1 = not known
  property bool charging: false
  property bool chargeIsOld: false      // the last known charge, from before a restart
  property string network: ""           // "LTE", "5G", ...
  property bool fake: false
  readonly property bool connected: root.reachable || root.fake
  readonly property bool low: root.connected && !root.charging && root.charge >= 0 && root.charge <= root.lowAt

  // ---- calls ----
  property string callState: ""         // "", "ringing", "talking"
  property string callName: ""
  property string callNumber: ""
  property real callSince: 0
  property bool alertDismissed: false
  property var missed: []               // newest first: { name, number, at }
  readonly property bool alerting: root.callState === "ringing" && !root.alertDismissed

  // what the strip shows
  readonly property string mode: root.callState === "ringing" ? "ringing"
    : root.callState === "talking" ? "call"
    : root.missed.length > 0 ? "missed"
    : root.low ? "low" : "idle"
  readonly property bool active: root.connected || root.callState !== "" || root.missed.length > 0

  signal ringStarted()                  // clear the island for the call alert
  signal fileReceived(string url)
  signal cardDone()                     // an action left the card (the file chooser opened)

  // ---- the last known charge, on disk, so a restart doesn't blank the
  // percent until the phone reports again ("<id> <charge>")
  property string savedId: ""
  property int savedCharge: -1
  function setCharge(value) {
    if (value >= 0) {
      root.chargeIsOld = false
      root.charge = value
      if (root.deviceId !== "" && (value !== root.savedCharge || root.deviceId !== root.savedId)) {
        root.savedId = root.deviceId
        root.savedCharge = value
        saver.exec(["bash", "-c", 'mkdir -p "$HOME/.cache/morpher" && printf "%s %s\\n" "$1" "$2" > "$HOME/.cache/morpher/phone-battery"', "_", root.deviceId, String(value)])
      }
    } else if (root.deviceId !== "" && root.deviceId === root.savedId && root.savedCharge >= 0) {
      root.charge = root.savedCharge
      root.chargeIsOld = true
    } else {
      root.charge = -1
      root.chargeIsOld = false
    }
  }
  Process { id: saver }

  // ---- call events, from KDE Connect, adb or the fakes ----
  function callEvent(event, number, name) {
    console.log("[morpher.notch] phone call event: " + event)
    if (event === "ringing" || event === "callReceived") {      // a real phone says callReceived
      const fresh = root.callState !== "ringing"
      root.callState = "ringing"
      if (fresh || name) root.callName = name || ""
      if (fresh || number) root.callNumber = number || ""
      if (fresh) { root.alertDismissed = false; root.ringStarted() }
      ringSafety.restart()
    } else if (event === "talking") {
      if (root.callState !== "talking") root.callSince = Date.now() / 1000
      root.callState = "talking"
      if (name) root.callName = name
      if (number) root.callNumber = number
      ringSafety.stop()
      talkSafety.restart()
    } else if (event === "missedCall") {
      root.missed = [{ name: name || "", number: number || "", at: Date.now() / 1000 }].concat(root.missed).slice(0, 5)
      root.endCall()
    } else if (event === "end") root.endCall()
  }
  function endCall() {
    ringSafety.stop(); talkSafety.stop(); notifGoneCheck.stop()
    root.adbIdleChecks = 0
    root.callState = ""
    root.alertDismissed = false
    root.callSince = 0
  }
  function dismissAlert() { if (root.callState === "ringing") root.alertDismissed = true }
  // no "call ended" signal exists: so a call can never stick
  Timer { id: ringSafety; interval: 90000; onTriggered: if (root.callState === "ringing") root.endCall() }
  Timer { id: talkSafety; interval: 4 * 3600 * 1000; onTriggered: root.endCall() }

  // kdeconnectd closes its call notification when the phone reports the call
  // over. It also closes it when the call is answered, so with adb only adb
  // decides; without adb this is the hint for the end.
  readonly property bool callNotifLive: !!root.notifications && !!root.notifications.kdeCallNotif
  property real mutedAt: 0              // our own Mute closes it too: not an end
  onCallNotifLiveChanged: {
    console.log("[morpher.notch] kde call notification live=" + root.callNotifLive)
    if (root.callNotifLive || root.callState === "") return
    if (Date.now() - root.mutedAt < 3000) return
    if (root.adbOk) { console.log("[morpher.notch] kde call notification closed: adb decides"); return }
    notifGoneCheck.restart()
  }
  Timer { id: notifGoneCheck; interval: 1500; onTriggered: if (!root.callNotifLive && root.callState !== "" && !root.adbOk) root.endCall() }

  // ---- Esc while the alert shows: a temporary pass-through Hyprland bind
  // (the notch never takes the keyboard for it; Esc still reaches the app).
  // Plain Escape has no other bind (only SUPER+Escape).
  property bool escBound: false
  onAlertingChanged: {
    root.bindEscape(root.alerting)
    if (root.alerting && root.panel) root.panel.hovering = false
  }
  function bindEscape(on) {
    if (on === root.escBound || !root.listening) return
    root.escBound = on
    if (on) Compositor.bindPassKey("Escape", "morpher-shell -q activity.phone dismiss")
    else Compositor.unbindKey("Escape")
  }

  // ---- answer, decline, hang up: over adb; without adb, Decline and Hang
  // up at least mute the ringer through the notification's Mute action
  readonly property string adbScript: Util.localPath(Qt.resolvedUrl("phone-adb.sh"))
  function callAction(what) {
    console.log("[morpher.notch] phone call action: " + what)
    if (root.fake && root.deviceId === "") {
      if (what === "answer") root.callEvent("talking", root.callNumber, root.callName)
      else root.endCall()
      return
    }
    if (root.callState === "ringing") root.alertDismissed = true
    action.what = what
    action.command = ["bash", root.adbScript, what]
    action.running = true
    adbPoll.restart()
  }
  function muteRinger() {
    const notif = root.notifications ? root.notifications.kdeCallNotif : null
    const actions = notif && notif.actions ? notif.actions : []
    for (let i = 0; i < actions.length; i++) {
      if (!/mute/i.test(actions[i].text || "")) continue
      root.mutedAt = Date.now()
      actions[i].invoke()
      return
    }
  }
  Process {
    id: action
    property string what: ""
    stdout: SplitParser {
      onRead: line => {
        console.log("[morpher.notch] call-action: " + line)
        if (line.trim() === "nodevice" && action.what !== "answer") root.muteRinger()
      }
    }
  }

  // ---- call state over adb: "<mCallState> <telecom states>". Asked every
  // 2 s while a call is known and for 12 s after one ends (back-to-back
  // calls), once for every mirrored phone notification, and at start, so
  // calls KDE Connect never reports (call waiting, outgoing) show up too.
  //   RINGING (or state 1)          -> ringing (caller unknown unless KDE Connect named it)
  //   any live call (or state 2)    -> talking
  //   nothing live after a call     -> ended
  // "none" = no adb: only KDE Connect's own hints (ring, missed).
  property int adbSaw: 0                // 0 nothing, 1 ringing, 2 talking
  property int adbIdleChecks: 0
  property bool adbOk: true
  property real adbFailedAt: 0
  Timer { id: afterCall; interval: 12000 }
  Timer {
    id: adbPoll
    interval: 2000
    repeat: true
    running: (root.callState !== "" || afterCall.running) && !root.fake && root.adbOk
    triggeredOnStart: true
    onTriggered: root.adbCheck()
  }
  Timer { interval: 3000; running: root.listening; onTriggered: root.adbCheck() }
  function adbCheck() {
    if (root.fake) return
    if (!root.adbOk && Date.now() - root.adbFailedAt < 60000) return       // no adb: retry once a minute
    if (!adbState.running) adbState.running = true
  }
  readonly property var liveStates: ["ACTIVE", "DIALING", "CONNECTING", "ON_HOLD", "PULLING", "AUDIO_PROCESSING", "NEW", "SELECT_PHONE_ACCOUNT"]
  Process {
    id: adbState
    command: ["bash", root.adbScript, "state"]
    stdout: StdioCollector {
      onStreamFinished: {
        const answer = this.text.trim()
        if (answer === "none" || answer === "") { root.adbOk = false; root.adbFailedAt = Date.now(); return }
        root.adbOk = true
        const parts = answer.split(" "), code = parseInt(parts[0]) || 0
        const states = parts[1] && parts[1] !== "-" ? parts[1].split(",") : []
        const ringing = states.includes("RINGING") || states.includes("SIMULATED_RINGING") || (code === 1 && states.length === 0)
        const live = states.some(s => root.liveStates.includes(s)) || code === 2
        if (ringing) {
          if (root.callState !== "ringing") root.callEvent("ringing", "", "")
          root.adbSaw = 1
          root.adbIdleChecks = 0
        } else if (live) {
          if (root.callState !== "talking") root.callEvent("talking", "", "")
          root.adbSaw = 2
          root.adbIdleChecks = 0
        } else if (root.adbSaw > 0) {
          console.log("[morpher.notch] adb: call over")
          root.adbSaw = 0
          root.adbIdleChecks = 0
          root.endCall()
          afterCall.restart()
        } else if (root.callState !== "") {
          // adb never saw this call (a check from before the phone registered
          // the ring said idle): end only after 3 idle checks in a row (~6 s)
          root.adbIdleChecks++
          if (root.adbIdleChecks >= 3) {
            console.log("[morpher.notch] adb: call never seen, ending")
            root.adbIdleChecks = 0
            root.endCall()
            afterCall.restart()
          }
        }
      }
    }
  }

  // ---- card actions: ring, send the clipboard, send files ----
  function command(what) {
    if (root.deviceId === "") return
    if (what === "ring") Quickshell.execDetached(["kdeconnect-cli", "-d", root.deviceId, "--ring"])
    else if (what === "clipboard") Quickshell.execDetached(["kdeconnect-cli", "-d", root.deviceId, "--send-clipboard"])
    else if (what === "file") {
      root.cardDone()
      Quickshell.execDetached(["bash", "-c", 'morpher-file-select --title "Send to phone" --multiple | while IFS= read -r f; do [ -n "$f" ] && kdeconnect-cli -d "$1" --share "$f"; done', "phone-send", root.deviceId])
    }
  }

  // ---- KDE Connect over D-Bus ----
  // GVariant text to JS values: strings ('..' or ".."), booleans, integers
  function values(text) {
    const out = [], pattern = /'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)"|\b(true|false)\b|(-?\d+)/g
    let m
    while ((m = pattern.exec(text)) !== null) {
      if (m[1] !== undefined) out.push(m[1].replace(/\\(.)/g, "$1"))
      else if (m[2] !== undefined) out.push(m[2].replace(/\\(.)/g, "$1"))
      else if (m[3] !== undefined) out.push(m[3] === "true")
      else out.push(parseInt(m[4]))
    }
    return out
  }
  function signalLine(line) {
    if (line.indexOf("notificationPosted") >= 0) Qt.callLater(root.adbCheck)
    const m = /^(\/\S*): (\S+)\.(\w+) \((.*)\)$/.exec(line)
    if (!m) {
      if (line.indexOf("is owned by") >= 0 || line.indexOf("no owner") >= 0) readLater.restart()
      return
    }
    const path = m[1], member = m[3], v = root.values(m[4])
    if (path === "/modules/kdeconnect") { readLater.restart(); return }          // device added, removed, seen
    if (root.deviceId === "" || path.indexOf(root.deviceId) < 0) { readLater.restart(); return }
    if (member === "refreshed" && path.endsWith("/battery")) { root.charging = !!v[0]; root.setCharge(v[1]) }
    else if (member === "refreshed" && path.endsWith("/connectivity_report")) root.network = v[0] || ""
    else if (member === "callReceived") root.callEvent(v[0], v[1], v[2])
    else if (member === "shareReceived") root.fileReceived(v[0] || "")
    else if (member === "reachableChanged") { root.reachable = !!v[0]; readLater.restart() }
    else if (member === "nameChanged") root.name = v[0] || root.name
    else if (member === "pairStateChanged" || member === "pluginsChanged") readLater.restart()
  }
  Process {
    id: monitor
    command: ["bash", "-c", "exec setpriv --pdeathsig TERM gdbus monitor --session --dest org.kde.kdeconnect"]
    running: root.listening
    stdout: SplitParser { onRead: line => root.signalLine(line) }
    onExited: monitorAgain.restart()
  }
  Timer { id: monitorAgain; interval: 5000; onTriggered: monitor.running = root.listening }
  Timer { id: readLater; interval: 400; onTriggered: root.readState() }
  function readState() {
    if (!stateReader.running) stateReader.running = true
    else readLater.restart()
  }
  Process {
    id: stateReader
    running: root.listening
    command: ["bash", "-c", `
      d=org.kde.kdeconnect
      ids=$(gdbus call --session --dest $d --object-path /modules/kdeconnect --method org.kde.kdeconnect.daemon.devices false true 2>/dev/null)
      id=$(printf '%s' "$ids" | grep -o "'[^']*'" | head -1 | tr -d "'")
      [ -z "$id" ] && { echo none; exit 0; }
      P=/modules/kdeconnect/devices/$id
      g() { gdbus call --session --dest $d --object-path "$P$1" --method org.freedesktop.DBus.Properties.Get "$2" "$3" 2>/dev/null; }
      echo "id '$id'"
      echo "name $(g '' org.kde.kdeconnect.device name)"
      echo "reach $(g '' org.kde.kdeconnect.device isReachable)"
      echo "last $(sed -E "s/^([^ ]+) /'\\1' /" "$HOME/.cache/morpher/phone-battery" 2>/dev/null)"
      echo "charge $(g /battery org.kde.kdeconnect.device.battery charge)"
      echo "charging $(g /battery org.kde.kdeconnect.device.battery isCharging)"
      echo "net $(g /connectivity_report org.kde.kdeconnect.device.connectivity_report cellularNetworkType)"`]
    stdout: StdioCollector {
      onStreamFinished: {
        const lines = this.text.split("\n")
        if (lines[0].trim() === "none" || lines[0].trim() === "") { root.deviceId = ""; root.reachable = false; return }
        for (const line of lines) {
          const space = line.indexOf(" ")
          if (space < 0) continue
          const key = line.substring(0, space), v = root.values(line.substring(space + 1))
          if (v.length === 0) continue
          if (key === "id") root.deviceId = v[0]
          else if (key === "name") root.name = v[0]
          else if (key === "reach") root.reachable = !!v[0]
          else if (key === "last") { root.savedId = String(v[0]); root.savedCharge = v.length > 1 ? v[1] : -1 }
          else if (key === "charge") root.setCharge(v[0])
          else if (key === "charging") root.charging = !!v[0]
          else if (key === "net") root.network = v[0]
        }
        console.log("[morpher.notch] phone: " + root.name + " reachable=" + root.reachable + " " + root.charge + "%" + (root.chargeIsOld ? " (last known)" : ""))
      }
    }
  }

  // ---- test fakes ----
  function fakeCommand(cmd, a, b) {
    if (cmd === "connect") {
      root.fake = true
      if (root.name === "") root.name = "Test phone"
      if (root.charge < 0) root.charge = 62
    }
    else if (cmd === "disconnect") root.fake = false
    else if (cmd === "battery") { root.charge = parseInt(a); root.charging = b === "true" }
    else if (cmd === "ring") root.callEvent("ringing", b || "+1 555 0100", a)
    else if (cmd === "answer") root.callEvent("talking", root.callNumber, root.callName)
    else if (cmd === "end") root.endCall()
    else if (cmd === "missed") root.callEvent("missedCall", b || "+1 555 0100", a)
    else if (cmd === "file") root.fileReceived(a.startsWith("file://") ? a : "file://" + a)
    else if (cmd === "real") { root.fake = false; root.readState() }
    else if (cmd === "clearmissed") root.missed = []
  }

  // ---- in the island ----
  property string lastMode: "idle"
  onModeChanged: {
    const now = root.mode, was = root.lastMode
    root.lastMode = now
    // something happened on the phone: back from hidden, in as the newest
    if (now !== "idle" && now !== was) { root.panel.strip.forceNewest = root.activityId; root.unhide() }
    Qt.callLater(root.panel.strip.update)
  }
  onRingStarted: root.panel.clearForAlert()
  onFileReceived: url => { const shelf = root.module("shelf"); if (shelf) shelf.take(url) }
  onCardDone: root.shutCard()
  // the missed calls count as seen once the card closes
  onCardOpenChanged: if (!root.cardOpen && root.missed.length > 0) root.missed = []
  Component.onDestruction: root.bindEscape(false)
  // a click on the ringing call after Esc: the alert again
  function stripClick() {
    if (root.callState !== "ringing" || !root.alertDismissed) return false
    root.alertDismissed = false
    return true
  }
  function fakes() {
    const on = []
    if (root.fake) on.push("phone")
    if (root.callState !== "") on.push("call")
    if (root.missed.length > 0) on.push("missed")
    return on
  }
  Command {
    target: "activity.phone"
    enabled: !!root.panel && root.panel.isCardHost
    // connect | disconnect | battery <pct> <charging> | ring <name> <number> | answer | end |
    // missed <name> <number> | clearmissed | file <path> | real | open | close
    // (IPC needs all 3 args: pass "" for unused ones)
    function fake(cmd: string, a: string, b: string): void {
      if (cmd === "open") root.panel.openCard = root.activityId
      else if (cmd === "close") root.shutCard()
      else root.fakeCommand(cmd, a, b)
    }
    // Esc while the incoming-call alert shows (temporary Hyprland bind)
    function dismiss(): void { root.dismissAlert() }
  }
}
