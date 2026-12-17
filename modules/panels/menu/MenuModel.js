.pragma library

// The menu tree, from settings/menu.jsonc. An id "a.b.c" is a child of "a.b" unless it names a parent.
// Kinds: action (has action), link (has target = another menu), menu (rest),
// app (rows from the Apps provider).
// These return new objects instead of writing into the ones they get: a write
// into a QML var property is sometimes lost, and a lost write makes apps show
// up twice.

function get(items, id) { return items && items[id] ? items[id] : null }

// ---- reading the jsonc ----
function parse(raw) {
  // whole-line // comments and trailing commas
  const text = String(raw || "").replace(/^\s*\/\/[^\n]*(\n|$)/gm, "").replace(/,(\s*[}\]])/g, "$1")
  if (!text.trim()) return []
  let v
  try { v = JSON.parse(text) } catch (e) { return [] }
  if (typeof v !== "object" || v === null) return []
  const source = v.items && typeof v.items === "object" && !Array.isArray(v.items) ? v.items : v
  const out = []
  for (const id in source) {
    const r = source[id]
    if (!r || typeof r !== "object" || Array.isArray(r)) continue
    let parent = r.parent
    if (parent === undefined) parent = id.indexOf(".") >= 0 ? id.split(".").slice(0, -1).join(".") : "root"
    if (id === "root") parent = ""
    out.push({
      id: id,
      parent: parent,
      kind: r.action ? "action" : r.target ? "link" : "menu",
      icon: r.icon || "",
      iconFont: r.iconFont || "",
      label: r.label || id,
      title: r.title || "",
      target: r.target || "",
      description: r.description || "",
      action: r.action || "",
      provider: r.provider || "",
      aliases: Array.isArray(r.aliases) ? r.aliases.filter(a => a) : typeof r.aliases === "string" && r.aliases ? [r.aliases] : [],
      when: r.when || "",
      checked: r.checked || ""
    })
  }
  return out
}

function merge(defaults, user) {
  const items = {}, order = []
  for (const e of (defaults || []).concat(user || [])) {
    if (!e || !e.id) continue
    if (!items[e.id]) order.push(e.id)
    items[e.id] = Object.assign({}, items[e.id] || {}, e)
  }
  if (!items.root) {
    items.root = { id: "root", parent: "", kind: "menu", icon: "", iconFont: "", label: "Go", title: "", target: "", description: "",
                   aliases: [], when: "", checked: "", action: "", provider: "" }
    order.unshift("root")
  }
  order.forEach((id, i) => items[id].order = i)
  return { items: items, itemOrder: order }
}

// replace a set of generated rows (keep(item) false = drop it) with new ones
function swap(items, order, keep, rows, tag) {
  const nextItems = {}, nextOrder = []
  for (const id of order || []) {
    const e = (items || {})[id]
    if (!e || !keep(e)) continue   // also drops ids with no item behind them
    nextItems[id] = e
    nextOrder.push(id)
  }
  for (const r of rows || []) {
    if (!r || !r.id || nextItems[r.id]) continue
    tag(r)
    r.order = nextOrder.length
    nextItems[r.id] = r
    nextOrder.push(r.id)
  }
  return { items: nextItems, itemOrder: nextOrder }
}
function swapApps(items, order, rows) {
  return swap(items, order, e => e.kind !== "app", rows, r => {})
}
function swapProvider(items, order, menuId, rows) {
  return swap(items, order, e => e.providerMenu !== menuId, rows, r => r.providerMenu = menuId)
}

// A route is an id or an alias (`power`, `settings`). An exact id wins; app
// rows never count (their aliases are .desktop keywords: htop says "system").
// Anything unknown is tried as an id as-is.
function resolveRoute(items, order, input) {
  const raw = String(input || "").toLowerCase().replace(/_/g, "-")
  if (!raw || raw === "go" || raw === "menu") return "root"
  if (get(items, raw)) return raw
  for (const id of order || []) {
    const e = get(items, id)
    if (!e || e.kind === "app" || !e.aliases) continue
    if (e.aliases.some(a => String(a || "").toLowerCase().replace(/_/g, "-") === raw)) return e.id
  }
  return raw
}

function slugify(v) {
  return String(v || "").toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "") || "item"
}

// ---- tree ----
function depth(items, id) {
  let d = 0, e = get(items, id)
  for (let g = 0; e && e.parent && e.parent !== "root" && g < 32; g++) { d++; e = get(items, e.parent) }
  return d
}
// "Setup › Power"
function path(items, id) {
  const labels = []
  let e = get(items, id)
  for (let g = 0; e && e.id !== "root" && g < 32; g++) { labels.unshift(e.label); e = get(items, e.parent) }
  return labels.join(" › ")
}
function parentPath(items, id) {
  const e = get(items, id)
  return !e || !e.parent || e.parent === "root" ? "" : path(items, e.parent)
}
function isUnder(items, id, ancestor) {
  if (ancestor === "root") return id !== "root"
  let e = get(items, id)
  for (let g = 0; e && e.parent && g < 32; g++) {
    if (e.parent === ancestor) return true
    e = get(items, e.parent)
  }
  return false
}
function children(items, order, id) {
  return (order || []).filter(c => { const e = get(items, c); return e && e.parent === id }).length
}

// hidden when its `when:` said false; a static submenu also hides when
// nothing under it shows (provider menus always show: they fill on entry)
function isVisible(items, order, when, e, level) {
  if (!e) return false
  if (e.when && when && when[e.id] === false) return false
  if (e.kind !== "menu" && e.kind !== "link") return true
  if (e.provider) return true
  if ((level || 0) >= 32) return false
  const target = e.kind === "link" ? e.target : e.id
  return (order || []).some(id => { const c = get(items, id); return c && c.parent === target && isVisible(items, order, when, c, (level || 0) + 1) })
}

