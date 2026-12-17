.pragma library

// Plain helpers for NotificationService.qml: the row a notification becomes,
// its file on disk, history replay and the Do Not Disturb exceptions.

// ---- rows ----

function hint(hints, name) {
  try {
    if (hints && hints[name] !== undefined && hints[name] !== null) return String(hints[name])
  } catch (e) {}
  return ""
}

// What the notch draws, copied out of the live object (the object itself must
// never go into a ListModel: it dies with the sender and the read would crash).
// morpher-glyph / morpher-exec-argv are hints morpher-notification-send sets.
function snapshot(n, timestamp) {
  n = n || {}
  const id = n.id || 0
  let expire = Number(n.expireTimeout || 0)
  if (!isFinite(expire) || expire < 0) expire = 0
  return {
    id: id,
    originalId: id,
    app: n.appName || "",
    appIcon: n.appIcon || "",
    summary: String(n.summary || ""),
    body: n.body || "",
    image: n.image || "",
    glyph: hint(n.hints, "morpher-glyph"),
    execArgv: hint(n.hints, "morpher-exec-argv"),
    urgency: n.urgency,
    expireTimeout: expire,
    timestamp: timestamp
  }
}

// an in-place update (replaces_id) keeps the row's identity, new content
function updated(n, originalId, timestamp) {
  const s = snapshot(n, timestamp)
  s.id = originalId
  s.originalId = originalId
  return s
}

const ROLES = ["app", "appIcon", "summary", "body", "image", "glyph", "execArgv", "urgency", "expireTimeout"]
function changed(row, next) {
  return ROLES.some(r => (row || {})[r] !== (next || {})[r])
}

// a row as read back from a file (history rows never keep their old timeout)
function fromFile(v, normal, keepTimeout) {
  v = v || {}
  const e = {
    id: v.id || 0,
    originalId: v.originalId || v.id || 0,
    app: v.app || "",
    appIcon: v.appIcon || "",
    summary: v.summary || "",
    body: v.body || "",
    image: v.image || "",
    glyph: v.glyph || "",
    execArgv: v.execArgv || "",
    urgency: typeof v.urgency === "number" ? v.urgency : normal,
    expireTimeout: 0,
    timestamp: v.timestamp || 0
  }
  if (keepTimeout) {
    const t = Number(v.expireTimeout || 0)
    e.expireTimeout = isFinite(t) && t > 0 ? t : 0
    // set only when a restart restored a still-showing popup
    const d = Number(v.deadline || 0)
    if (isFinite(d) && d > 0) e.deadline = d
  }
  return e
}

// ---- files ----
// ~/.local/state/morpher/notifications/<timestamp>-<id>.json while on screen,
// then moved into history/. Images are copied to images/<timestamp>-<id>-<role>
// because senders delete theirs when the notification closes.

function stem(e) { return String((e || {}).timestamp || 0) + "-" + String((e || {}).originalId || 0) }
function fileName(e) { return stem(e) + ".json" }

// the entry as written to disk, plus the image copies that make it true;
// image:// URLs die with the server, so they are dropped
function persistable(entry, imagesDir) {
  const out = Object.assign({}, entry || {})
  const copies = []
  for (const role of ["appIcon", "image"]) {
    const value = String(out[role] || "")
    if (!value) continue
    let path = value
    if (path.startsWith("file://")) {
      path = path.slice(7)
      try { path = decodeURIComponent(path) } catch (e) {}
    }
    if (path.charAt(0) === "/") {
      const copy = imagesDir + stem(out) + "-" + role
      if (path !== copy) copies.push(path, copy)
      out[role] = "file://" + copy
    } else if (value.startsWith("image://")) {
      out[role] = ""
    }
  }
  return { entry: out, copies: copies }
}

// one line per file: the readers glue all files together and split on lines
function serialize(entry, normal) {
  return JSON.stringify(fromFile(entry, normal, true))
}

