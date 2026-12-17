import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../core/brain/util"

// AI agent usage (Claude Code, Codex, Fireworks, ...). The numbers are made by
// morpher-agent-usage-update, which writes one JSON record per agent into
// ~/.local/state/morpher/agents/usage/<id>.json; this only reads them.
// An agent shows when it is enabled in settings and has any numbers.
//
// Optional sync (settings syncMode On + syncDir): this machine's numbers are
// written to <syncDir>/<device>.json and every snapshot found there is merged
// in. Counts from different machines add up; account-wide numbers
// (scope "account") take the largest instead; active days are united by date.
// Rate limits and balances belong to the account and never travel.
Item {
  id: root
  visible: false

  property var settings: ({})
  function setting(name, fallback) {
    const v = root.settings ? root.settings[name] : undefined
    return v === undefined || v === null ? fallback : v
  }
  function enabled(id) {
    const p = root.settings && root.settings.providers ? root.settings.providers[id] : null
    return !p || p.enabled !== false
  }
  function num(v) {
    const n = Number(v || 0)
    return isFinite(n) ? Math.round(n) : 0
  }

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string usageDir: (Quickshell.env("XDG_STATE_HOME") || root.home + "/.local/state") + "/morpher/agents/usage"

  // ---- the records ----
  property var ids: []
  property int revision: 0
  readonly property var records: {
    const r = root.revision
    const out = []
    for (let i = 0; i < files.count; i++) {
      const f = files.objectAt(i)
      if (f && f.record) out.push(f.record)
    }
    return out
  }
  Process {
    id: listProc
    command: ["find", root.usageDir, "-maxdepth", "1", "-name", "*.json", "-printf", "%f\n"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const found = String(text || "").split("\n").map(s => s.trim()).filter(s => s.endsWith(".json")).map(s => s.slice(0, -5)).sort()
        // same list: keep the readers instead of rebuilding them
        if (JSON.stringify(found) !== JSON.stringify(root.ids)) root.ids = found
      }
    }
  }
  function rescan() { if (!listProc.running) listProc.running = true }
  Instantiator {
    id: files
    model: root.ids
    delegate: FileView {
      required property var modelData
      property var record: null
      path: root.usageDir + "/" + modelData + ".json"
      watchChanges: true
      printErrors: false
      onFileChanged: reload()
      onLoaded: {
        try {
          const r = JSON.parse(String(text() || ""))
          record = r && typeof r === "object" ? r : null
        } catch (e) {
          console.warn("agents", "Ignoring bad usage record", path, e)
          record = null
        }
      }
      onLoadFailed: record = null
      onRecordChanged: root.changed()
    }
    onObjectAdded: root.changed()
    onObjectRemoved: root.changed()
  }
  function changed() {
    root.revision++
    root.retryLater()
    root.syncSoon()
  }
  Component.onCompleted: { root.rescan(); root.syncSoon() }

  // ---- updating ----
  // normal = all collectors; limits = only the fast-changing rate limits
  // (when the panel opens); force = rescan everything (Enter).
  property string queued: ""
  Timer {
    interval: Math.max(30, Number(root.setting("refreshIntervalSec", 900))) * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.update("normal")
  }
  function update(kind, only) {
    if (updateProc.running) {
      // one rerun at most; force beats the cheaper kinds
      if (kind === "force" || root.queued === "") root.queued = kind
      return
    }
    const cmd = [Util.localPath(Qt.resolvedUrl("morpher-agent-usage-update"))]
    if (kind === "force") cmd.push("--force")
    if (kind === "limits") cmd.push("--limits-only")
    const providers = root.settings && root.settings.providers ? root.settings.providers : {}
    for (const id in providers) if (providers[id] && providers[id].enabled === false) cmd.push("--except", id)
    updateProc.command = cmd.concat(only || [])
    updateProc.running = true
  }
  Process {
    id: updateProc
    onExited: {
      root.rescan()
      if (root.queued !== "") { const k = root.queued; root.queued = ""; root.update(k) }
    }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") console.warn("agents", text.trim()) }
  }
  // A collector that could not reach its limits at all (often right after
  // login, before the network) sets retryAdvised: try just those again in 30 s.
  property var retryIds: []
  Timer { id: retry; interval: 30000; onTriggered: root.update("limits", root.retryIds) }
  function retryLater() {
    root.retryIds = root.records.filter(r => r.retryAdvised === true && root.enabled(String(r.id || ""))).map(r => String(r.id))
    if (root.retryIds.length > 0) retry.restart(); else retry.stop()
  }

  // ---- what the panel shows: one entry per agent ----
  readonly property var providers: {
    const r = root.revision, s = root.syncRevision
    const out = [], local = {}
    for (const rec of root.records) {
      if (!rec.id) continue
      const id = String(rec.id)
      local[id] = true
      if (!root.enabled(id)) continue
      const p = root.entry(rec)
      if (root.hasData(p)) out.push(p)
    }
    // agents that only ran on other machines still get an entry (no limits)
    const merged = root.syncOn && root.merged.providers ? root.merged.providers : {}
    for (const id in merged) {
      if (local[id] || !root.enabled(id)) continue
      const p = root.entry({ id: id, name: merged[id].providerName || id })
      if (root.hasData(p)) out.push(p)
    }
    return out
  }
  function hasData(p) {
    return p.totalPrompts > 0 || p.totalSessions > 0 || p.activeDays > 0 || p.todayPrompts > 0
           || p.todaySessions > 0 || p.limits.length > 0 || !!p.balance
  }
  function balanceOf(raw) {
    if (!raw || typeof raw !== "object") return null
    const left = Number(raw.remaining), funded = Number(raw.funded)
    if (!isFinite(left) || left < 0) return null
    return { remaining: left, funded: isFinite(funded) && funded > 0 ? funded : 0, spent: Math.max(0, Number(raw.spent) || 0),
             currency: String(raw.currency || "USD"), estimated: raw.estimated === true }
  }
  function entry(rec) {
    const id = String(rec.id)
    const m = root.syncOn && root.merged.providers ? root.merged.providers[id] || null : null
    const src = m || rec
    return {
      providerId: id,
      providerName: String(rec.name || id),
      ready: rec.ready === true || !!m,
      usageStatusText: String(rec.usageStatusText || ""),
      authHelpText: String(rec.authHelpText || ""),
      limits: Array.isArray(rec.limits) ? rec.limits : [],
      tierLabel: String(rec.tierLabel || ""),
      balance: root.balanceOf(rec.balance),
      todayPrompts: root.num(src.todayPrompts),
      todaySessions: root.num(src.todaySessions),
      todayTotalTokens: root.num(src.todayTotalTokens),
      todayTokensByModel: src.todayTokensByModel || ({}),
      recentDays: src.recentDays || [],
      totalPrompts: root.num(src.totalPrompts),
      totalSessions: root.num(src.totalSessions),
      activeDays: root.num(src.activeDays),
      modelUsage: src.modelUsage || ({}),
      hasLocalStats: src.hasLocalStats !== false,
      hasPromptStats: src.hasPromptStats !== false,
      syncEnabled: !!m,
      syncDeviceCount: m ? Number(m.deviceCount || root.merged.deviceCount || 0) : 0,
      syncUpdatedAt: root.merged.updatedAt || ""
    }
  }

  // ---- sync ----
  readonly property bool syncOn: {
    const v = root.setting("syncMode", root.setting("syncEnabled", false))
    const on = v === true || ["on", "enabled", "true", "yes", "1"].indexOf(String(v || "").trim().toLowerCase()) >= 0
    return on && String(root.setting("syncDir", "")).trim() !== ""
  }
  readonly property string syncDir: {
    const v = String(root.setting("syncDir", "")).trim()
    if (v === "" || v === "~") return v === "~" ? root.home : ""
    if (v.startsWith("~/")) return root.home + v.substring(1)
    if (v.startsWith("$HOME/")) return root.home + v.substring(5)
    return v.startsWith("/") ? v : root.home + "/" + v
  }
  property string hostname: ""
  FileView { path: "/etc/hostname"; printErrors: false; onLoaded: root.hostname = String(text() || "").trim() }
  // names safe for a file: letters, digits, _ . - only
  function safeName(raw, max) {
    let v = String(raw || "").replace(/[^A-Za-z0-9_.-]+/g, "-").replace(/^[._-]+|[._-]+$/g, "")
    return v.length > max ? v.substring(0, max) : v
  }
  function deviceName(raw) {
    const v = String(raw || "").trim() || Quickshell.env("HOSTNAME") || root.hostname || Quickshell.env("HOST") || Quickshell.env("USER") || "device"
    return root.safeName(v, 80) || "device"
  }
  readonly property string syncFile: {
    let f = root.safeName(String(root.setting("syncFileName", "")).trim().split("/").pop(), 1000)
    if (f === "") f = root.deviceName(root.setting("syncDeviceId", "")) + ".json"
    if (!/\.json$/i.test(f)) f += ".json"
    return f.length > 100 ? f.substring(0, 95) + ".json" : f
  }
  readonly property string deviceId: root.deviceName(String(root.setting("syncDeviceId", "")) || root.syncFile.replace(/\.json$/i, ""))
  property var merged: ({})
  property int syncRevision: 0
  property string syncStatus: ""
  property bool syncAgain: false
  readonly property bool syncBusy: mkdirProc.running || readProc.running
  onSyncOnChanged: {
    if (root.syncOn) { root.syncSoon(); return }
    syncDelay.stop()
    root.syncAgain = false
    root.merged = ({})
    root.syncStatus = ""
    root.syncRevision++
  }
  onSyncDirChanged: root.syncSoon()
  onSyncFileChanged: root.syncSoon()
  onDeviceIdChanged: root.syncSoon()
  function syncSoon() { if (root.syncOn) syncDelay.restart() }
  Timer {
    id: syncDelay
    interval: 1000
    onTriggered: {
      if (!root.syncOn) return
      if (root.syncBusy) { root.syncAgain = true; return }
      root.syncAgain = false
      root.syncStatus = ""
      mkdirProc.command = ["mkdir", "-p", root.syncDir]
      mkdirProc.running = true
    }
  }
  function syncDone() {
    if (root.syncAgain && root.syncOn) { root.syncAgain = false; root.syncSoon() }
  }
  FileView {
    id: snapshotFile
    path: root.syncOn ? root.syncDir + "/" + root.syncFile : root.home + "/.cache/morpher/agents-disabled.json"
    atomicWrites: true
    printErrors: false
  }
  Process {
    id: mkdirProc
    onExited: code => {
      if (code !== 0 || !root.syncOn) {
        if (code !== 0 && root.syncOn) root.syncStatus = "Usage sync mkdir failed"
        root.syncDone()
        return
      }
      snapshotFile.setText(JSON.stringify(root.snapshot(), null, 2) + "\n")
      Qt.callLater(() => {
        if (!root.syncOn) { root.syncDone(); return }
        readProc.command = ["bash", "-c", 'shopt -s nullglob; for f in "$1"/*.json; do [[ -f $f ]] || continue; printf "===%s===\\n" "$f"; cat "$f"; printf "\\n=== EOM ===\\n"; done', "sync", root.syncDir]
        readProc.running = true
      })
    }
  }
  Process {
    id: readProc
    onExited: code => {
      if (code !== 0 && root.syncOn) root.syncStatus = "Usage sync scan failed"
      root.syncDone()
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const snaps = []
        for (const part of String(text || "").split("\n=== EOM ===\n")) {
          const m = part.match(/^\n?===(.+)===\n([\s\S]*)$/)
          if (!m) continue
          try {
            const s = JSON.parse(m[2].trim())
            if (s && s.providers) snaps.push(s)
          } catch (e) { console.warn("agents/sync", "Ignoring bad snapshot", m[1], e) }
        }
        root.merged = root.merge(snaps)
        root.syncStatus = ""
        root.syncRevision++
      }
    }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: if (text.trim() !== "") console.warn("agents/sync", text.trim()) }
  }

  function day(d) {
    return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0")
  }
  // this machine's snapshot (field names kept so older versions still merge it)
  function snapshot() {
    const providers = {}
    for (const r of root.records) {
      if (!r.id || !root.enabled(String(r.id))) continue
      providers[String(r.id)] = {
        providerId: String(r.id), providerName: String(r.name || r.id), ready: r.ready === true,
        hasLocalStats: r.hasLocalStats !== false, hasPromptStats: r.hasPromptStats !== false, scope: String(r.scope || "device"),
        todayPrompts: root.num(r.todayPrompts), todaySessions: root.num(r.todaySessions), todayTotalTokens: root.num(r.todayTotalTokens),
        todayTokensByModel: JSON.parse(JSON.stringify(r.todayTokensByModel || {})), recentDays: JSON.parse(JSON.stringify(r.recentDays || [])),
        totalPrompts: root.num(r.totalPrompts), totalSessions: root.num(r.totalSessions), activeDays: root.num(r.activeDays),
        activeDates: JSON.parse(JSON.stringify(r.activeDates || [])), modelUsage: JSON.parse(JSON.stringify(r.modelUsage || {}))
      }
    }
    return { schemaVersion: 1, deviceId: root.deviceId, updatedAt: new Date().toISOString(), providers: providers }
  }
  function merge(snaps) {
    const dates = []
    for (let k = 6; k >= 0; k--) { const d = new Date(); d.setDate(d.getDate() - k); dates.push(root.day(d)) }
    const devices = {}, acc = {}
    const add = (sum, a, b) => sum ? root.num(a) + root.num(b) : Math.max(root.num(a), root.num(b))
    const addAll = (sum, into, from) => { for (const k in from || {}) into[k] = add(sum, into[k], from[k]) }
    for (const snap of snaps) {
      const dev = root.deviceName(snap.deviceId || "device")
      devices[dev] = true
      for (const id in snap.providers || {}) {
        const s = snap.providers[id] || {}
        if (!acc[id]) {
          const byDay = {}
          for (const d of dates) byDay[d] = 0
          acc[id] = { providerName: "", ready: false, hasLocalStats: false, hasPromptStats: false, todayPrompts: 0, todaySessions: 0,
                      todayTotalTokens: 0, todayTokensByModel: {}, byDay: byDay, totalPrompts: 0, totalSessions: 0, activeDays: 0,
                      activeDates: {}, modelUsage: {}, devices: {} }
        }
        const a = acc[id]
        const sum = String(s.scope || "device") !== "account"
        a.devices[dev] = true
        if (s.providerName && a.providerName === "") a.providerName = String(s.providerName)
        a.ready = a.ready || s.ready === true
        a.hasLocalStats = a.hasLocalStats || s.hasLocalStats !== false
        a.hasPromptStats = a.hasPromptStats || s.hasPromptStats !== false
        for (const k of ["todayPrompts", "todaySessions", "todayTotalTokens", "totalPrompts", "totalSessions"]) a[k] = add(sum, a[k], s[k])
        for (const d of Array.isArray(s.activeDates) ? s.activeDates : []) a.activeDates[String(d)] = true
        a.activeDays = Math.max(a.activeDays, root.num(s.activeDays))
        addAll(sum, a.todayTokensByModel, s.todayTokensByModel)
        for (const d of Array.isArray(s.recentDays) ? s.recentDays : []) {
          const key = String((d || {}).date || "")
          if (a.byDay[key] !== undefined) a.byDay[key] = add(sum, a.byDay[key], d.messageCount)
        }
        for (const model in s.modelUsage || {}) {
          if (!a.modelUsage[model]) a.modelUsage[model] = { inputTokens: 0, outputTokens: 0, cacheReadInputTokens: 0, cacheCreationInputTokens: 0 }
          addAll(sum, a.modelUsage[model], s.modelUsage[model])
        }
      }
    }
    const providers = {}
    for (const id in acc) {
      const a = acc[id]
      const devs = Object.keys(a.devices).sort()
      providers[id] = {
        providerId: id, providerName: a.providerName, ready: a.ready || devs.length > 0,
        hasLocalStats: a.hasLocalStats, hasPromptStats: a.hasPromptStats,
        todayPrompts: a.todayPrompts, todaySessions: a.todaySessions, todayTotalTokens: a.todayTotalTokens,
        todayTokensByModel: a.todayTokensByModel, recentDays: dates.map(d => ({ date: d, messageCount: a.byDay[d] || 0 })),
        totalPrompts: a.totalPrompts, totalSessions: a.totalSessions,
        activeDays: Math.max(a.activeDays, Object.keys(a.activeDates).length),
        modelUsage: a.modelUsage, deviceCount: devs.length, devices: devs
      }
    }
    return { schemaVersion: 1, updatedAt: new Date().toISOString(), updatedAtMs: Date.now(),
             deviceCount: Object.keys(devices).length, devices: Object.keys(devices).sort(), providers: providers }
  }

  // ---- names ----
  function tokens(n) {
    if (n === undefined || n === null) return "0"
    if (n >= 1e9) return (n / 1e9).toFixed(1) + "B"
    if (n >= 1e6) return (n / 1e6).toFixed(1) + "M"
    if (n >= 1e3) return (n / 1e3).toFixed(1) + "K"
    return String(n)
  }
  // "claude-opus-4-8" -> "Opus 4.8", "gpt-5.6-sol" -> "GPT 5.6 Sol"
  function modelName(id) {
    if (!id) return "Unknown"
    const words = []
    let version = []
    for (const part of String(id).replace(/^claude-/, "").replace(/-\d{8}$/, "").split("-")) {
      if (part === "") continue
      if (/^\d/.test(part)) { version.push(part); continue }
      if (version.length > 0) { words.push(version.join(".")); version = [] }
      words.push(part === "gpt" ? "GPT" : part === "deepseek" ? "DeepSeek" : part.charAt(0).toUpperCase() + part.slice(1))
    }
    if (version.length > 0) words.push(version.join("."))
    return words.length > 0 ? words.join(" ") : "Unknown"
  }
}
