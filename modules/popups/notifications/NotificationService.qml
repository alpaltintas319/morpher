import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import "../../../core/brain/util"
import "../../../Island"
import "Notif.js" as Notif
import "../../../core/brain/bus"
import "../../../core/compositor"

// The notification daemon. It owns no window: the notch shows the preview and
// the control center lists popupModel (both read MorpherBus.notif).
//
// popupModel = notifications "on screen", newest first. Each one also lives in
// ~/.local/state/morpher/notifications/<timestamp>-<id>.json so it survives a
// shell restart; when it leaves (pushed out by the 10 newer ones, dismissed,
// clicked) the file moves into history/, which keeps the newest 10. showRecentHistory() puts those 10
// back into popupModel (the control center does this every time it opens).
// DND: silenced notifications go straight into history.
// kdeconnectd's own call notification is held in kdeCallNotif for the phone
// module instead of being shown.
Item {
  id: root

  property var shell: null   // set by the service loader

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateDir: home + "/.local/state/morpher/"
  readonly property string popupDir: stateDir + "notifications/"
  readonly property string historyDir: popupDir + "history/"
  readonly property string imagesDir: popupDir + "images/"
  readonly property int historyLimit: 10
  readonly property int normal: NotificationUrgency.Normal

  property alias popupModel: popupModel
  ListModel { id: popupModel }

  // live Notification objects by id, kept out of the model (see Notif.snapshot)
  property var liveRefs: ({})
  // rows from an earlier shell or a history replay, by file name: their ids
  // belong to an old server, so they must never match a live notification
  property var restoredPopups: ({})
  function isRestoredRow(row) { return !!row && !!root.restoredPopups[Notif.fileName(row)] }

  // ---- Do Not Disturb (survives reloads and restarts: notifications.json) ----
  PersistentProperties {
    id: persisted
    reloadableId: "morpher-notifications"
    property bool doNotDisturb: false
    onDoNotDisturbChanged: if (!root.hydrating) root.saveSettings()
  }
  readonly property alias doNotDisturb: persisted.doNotDisturb
  function setDoNotDisturb(value) { persisted.doNotDisturb = !!value }
  property bool hydrating: false
  property bool settingsLoaded: false
  FileView {
    id: settingsFile
    path: root.stateDir + "notifications.json"
    atomicWrites: true
    printErrors: false
    onLoaded: root.loadSettings(text())
    onLoadFailed: root.loadSettings("")
  }
  Timer { id: saveDelay; interval: 200; onTriggered: settingsFile.setText(JSON.stringify({ version: 3, dnd: persisted.doNotDisturb }, null, 2) + "\n") }
  function saveSettings() { if (root.settingsLoaded) saveDelay.restart() }
  function loadSettings(raw) {
    if (root.settingsLoaded) return   // FileView can load twice at startup
    const s = Notif.parseSettings(raw)
    if (s.dnd !== null) {
      root.hydrating = true
      persisted.doNotDisturb = s.dnd
      root.hydrating = false
    }
    root.settingsLoaded = true
    if (s.legacy) root.saveSettings()   // drop the old history payload once
  }

  property var allowRules: []
  FileView {
    path: root.stateDir + "settings/dnd-allow.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.allowRules = Notif.parseRules(text())
    onLoadFailed: root.allowRules = []
  }

  // how long a popup would have stayed (critical: forever; low 5-30 s;
  // normal 8-30 s): only decides which popups a restart brings back
  function lifetime(urgency, expireTimeout) {
    if (urgency === NotificationUrgency.Critical) return 0
    let asked = Number(expireTimeout || 0)
    asked = isFinite(asked) && asked > 0 ? Math.round(asked) : 0
    return Math.min(30000, Math.max(urgency === NotificationUrgency.Low ? 5000 : 8000, asked))
  }
  // The list keeps the newest 10 (the control center shows it); nothing
  // leaves by timer. A newer notification pushes the oldest into history.
  // The notch's preview has its own short timer.
  function trim() {
    while (popupModel.count > root.historyLimit) root.removePopup(popupModel.count - 1, "expire")
  }

  // ---- incoming ----
  NotificationServer {
    keepOnReload: false
    imageSupported: true
    actionsSupported: true
    bodyMarkupSupported: true
    bodyHyperlinksSupported: true
    persistenceSupported: true
    onNotification: n => root.receive(n)
  }

  property var kdeCallNotif: null
  // kdeconnectd's call: the exact "Mute Call" action and "call" in the text
  // (a loose "Mute" match also caught chat apps). Every KDE Connect
  // notification is logged so a miss can be checked.
  function isKdeCall(n) {
    const app = String(n.appName || "")
    if (!/kde ?connect/i.test(app)) return false
    const names = (n.actions || []).map(a => String(a.text || ""))
    const text = String(n.summary || "") + " | " + String(n.body || "")
    const isCall = names.some(t => /^\s*mute call\s*$/i.test(t)) && /call/i.test(text)
    console.log("[morpher.notifications] KDE Connect notif: app=" + app + " text=" + text.substring(0, 80) + " actions=[" + names.join(", ") + "] call=" + isCall)
    return isCall
  }

  function receive(n) {
    n.tracked = true   // else the object dies when this handler returns
    if (root.isKdeCall(n)) {
      root.kdeCallNotif = n
      n.closed.connect(reason => {
        console.log("[morpher.notifications] KDE Connect call notification CLOSED reason=" + reason)
        if (root.kdeCallNotif === n) root.kdeCallNotif = null
      })
      console.log("[morpher.notifications] KDE Connect call notification held for the notch")
      return
    }
    const snap = Notif.snapshot(n, Date.now())
    const id = snap.originalId
    root.liveRefs[id] = n
    n.closed.connect(() => { if (root.liveRefs[id] === n) delete root.liveRefs[id] })

    if (root.doNotDisturb && !Notif.bypassesDnd(n, NotificationUrgency.Critical) && !Notif.allowed(n, root.allowRules)) {
      if (!Notif.ephemeral(n)) { root.writeSilenced(n, snap); return }
      delete root.liveRefs[id]
      n.tracked = false
      return
    }

    root.persist(snap)
    // replaces_id updates land on this same object: copy them into the row
    for (const s of ["summaryChanged", "bodyChanged", "appNameChanged", "appIconChanged",
                     "imageChanged", "urgencyChanged", "expireTimeoutChanged", "hintsChanged"])
      if (n[s] && typeof n[s].connect === "function") n[s].connect(() => root.refresh(n, id, snap.timestamp))
    // later: mutating the model while the notch's Repeater builds can crash
    Qt.callLater(() => {
      // a row with the same id is the one this replaces; its file goes
      // (not to history: this row archives itself later). Restored rows
      // only share the id by chance and stay.
      for (let i = popupModel.count - 1; i >= 0; i--) {
        const row = popupModel.get(i)
        if (!row) continue
        if (row.originalId < 0) { popupModel.remove(i); continue }   // "No recent notifications"
        if (row.originalId !== id || root.isRestoredRow(row)) continue
        if (Notif.fileName(row) !== Notif.fileName(snap)) root.deleteFile(row)
        popupModel.remove(i)
      }
      popupModel.insert(0, snap)
      root.trim()
      root.refresh(n, id, snap.timestamp)   // an update that came while waiting
    })
  }

  function refresh(n, id, timestamp) {
    if (root.liveRefs[id] !== n) return
    let next
    try { next = Notif.updated(n, id, timestamp) } catch (e) { return }
    for (let i = 0; i < popupModel.count; i++) {
      const row = popupModel.get(i)
      if (!row || row.originalId !== id || row.timestamp !== timestamp) continue
      if (!Notif.changed(row, next)) return
      for (const r of Notif.ROLES) popupModel.setProperty(i, r, next[r])
      root.persist(next)
      return
    }
  }

  // DND-silenced: written to history, and held until the content stops
  // changing (letting go tells the sender it closed, and Chromium then
  // deletes the avatar)
  function writeSilenced(n, written) {
    root.writeHistory(written, () => {
      let next = null
      try { next = Notif.updated(n, written.originalId, written.timestamp) } catch (e) {}
      if (next && Notif.changed(written, next)) { root.writeSilenced(n, next); return }
      if (root.liveRefs[written.originalId] === n) delete root.liveRefs[written.originalId]
      try { n.tracked = false } catch (e) {}
    })
  }

  // ---- leaving ----
  function dismissPopup(index) { root.removePopup(index, "dismiss") }
  function expirePopup(index) { root.removePopup(index, "expire") }
  function removePopup(index, reason) {
    if (index < 0 || index >= popupModel.count) return
    const row = popupModel.get(index)
    const restored = root.isRestoredRow(row)
    const ref = !restored && row && row.originalId >= 0 ? root.liveRefs[row.originalId] : null
    if (row) {
      root.archive(row)
      if (restored) delete root.restoredPopups[Notif.fileName(row)]
    }
    popupModel.remove(index)
    try {
      if (ref && ref.tracked) {
        if (reason === "expire" && typeof ref.expire === "function") ref.expire()
        else ref.dismiss()
      }
    } catch (e) {}
  }
  function clearPopups() { while (popupModel.count > 0) root.dismissPopup(0) }

  // click: Morpher's own argv action, else the sender's "default" action,
  // else focus the sender's window (chat apps rarely register one)
  function invokePopupDefault(index) {
    if (index < 0 || index >= popupModel.count) return
    const row = popupModel.get(index)
    const argv = Notif.execArgv(row ? row.execArgv : "")
    if (argv) {
      Util.execArgv(argv)
      root.dismissPopup(index)
      return
    }
    const ref = row && !root.isRestoredRow(row) ? root.liveRefs[row.originalId] : null
    let done = false
    try {
      for (const a of ref && ref.actions ? ref.actions : []) {
        if (a && a.identifier === "default") { a.invoke(); done = true; break }
      }
    } catch (e) {
      console.warn("invoke default failed:", e)
    }
    if (!done && row && row.app) {
      focusProc.command = Compositor.argv(["focus-app", String(row.app)])
      focusProc.running = true
    }
    root.dismissPopup(index)
  }
  Process { id: focusProc }

  // ---- files: one job at a time, in order (a delete after a write wins) ----
  property var jobs: []
  property var jobDone: null
  function queue(job) {
    root.jobs = root.jobs.concat([job])
    root.next()
  }
  function next() {
    if (jobProc.running || readProc.running || root.jobs.length === 0) return
    const job = root.jobs[0]
    root.jobs = root.jobs.slice(1)
    if (job.read) {
      // the history read waits its turn, so it sees exactly what was there
      root.readQueued = false
      readProc.command = ["bash", "-c", 'awk 1 "$1"/*.json 2>/dev/null || true', "--", root.historyDir]
      readProc.running = true
      return
    }
    jobProc.command = job.command
    root.jobDone = job.done || null
    jobProc.running = true
  }
  Process {
    id: jobProc
    onExited: {
      const done = root.jobDone
      root.jobDone = null
      if (done) {
        try { done() } catch (e) { console.warn("notifications: file job callback failed:", e) }
      }
      root.next()
    }
  }

  // image copies: at most 5 MB each, 5 s, through a temp file (the sender
  // owns the source; it may grow or block)
  readonly property string copyImages:
    "while (( $# >= 2 )); do\n" +
    "  if [[ -f $1 ]] && timeout 5 head -c 5242881 -- \"$1\" > \"$2.tmp\" 2>/dev/null &&\n" +
    "     (( $(stat -c%s -- \"$2.tmp\") <= 5242880 )); then mv -f -- \"$2.tmp\" \"$2\"; else rm -f -- \"$2.tmp\"; fi\n" +
    "  shift 2\n" +
    "done\n"
  // keep the newest $limit files in $hist (names start with the time)
  readonly property string trimHistory:
    "ls -1 \"$hist\" 2>/dev/null | sort -n | head -n \"-$limit\" | while IFS= read -r stale; do rm -f \"$hist/$stale\" \"$imgs/${stale%.json}\"-*; done"

  function persist(entry) {
    const p = Notif.persistable(entry, root.imagesDir)
    root.queue({ command: ["bash", "-c",
      "mkdir -p \"$1\" \"$2\" || exit 0\n" +
      "dir=\"$1\" json=\"$3\" name=\"$4\"\n" +
      "shift 4\n" + root.copyImages +
      "printf '%s\\n' \"$json\" > \"$dir/$name\"", "--",
      root.popupDir, root.imagesDir, Notif.serialize(p.entry, root.normal), Notif.fileName(entry)].concat(p.copies) })
  }
  function deleteFile(row) {
    root.queue({ command: ["bash", "-c", 'rm -f "$1/$2.json" "$3/$2"-*', "--", root.popupDir, Notif.stem(row), root.imagesDir] })
  }
  // on screen -> history (rows that never had a file just fail the mv)
  function archive(row) {
    root.queue({ command: ["bash", "-c",
      "mkdir -p \"$1\" || exit 0\n" +
      "hist=\"$1\" limit=\"$2\" imgs=\"$5\"\n" +
      "mv -f \"$4/$3\" \"$1/$3\" 2>/dev/null || exit 0\n" + root.trimHistory, "--",
      root.historyDir, String(root.historyLimit), Notif.fileName(row), root.popupDir, root.imagesDir] })
  }
  function writeHistory(entry, done) {
    const p = Notif.persistable(entry, root.imagesDir)
    root.queue({ done: done, command: ["bash", "-c",
      "mkdir -p \"$1\" \"$5\" || exit 0\n" +
      "hist=\"$1\" limit=\"$2\" name=\"$3\" json=\"$4\" imgs=\"$5\"\n" +
      "shift 5\n" + root.copyImages +
      "printf '%s\\n' \"$json\" > \"$hist/$name\" || exit 0\n" + root.trimHistory, "--",
      root.historyDir, String(root.historyLimit), Notif.fileName(entry), Notif.serialize(p.entry, root.normal), root.imagesDir].concat(p.copies) })
  }
  function clearHistory() {
    root.queue({ command: ["bash", "-c",
      "for f in \"$1\"/*.json; do\n" +
      "  [[ -e $f ]] || continue\n" +
      "  stale=\"${f##*/}\"\n" +
      "  rm -f \"$f\" \"$2/${stale%.json}\"-*\n" +
      "done", "--", root.historyDir, root.imagesDir] })
  }

  // ---- history replay ----
  property bool readQueued: false
  property var carryOver: []
  function showRecentHistory() {
    if (readProc.running || root.readQueued) return "ok"
    // the toasts on screen now are the newest of all; they are archived by
    // the replay itself, after the read has started, so hand them over here
    const rows = []
    for (let i = 0; i < popupModel.count; i++) {
      const r = popupModel.get(i)
      if (!r || r.originalId < 0) continue   // the "No recent notifications" row
      rows.push(Notif.persistable({ id: r.id, originalId: r.originalId, app: r.app, appIcon: r.appIcon, summary: r.summary,
                                    body: r.body, image: r.image, glyph: r.glyph || "", execArgv: r.execArgv || "",
                                    urgency: r.urgency, timestamp: r.timestamp }, root.imagesDir).entry)
    }
    root.carryOver = rows
    root.readQueued = true
    root.queue({ read: true })
    return "ok"
  }
  Process {
    id: readProc
    onExited: root.next()
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const rows = Notif.historyRows(text, root.carryOver, root.normal, root.historyLimit)
        root.carryOver = []
        if (rows.length === 0) {
          if (popupModel.count > 0 && popupModel.get(0).originalId < 0) return
          popupModel.insert(0, { id: -1, originalId: -1, app: "morpher-action", appIcon: "", summary: "No recent notifications",
                                 body: "", image: "", glyph: "󰂚", execArgv: "", urgency: NotificationUrgency.Low,
                                 expireTimeout: 0, timestamp: Date.now() })
          return
        }
        root.clearPopups()
        for (const r of rows) {
          root.restoredPopups[Notif.fileName(r)] = true
          popupModel.append(r)
        }
      }
    }
  }

  // ---- startup: bring back what was on screen when the last shell died ----
  Process {
    id: restoreProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const now = Date.now()
        const live = []
        for (const e of Notif.parseFiles(text, root.normal)) {
          const life = root.lifetime(e.urgency, e.expireTimeout)
          if (Notif.expired(e, life, now)) { root.archive(e); continue }
          // full lifetime again after a restart, saved as a deadline so a
          // second restart judges it by that
          if (life > 0) {
            e.deadline = now + life
            root.persist(e)
            delete e.deadline
          }
          live.push(e)
        }
        if (live.length === 0) return
        Qt.callLater(() => {
          for (const e of live) {
            let same = false
            for (let k = 0; k < popupModel.count; k++) {
              const row = popupModel.get(k)
              if (row && row.originalId === e.originalId && row.timestamp === e.timestamp) { same = true; break }
            }
            if (same) continue
            root.restoredPopups[Notif.fileName(e)] = true
            popupModel.append(e)
          }
          root.trim()
        })
      }
    }
  }
  Process { id: mkdirProc; command: ["mkdir", "-p", root.stateDir, root.popupDir, root.historyDir, root.imagesDir] }
  Component.onCompleted: {
    MorpherBus.notif = root
    mkdirProc.running = true
    Qt.callLater(() => {
      settingsFile.reload()
      restoreProc.command = ["bash", "-c", 'awk 1 "$1"/*.json 2>/dev/null || true', "--", root.popupDir]
      restoreProc.running = true
      // image copies left without a json by a restart mid-job (queued, so
      // copies in flight are not mistaken for leftovers)
      root.queue({ command: ["bash", "-c",
        "for img in \"$3\"/*; do\n" +
        "  [[ -e $img ]] || continue\n" +
        "  [[ $img == *.tmp ]] && { rm -f -- \"$img\"; continue; }\n" +
        "  stem=\"${img##*/}\"\n" +
        "  stem=\"${stem%-*}\"\n" +
        "  [[ -e $1/$stem.json || -e $2/$stem.json ]] || rm -f \"$img\"\n" +
        "done", "--", root.popupDir, root.historyDir, root.imagesDir] })
    })
  }

  Command {
    target: "notifications"
    function dndState(): string { return root.doNotDisturb ? "on" : "off" }
    function toggleDnd(): string { root.setDoNotDisturb(!root.doNotDisturb); return dndState() }
    function setDnd(value: string): string {
      root.setDoNotDisturb(["true", "1", "on", "yes"].indexOf(String(value || "").toLowerCase()) >= 0)
      return dndState()
    }
    function isDnd(): string { return dndState() }
    function showHistory(): string { return root.showRecentHistory() }
    // forgets history; what is on screen stays
    function clear(): string { root.clearHistory(); return "ok" }
    function dismissAll(): string { root.clearPopups(); return "ok" }
    function dismissOne(): string {
      if (popupModel.count === 0) return "none"
      root.dismissPopup(0)
      return "ok"
    }
    function invokeLast(): string {
      if (popupModel.count === 0) return "none"
      root.invokePopupDefault(0)
      return "ok"
    }
    // by summary text (the first-run notifications use it)
    function dismiss(summary: string): string {
      const needle = String(summary || "")
      if (!needle) return "none"
      let hit = false
      for (let i = popupModel.count - 1; i >= 0; i--) {
        const row = popupModel.get(i)
        if (row && String(row.summary || "").indexOf(needle) !== -1) { root.dismissPopup(i); hit = true }
      }
      return hit ? "ok" : "none"
    }
    function ping(): string { return "ok" }
  }
}