// newest first; no dedupe by id (ids restart with every shell)
function parseFiles(raw, normal) {
  const out = []
  for (const line of String(raw || "").split("\n")) {
    if (!line.trim()) continue
    try {
      const v = JSON.parse(line)
      if (v && typeof v === "object") out.push(fromFile(v, normal, true))
    } catch (e) {} // torn write from a crash: skip the line
  }
  return out.sort((a, b) => (b.timestamp || 0) - (a.timestamp || 0))
}

// would it have expired had the shell kept running? (0 = never expires)
function expired(e, lifetime, now) {
  const d = Number((e || {}).deadline || 0)
  if (isFinite(d) && d > 0) return now >= d
  if (!(lifetime > 0)) return false
  return now - Number((e || {}).timestamp || 0) >= lifetime
}

// history replay: the toasts still on screen plus the files, newest first
function historyRows(raw, live, normal, limit) {
  const out = [], seen = {}
  for (const e of (live || []).concat(parseFiles(raw, normal))) {
    if (!e || seen[fileName(e)]) continue
    seen[fileName(e)] = true
    out.push(fromFile(e, normal, false))
  }
  return out.sort((a, b) => (b.timestamp || 0) - (a.timestamp || 0)).slice(0, limit)
}

// ---- settings: notifications.json only holds { version, dnd } ----
function parseSettings(raw) {
  const text = String(raw || "").trim()
  if (!text) return { dnd: null, legacy: false }
  try {
    const v = JSON.parse(text)
    return { dnd: v && typeof v.dnd === "boolean" ? v.dnd : null, legacy: !!(v && (v.pending || v.past || v.entries)) }
  } catch (e) {
    console.warn("notifications: settings parse failed:", String(e))
    return { dnd: null, legacy: false }
  }
}

// ---- click action: a JSON argv, checked for shape only ----
function execArgv(value) {
  let v
  try { v = JSON.parse(String(value || "")) } catch (e) { return null }
  if (!Array.isArray(v) || v.length === 0 || v.some(a => typeof a !== "string")) return null
  return v[0] && v[0].charAt(0) !== "-" ? v : null
}

// ---- Do Not Disturb ----

// through DND: Morpher's own action toasts, and critical bare notify-send
function bypassesDnd(n, critical) {
  const app = String((n && n.appName) || "")
  return app === "morpher-action" || (app === "notify-send" && n.urgency === critical)
}
// not worth a history entry when DND silenced it
function ephemeral(n) {
  let transient = false
  try { transient = !!(n.hints && n.hints["transient"]) } catch (e) {}
  const app = String(n.appName || "")
  return transient || app === "notify-send" || app === "morpher-action"
}

// Per-app exceptions in ~/.local/state/morpher/settings/dnd-allow.json:
//   { "rules": [ { "app": "KDE Connect", "event": ["callReceived"], "summaryRegex": "incoming call" } ] }
// app (needed) = app_name, any case; event = the x-kde-eventId hint;
// summaryRegex = on the summary, any case. Either one is enough; neither =
// everything from that app gets through.
function parseRules(raw) {
  try {
    const v = JSON.parse(String(raw || ""))
    return (v && Array.isArray(v.rules) ? v.rules : []).filter(r => r && typeof r.app === "string" && r.app !== "")
  } catch (e) {
    return []
  }
}
function allowed(n, rules) {
  if (!n || !Array.isArray(rules)) return false
  const app = String(n.appName || "").toLowerCase()
  for (const r of rules) {
    if (String(r.app).toLowerCase() !== app) continue
    const events = r.event === undefined ? [] : Array.isArray(r.event) ? r.event : [r.event]
    const regex = typeof r.summaryRegex === "string" && r.summaryRegex !== ""
    if (events.length === 0 && !regex) return true
    if (events.length > 0) {
      let id = ""
      try { id = hint(n.hints, "x-kde-eventId") } catch (e) {}
      if (events.indexOf(id) !== -1) return true
    }
    if (regex) {
      try { if (new RegExp(r.summaryRegex, "i").test(String(n.summary || ""))) return true } catch (e) {}
    }
  }
  return false
}