// ---- search ----
// a query matches when every word is in the label / id leaf / aliases, or is
// a whole word of the description
function nameText(e) {
  const words = v => String(v || "").replace(/[._-]+/g, " ")
  const leaf = String(e.id || "").split(".").pop()
  return [e.label, words(leaf), (Array.isArray(e.aliases) ? e.aliases : []).map(words).join(" ")].join(" ").toLowerCase()
}
function hasWord(word, text) { return String(text || "").toLowerCase().split(/\s+/).indexOf(word) >= 0 }
function matches(e, query, visible) {
  if (!e || e.id === "root" || !visible) return false
  const name = nameText(e), desc = String(e.description || "").toLowerCase()
  return String(query || "").toLowerCase().trim().split(/\s+/).every(t => !t || name.indexOf(t) >= 0 || hasWord(t, desc))
}
// lower = better: exact label, an app with the word in its name, label
// start, label contains, name text, description words; submenus a bit up,
// apps a bit more (they come last otherwise); then shallower, then file order
function score(items, e, query) {
  const q = String(query || "").toLowerCase().trim()
  const label = e.label.toLowerCase()
  let s = 80
  if (label === q) s = e.parent === "root" ? 2 : 0
  else if (e.kind === "app" && label.split(/\s+/).indexOf(q) >= 0) s = 0
  else if (label.indexOf(q) === 0) s = 10
  else if (label.indexOf(q) >= 0) s = 30
  else if (nameText(e).indexOf(q) >= 0) s = 40
  else if (q.split(/\s+/).every(t => !t || hasWord(t, String(e.description || "").toLowerCase()))) s = 60
  if (e.kind === "menu" || e.kind === "link") s -= 2
  if (e.kind === "app") s -= 5
  return s * 1000 + depth(items, e.id) * 25 + e.order
}

function row(items, order, checked, e, detail, rank) {
  const target = e.kind === "link" ? e.target : e.id
  return {
    itemId: e.id,
    kind: e.kind,
    icon: e.icon,
    iconFont: e.iconFont || "",
    appIcon: e.appIcon || "",
    appId: e.appId || "",
    label: e.checked && checked && checked[e.id] ? e.label + " ✓" : e.label,
    target: target,
    detail: detail || "",
    path: path(items, e.id),
    childCount: e.kind === "menu" || e.kind === "link" ? children(items, order, target) : 0,
    action: e.action || "",
    provider: e.provider || "",
    score: rank || 0,
    section: ""
  }
}

// ---- when: / checked: ----
// All of them run as ONE bash script that prints `<id>:<w|c>:<0|1>` lines.
// Speed matters (the menu shows the last answers until this finishes), so:
// commands many rows compare against run once and are substituted in, and the
// package/command checks are answered from one pacman listing (including what
// packages provide, so gvim counts as vim; a version constraint still asks
// pacman). Shadows only inside this script and must agree with the real
// commands. `pacman -Qi` wraps long lists when COLUMNS is set, hence awk.
const READERS = ["morpher-default-agent", "morpher-default-browser", "morpher-default-editor", "morpher-default-terminal", "morpher-dns"]
function slot(i) { return "${__morpher_read_" + i + "}" }
const HELPERS = 'declare -A __morpher_pkgs=()\n'
  + 'mapfile -t __morpher_pkg_names < <({ pacman -Qq; LC_ALL=C pacman -Qi'
  + " | awk '/^[A-Za-z]/ { provides = ($0 ~ /^Provides/); sub(/^[^:]*: /, \"\") }"
  + ' provides && $0 != "None" { n = split($0, p, " ");'
  + ' for (i = 1; i <= n; i++) { sub(/[<>=].*/, "", p[i]); print p[i] } }\'; } 2>/dev/null)\n'
  + 'for __morpher_pkg in "${__morpher_pkg_names[@]}"; do __morpher_pkgs[$__morpher_pkg]=1; done\n'
  + '__morpher_pkg_has() { [[ -n ${__morpher_pkgs[$1]-} ]] && return 0; '
  + '[[ $1 == *[\\<\\>=]* ]] && { pacman -Q "$1" &>/dev/null; return; }; return 1; }\n'
  + 'morpher-pkg-present() { local p; for p in "$@"; do __morpher_pkg_has "$p" || return 1; done; return 0; }\n'
  + 'morpher-pkg-missing() { local p; for p in "$@"; do __morpher_pkg_has "$p" || return 0; done; return 1; }\n'
  + 'morpher-cmd-present() { local c; for c in "$@"; do command -v "$c" &>/dev/null || return 1; done; return 0; }\n'
  + 'morpher-cmd-missing() { local c; for c in "$@"; do command -v "$c" &>/dev/null || return 0; done; return 1; }\n'

function guardScript(items) {
  let lines = ""
  for (const id of Object.keys(items || {})) {
    const e = items[id]
    if (!e) continue
    for (const [tag, expr] of [["w", e.when], ["c", e.checked]]) {
      if (!expr) continue
      // only the plain $(reader) form is replaced; anything else runs for real
      let x = expr
      READERS.forEach((r, i) => x = x.split("$(" + r + ")").join(slot(i)))
      lines += "if { " + x + "; } >/dev/null 2>&1; then echo " + id + ":" + tag + ":1; else echo " + id + ":" + tag + ":0; fi\n"
    }
  }
  if (!lines) return ""
  let prelude = HELPERS
  // `|| :` so a failing reader can't stop the script under errexit
  READERS.forEach((r, i) => { if (lines.indexOf(slot(i)) >= 0) prelude += "__morpher_read_" + i + "=$(" + r + " 2>/dev/null) || :\n" })
  return prelude + lines
}
