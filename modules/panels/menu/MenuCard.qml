import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../core/brain/util"
import "../../../Island"
import "MenuModel.js" as Model
import "Calc.js" as Calc

// The Morpher menu inside the notch. Left: the current menu's icon and name;
// right: a wheel of its rows. Typing searches the current menu and everything
// under it; "=" starts the calculator (Enter copies). Enter/Right opens or
// runs, Backspace/Left goes back, Esc clears the search, then closes.
//
// Also the picker scripts use (morpher-menu-select and friends):
// payload {mode: "select", prompt, options, selectionFile, doneFile} shows
// only the wheel; mode "input" is one line to type into. The answer goes to
// selectionFile, then doneFile is created (empty = cancelled).
HostedCard {
  id: root
  property var shell: null
  property var manifest: null
  property string morpherPath: Quickshell.env("MORPHER_SHELL_ROOT")

  cardItem: card
  closeWhenReplaced: true
  readonly property bool cardReady: root.rowsLoaded
  function focusKeys() { keyCatcher.forceActiveFocus() }

  property string fontFamily: IslandStyle.font
  property string mode: "menu"            // menu | select | input
  readonly property bool dmenuActive: root.mode === "select" || root.mode === "input"
  readonly property bool dmenuWheel: root.mode === "select"
  property string dmenuPrompt: ""
  property var dmenuOptions: []
  property real dmenuContentW: 200
  readonly property int dmenuLabelH: 14
  property string selectionFile: ""
  property string doneFile: ""
  property bool requestActive: false

  property bool rowsLoaded: false
  property var items: ({})
  property var itemOrder: []
  property var defaultItems: []
  property string activeMenu: "root"
  property var navStack: []
  property string filterText: ""
  property int selectedIndex: 0
  property bool cursorActive: false
  property int layoutSerial: 0            // the wheel re-centres when this moves
  property int requestSerial: 0
  property int applySerial: 0
  ListModel { id: displayModel }

  function item(id) { return root.items[id] || null }
  function depthFor(id) { return Model.depth(root.items, id) }

  // ---- size ----
  readonly property int wheelCardWidth: root.dmenuWheel ? Math.round(Math.max(170, Math.min(480, root.dmenuContentW + 48))) : 440
  readonly property int wheelPad: root.dmenuWheel ? 8 : 14
  readonly property int wheelHeight: root.dmenuWheel ? root.dmenuLabelH + (displayModel.count <= 1 ? 26 : 76) : 196
  cardWidth: root.mode === "input" ? Math.round(Math.max(200, Math.min(480, inputRow.implicitWidth + 36))) : root.wheelCardWidth
  cardHeight: root.mode === "input" ? 36 : root.wheelHeight + root.wheelPad * 2

  readonly property string menuTitle: {
    if (root.calcMode) return "Calculator"
    if (root.activeMenu === "root") return "Morpher Menu"
    const e = root.item(root.activeMenu)
    return e ? (e.title || e.label) : "Morpher Menu"
  }
  // root = the Arch logo
  readonly property string menuIcon: {
    if (root.calcMode) return "\u{f00ec}"
    const e = root.item(root.activeMenu)
    return e && root.activeMenu !== "root" ? (e.icon || "") : ""
  }
  readonly property string menuIconFont: { const e = root.item(root.activeMenu); return e && e.iconFont ? e.iconFont : root.fontFamily }
  readonly property string menuTrail: root.calcMode || root.activeMenu === "root" ? "" : Model.parentPath(root.items, root.activeMenu)

  // ---- opening and closing ----
  function open(payloadJson) {
    let p = {}
    try { p = JSON.parse(payloadJson || "{}") } catch (e) {}
    if (p.fontFamily) root.fontFamily = p.fontFamily
    if (p.mode === "select" || p.mode === "input") { root.openDmenu(p); return }
    root.openRoute(p.initialMenu || p.menu || "root")
    // e.g. {"filter":"="} opens straight into the calculator
    if (p.filter) root.setFilter(String(p.filter))
  }
  function close() { root.cancel() }
  function refresh() { defaultFile.reload(); return "ok" }
  function ping() { return "ok" }

  // a route that names an action runs it; a link opens its target
  function openRoute(route) {
    let id = Model.resolveRoute(root.items, root.itemOrder, route)
    const e = root.items[id]
    if (e && e.kind === "action" && e.action) {
      root.cancel()
      Util.execDetached(String(e.action))
      return "ok"
    }
    if (e && e.kind === "link" && e.target) id = e.target
    root.requestSerial++
    root.mode = "menu"
    root.requestActive = false
    root.selectionFile = ""
    root.doneFile = ""
    root.activeMenu = root.item(id) ? id : "root"
    root.navStack = []
    root.filterText = ""
    root.selectedIndex = 0
    root.cursorActive = true
    root.evaluateGuards()
    root.opened = true
    root.rebuild()
    root.forgetVolatile(root.activeMenu)
    root.loadProvider(root.activeMenu)
    // icons of apps installed after the shell started
    root.appLibrary.refreshIcons()
    Qt.callLater(() => keyCatcher.forceActiveFocus())
    return "ok"
  }

  function openDmenu(p) {
    root.requestSerial++
    root.mode = p.mode === "input" ? "input" : "select"
    root.dmenuPrompt = String(p.prompt || (root.mode === "input" ? "Input" : "Select"))
    root.dmenuOptions = Array.isArray(p.options) ? p.options : []
    root.selectionFile = String(p.selectionFile || "")
    root.doneFile = String(p.doneFile || "")
    root.requestActive = !!root.doneFile
    root.activeMenu = "root"
    root.navStack = []
    root.filterText = ""
    root.selectedIndex = 0
    root.cursorActive = root.mode !== "input"
    root.opened = true
    root.rebuild()
    Qt.callLater(() => keyCatcher.forceActiveFocus())
  }

  function cancel() {
    if (root.dmenuActive) root.finishRequest(null)
    root.opened = false
    root.filterText = ""
  }
  // closes the menu after a pick; a newer open in between keeps it open
  function closeAfterPick() {
    root.applySerial = root.requestSerial
    root.opened = false
    root.filterText = ""
  }
  function finishRequest(answer) {
    if (!root.requestActive || !root.doneFile) { root.opened = false; return }
    const sel = root.selectionFile, done = root.doneFile
    root.requestActive = false
    root.selectionFile = ""
    root.doneFile = ""
    resultProc.command = answer === null || answer === undefined
      ? ["bash", "-c", ": > " + Util.shellQuote(done)]
      : ["bash", "-c", "printf '%s\\n' " + Util.shellQuote(answer) + " > " + Util.shellQuote(sel) + "; : > " + Util.shellQuote(done)]
    resultProc.running = true
  }
  Process { id: resultProc; onExited: if (root.applySerial === root.requestSerial) root.opened = false }

  // ---- the rows on the wheel ----
  function rebuild() {
    if (root.dmenuActive) { root.rebuildDmenu(); return }
    displayModel.clear()
    if (!root.rowsLoaded) return
    if (root.calcMode) { root.rebuildCalc(); return }
    const active = root.item(root.activeMenu) ? root.activeMenu : "root"
    root.activeMenu = active
    let rows = []
    const query = root.filterText.trim()
    if (query) {
      // rows straight in this menu first, then deeper ones
      const here = [], deeper = []
      for (const id of root.itemOrder) {
        const e = root.item(id)
        if (!e || e.id === "root" || !Model.isUnder(root.items, e.id, active)) continue
        if (!Model.matches(e, query, Model.isVisible(root.items, root.itemOrder, root.whenResults, e))) continue
        const r = Model.row(root.items, root.itemOrder, root.checkedResults, e, Model.parentPath(root.items, e.id), Model.score(root.items, e, query))
        ;(e.parent === active ? here : deeper).push(r)
      }
      const bestFirst = (a, b) => a.score !== b.score ? a.score - b.score : a.path.localeCompare(b.path)
      here.sort(bestFirst)
      deeper.sort(bestFirst)
      if (here.length > 0 && deeper.length > 0) deeper.forEach(r => r.section = "drilldown")
      rows = here.concat(deeper)
    } else {
      for (const id of root.itemOrder) {
        const e = root.item(id)
        if (!e || e.parent !== active || !Model.isVisible(root.items, root.itemOrder, root.whenResults, e)) continue
        rows.push(Model.row(root.items, root.itemOrder, root.checkedResults, e, e.description, e.order))
      }
      // the app list reorders itself when an app starts: keep Apps by name
      if (active === "apps") rows.sort((a, b) => {
        const x = String(a.label || "").toLowerCase(), y = String(b.label || "").toLowerCase()
        if (x !== y) return x < y ? -1 : 1
        return a.itemId < b.itemId ? -1 : a.itemId > b.itemId ? 1 : 0
      })
    }
    for (const r of rows) displayModel.append(r)
    root.layoutSerial++
    root.clampSelection()
  }
  function clampSelection() {
    root.selectedIndex = displayModel.count === 0 ? 0 : Math.max(0, Math.min(root.selectedIndex, displayModel.count - 1))
  }

  // options: "label", "glyph\tlabel" or "glyph\tlabel\tsubtext"; the glyph
  // never comes back, the subtext does (a key for same-named rows)
  function rebuildDmenu() {
    displayModel.clear()
    let widest = 0
    for (const o of root.dmenuOptions) {
      const parts = String(o || "").split("\t")
      if (parts.length > 1) parts.shift()
      dmenuMetrics.text = parts[0] || ""
      widest = Math.max(widest, dmenuMetrics.advanceWidth)
      if (parts.length > 1) { detailMetrics.text = parts.slice(1).join("  "); widest = Math.max(widest, detailMetrics.advanceWidth) }
    }
    dmenuMetrics.text = root.dmenuPrompt.toUpperCase()
    root.dmenuContentW = Math.max(widest, dmenuMetrics.advanceWidth * 0.75)
    if (root.mode === "input") { root.layoutSerial++; return }
    const query = root.filterText.trim().toLowerCase()
    root.dmenuOptions.forEach((o, i) => {
      const parts = String(o || "").split("\t")
      const icon = parts.length > 1 ? parts.shift() : ""
      const label = parts.shift() || ""
      const detail = parts.join("\t")
      if (query && label.toLowerCase().indexOf(query) < 0 && detail.toLowerCase().indexOf(query) < 0) return
      displayModel.append({ itemId: "dmenu." + i, kind: "dmenu", icon: icon, iconFont: "", appIcon: "", appId: "", label: label,
                            target: "", detail: detail, path: "", childCount: 0, action: "", provider: "", score: i, section: "" })
    })
    root.layoutSerial++
    root.clampSelection()
  }
  TextMetrics { id: dmenuMetrics; font.family: IslandStyle.font; font.pixelSize: 14; font.weight: Font.DemiBold }
  TextMetrics { id: detailMetrics; font.family: IslandStyle.font; font.pixelSize: IslandStyle.sizeSmall }

  // ---- moving around ----
  function select(delta) {
    if (displayModel.count === 0) return
    if (!root.cursorActive) {
      root.cursorActive = true
      root.selectedIndex = delta < 0 ? displayModel.count - 1 : 0
    } else {
      root.selectedIndex = (root.selectedIndex + delta + displayModel.count) % displayModel.count
    }
  }
  function setFilter(text) {
    root.filterText = text
    root.selectedIndex = 0
    root.cursorActive = root.mode !== "input"
    if (root.calcMode) root.calcNow()
    else if (!root.dmenuActive && root.filterText.trim()) root.loadProvidersForSearch()
    root.rebuild()
  }
  function setActiveMenu(id, remember) {
    if (!root.item(id)) id = "root"
    if (remember && id !== root.activeMenu) root.navStack = root.navStack.concat([root.activeMenu])
    root.activeMenu = id
    root.filterText = ""
    root.selectedIndex = 0
    root.cursorActive = true
    root.rebuild()
    root.forgetVolatile(id)
    root.loadProvider(id)
  }
  // back lands the wheel on the submenu you came from
  function goBack() {
    if (root.activeMenu === "root") return false
    const leaving = root.activeMenu
    if (root.navStack.length > 0) {
      const prev = root.navStack[root.navStack.length - 1]
      root.navStack = root.navStack.slice(0, -1)
      root.setActiveMenu(prev, false)
    } else {
      const e = root.item(root.activeMenu)
      root.setActiveMenu(e && e.parent ? e.parent : "root", false)
    }
    for (let i = 0; i < displayModel.count; i++)
      if (displayModel.get(i).itemId === leaving) { root.selectedIndex = i; break }
    return true
  }

  function activateIndex(index) {
    if (root.dmenuActive) {
      if (root.mode === "input") { root.pick(root.filterText); return }
      if (index < 0 || index >= displayModel.count) return
      const d = displayModel.get(index)
      root.pick(d.detail ? d.label + "\t" + d.detail : d.label)
      return
    }
    if (index < 0 || index >= displayModel.count) return
    const r = displayModel.get(index)
    if (r.kind === "calc") {
      if (!root.calcResult) return
      // "a = b" answers: copy what follows the last = or ≈
      Quickshell.execDetached(["wl-copy", "--", root.calcResult.split(/[=≈]/).pop().trim()])
      root.closeAfterPick()
      root.calcResult = ""
    } else if (r.kind === "menu" || r.kind === "link") {
      root.setActiveMenu(r.target || r.itemId, true)
    } else if (r.kind === "app") {
      const id = r.appId, label = r.label
      root.closeAfterPick()
      root.appLibrary.launch(id, label)
    } else if (!r.itemId) {
      root.cancel()
    } else {
      root.closeAfterPick()
      if (r.action) Util.execDetached(String(r.action))
    }
  }
  function pick(value) {
    root.closeAfterPick()
    root.finishRequest(value)
  }

  // ---- calculator: Calc.js answers at once; words it doesn't know (units,
  // "=5 km to miles") go to qalc ----
  readonly property bool calcMode: !root.dmenuActive && root.filterText.charAt(0) === "="
  property string calcResult: ""
  property string calcError: ""
  function calcNow() {
    calcDelay.stop()
    calcProc.running = false
    root.calcResult = ""
    root.calcError = ""
    const expr = root.filterText.slice(1).trim()
    if (expr === "") return
    try { root.calcResult = Calc.evaluate(expr).text }
    catch (e) { if (e.foreign) calcDelay.restart(); else root.calcError = e.message }
  }
  Timer {
    id: calcDelay
    interval: 120
    onTriggered: {
      const expr = root.filterText.slice(1).trim()
      if (!root.calcMode || expr === "") { root.calcResult = ""; root.rebuildCalc(); return }
      calcProc.running = false
      calcProc.command = ["qalc", "-t", expr]
      calcProc.running = true
    }
  }
  Process {
    id: calcProc
    stdout: SplitParser {
      onRead: data => {
        if (/\d/.test(data) && root.calcMode && !calcDelay.running) { root.calcResult = data.trim(); root.rebuildCalc() }
      }
    }
  }
  function rebuildCalc() {
    displayModel.clear()
    const expr = root.filterText.slice(1).trim()
    displayModel.append({ itemId: "calc", kind: "calc", icon: "=", iconFont: IslandStyle.font, appIcon: "", appId: "",
                          label: root.calcResult || (expr ? "…" : "Calculator"), target: "",
                          detail: root.calcResult ? "Enter to copy" : "Type an expression, e.g. =2+2*5 or =5 km to miles",
                          path: "", childCount: 0, action: "", provider: "", score: 0, section: "" })
    root.selectedIndex = 0
    root.cursorActive = true
  }

  // ---- the menu file (watched: edits show without a restart) ----
  FileView {
    id: defaultFile
    path: root.morpherPath + "/settings/menu.jsonc"
    watchChanges: true
    printErrors: false
    onLoaded: { root.defaultItems = Model.parse(text()); root.reload() }
    onFileChanged: reload()
  }
  function reload() {
    const m = Model.merge(root.defaultItems, [])
    root.providerRevision++
    root.providersLoaded = ({})
    root.providerQueue = []
    root.items = m.items
    root.itemOrder = m.itemOrder
    root.rowsLoaded = true
    root.evaluateGuards()
    if (!root.opened) return
    root.rebuild()
    if (root.dmenuActive) return
    if (root.filterText.trim()) root.loadProvidersForSearch()
    else root.loadProvider(root.activeMenu)
  }

  // ---- providers: submenus filled when entered ----
  // a script prints "label\tvalue\tcurrent" lines (current gets a ✓);
  // volatile ones run again on every entry (a font installed meanwhile shows)
  readonly property var providers: ({
    "fonts": {
      script: "current=$(" + Util.shellQuote(Util.localPath(Qt.resolvedUrl("morpher-font-current"))) + " 2>/dev/null); "
        + Util.shellQuote(Util.localPath(Qt.resolvedUrl("morpher-font-list"))) + " 2>/dev/null | while read -r f; do [[ -z $f ]] && continue; printf '%s\\t%s\\t%s\\n' \"$f\" \"$f\" \"$current\"; done",
      icon: "",
      volatile: true,
      actionFor: v => "morpher-font-set " + Util.shellQuote(v)
    },
    "power-profiles": {
      script: "current=$(powerprofilesctl get 2>/dev/null); morpher-powerprofiles-list 2>/dev/null | while read -r p; do [[ -z $p ]] && continue; printf '%s\\t%s\\t%s\\n' \"$p\" \"$p\" \"$current\"; done",
      icon: "󰐋",
      actionFor: v => "morpher-powerprofiles-set autodetect " + Util.shellQuote(v)
    }
  })
  property var providersLoaded: ({})
  property var providerQueue: []
  property int providerRevision: 0
  function forgetVolatile(id) {
    const e = root.item(id)
    const spec = e && e.provider ? root.providers[e.provider] : null
    if (spec && spec.volatile) root.providersLoaded[id] = false
  }
  function loadProvider(id) {
    const e = root.item(id)
    if (!e || !e.provider || root.providersLoaded[id]) return
    if (e.provider === "apps") { root.providersLoaded[id] = true; root.mergeApps(); return }
    if (providerProc.running) {
      if (root.providerQueue.indexOf(id) < 0) root.providerQueue = root.providerQueue.concat([id])
      return
    }
    const spec = root.providers[e.provider]
    if (!spec) return
    root.providersLoaded[id] = true
    providerProc.menuId = id
    providerProc.key = e.provider
    providerProc.revision = root.providerRevision
    providerProc.collected = ""
    providerProc.command = ["bash", "-lc", spec.script]
    providerProc.running = true
  }
  // a search looks into provider menus too (only under the current menu)
  function loadProvidersForSearch() {
    const active = root.item(root.activeMenu) ? root.activeMenu : "root"
    for (const id of root.itemOrder) {
      const e = root.item(id)
      if (!e || !e.provider || root.providersLoaded[e.id]) continue
      if (active !== "root" && e.id !== active && !Model.isUnder(root.items, e.id, active)) continue
      root.loadProvider(e.id)
    }
  }
  Process {
    id: providerProc
    property string menuId: ""
    property string key: ""
    property string collected: ""
    property int revision: 0
    stdout: SplitParser { onRead: data => providerProc.collected += data + "\n" }
    onExited: {
      if (providerProc.revision === root.providerRevision) {
        root.mergeProvider(providerProc.collected, providerProc.menuId, providerProc.key)
        if (root.filterText.trim()) root.loadProvidersForSearch()
      }
      while (root.providerQueue.length > 0 && !providerProc.running) {
        const next = root.providerQueue.shift()
        const e = root.item(next)
        if (e && e.provider && !root.providersLoaded[next]) { root.loadProvider(next); break }
      }
    }
  }
  function mergeProvider(output, menuId, key) {
    const spec = root.providers[key]
    if (!spec) return
    const rows = [], taken = {}
    for (const raw of String(output || "").split("\n")) {
      const line = raw.trim()
      if (!line) continue
      const parts = line.split("\t")
      const label = parts[0] || ""
      const value = parts[1] || parts[0] || ""
      if (!label) continue
      // "Fira Code" and "Fira-Code" slugify alike; a repeated id would vanish
      let id = menuId + "." + Model.slugify(value)
      while (taken[id]) id += "-"
      taken[id] = true
      rows.push({ id: id, parent: menuId, kind: "action", icon: value === (parts[2] || "") ? "✓" : (spec.icon || ""), label: label,
                  title: "", target: "", description: "", action: spec.actionFor(value), provider: "", aliases: [], when: "", checked: "", order: 0 })
    }
    const m = Model.swapProvider(root.items, root.itemOrder, menuId, rows)
    root.items = m.items
    root.itemOrder = m.itemOrder
    if (root.opened) root.rebuild()
  }

  // ---- Apps submenu ----
  readonly property var appLibrary: apps
  AppLibrary { id: apps }
  Connections { target: apps; function onAppsChanged() { if (root.providersLoaded["apps"]) root.mergeApps() } }
  function mergeApps() {
    const rows = []
    for (const e of apps.entries()) {
      const id = String(e.id || "")
      if (!id) continue
      const sub = apps.subtext(e)
      let aliases = sub ? [sub] : []
      try { if (e.keywords && typeof e.keywords.join === "function") aliases = aliases.concat(e.keywords) } catch (x) {}
      rows.push({ id: "apps." + id, parent: "apps", kind: "app", icon: "", appIcon: String(e.icon || ""), appId: id, label: apps.name(e),
                  title: "", target: "", description: sub, action: "", provider: "", aliases: aliases, when: "", checked: "", order: 0 })
    }
    const m = Model.swapApps(root.items, root.itemOrder, rows)
    root.items = m.items
    root.itemOrder = m.itemOrder
    if (root.opened) root.rebuild()
  }

  // ---- when: (show the row?) and checked: (✓) answers ----
  property var whenResults: ({})
  property var checkedResults: ({})
  property bool guardsPending: false
  function evaluateGuards() {
    // one run at a time: a second one would mix two answers (and a row
    // whose answer got lost shows, since only an explicit false hides)
    if (guardProc.running) { root.guardsPending = true; return }
    root.guardsPending = false
    const script = Model.guardScript(root.items)
    if (!script) { root.whenResults = ({}); root.checkedResults = ({}); return }
    guardProc.collected = ""
    guardProc.command = ["bash", "-lc", script]
    guardProc.running = true
  }
  Process {
    id: guardProc
    property string collected: ""
    stdout: SplitParser { onRead: data => guardProc.collected += data + "\n" }
    onExited: (code, status) => {
      // killed half way: keep the last full answer (a signal leaves code 0)
      if (code !== 0 || status !== 0) {
        if (root.guardsPending) Qt.callLater(() => root.evaluateGuards())
        return
      }
      const when = {}, checked = {}
      for (const raw of guardProc.collected.split("\n")) {
        const line = raw.trim()
        const a = line.lastIndexOf(":")
        if (!line || a < 0) continue
        const rest = line.substring(0, a)
        const b = rest.lastIndexOf(":")
        if (b < 0) continue
        const tag = rest.substring(b + 1), id = rest.substring(0, b), yes = line.substring(a + 1) === "1"
        if (tag === "w") when[id] = yes
        else if (tag === "c") checked[id] = yes
      }
      root.whenResults = when
      root.checkedResults = checked
      if (root.opened) root.rebuild()
      if (root.guardsPending) Qt.callLater(() => root.evaluateGuards())
    }
  }

  // ================================================================ look
  Item {
    id: card
    width: root.cardWidth
    height: root.cardHeight
    anchors.horizontalCenter: parent.horizontalCenter

    MouseArea { anchors.fill: parent; onClicked: {} }

    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: true
      Keys.priority: Keys.BeforeItem
      Keys.onPressed: event => {
        const k = event.key
        event.accepted = true
        if (k === Qt.Key_Delete) return
        if (k === Qt.Key_Escape) { if (root.filterText) root.setFilter(""); else root.cancel(); return }
        if (Util.editsFilter(event, root.filterText)) { root.setFilter(Util.editedFilter(event, root.filterText)); return }
        if ((k === Qt.Key_Backspace || k === Qt.Key_Left) && !root.filterText) { root.goBack(); return }
        if (k === Qt.Key_Up) { root.select(-1); return }
        if (k === Qt.Key_Down) { root.select(1); return }
        if (k === Qt.Key_PageUp) { root.select(-6); return }
        if (k === Qt.Key_PageDown) { root.select(6); return }
        if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Right) {
          if (root.dmenuActive) {
            if (root.mode === "input") root.pick(root.filterText)
            else if (displayModel.count > 0) root.activateIndex(root.cursorActive ? root.selectedIndex : 0)
          } else if (root.cursorActive) root.activateIndex(root.selectedIndex)
          else if (displayModel.count > 0) root.cursorActive = true
          return
        }
        const t = event.text
        if (t && t.length === 1 && t.charCodeAt(0) >= 32 && t.charCodeAt(0) !== 127
            && (event.modifiers === Qt.NoModifier || event.modifiers === Qt.ShiftModifier)) {
          root.setFilter(root.filterText + t)
          return
        }
        event.accepted = false
      }
    }

    // input mode: one line, prompt + what is typed
    Item {
      visible: root.mode === "input"
      anchors.fill: parent
      clip: true
      opacity: root.opened ? 1 : 0
      Behavior on opacity { IslandFade { shown: root.opened } }
      Row {
        id: inputRow
        anchors.centerIn: parent
        spacing: 10
        Text {
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: root.dmenuPrompt
          color: IslandStyle.textFaint
          font.family: IslandStyle.font
          font.pixelSize: IslandStyle.sizeNormal
        }
        Text {
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(implicitWidth, 380)
          textFormat: Text.PlainText
          text: root.filterText.length > 0 ? root.filterText : "type…"
          color: root.filterText.length > 0 ? "white" : IslandStyle.textDetail
          font.family: IslandStyle.font
          font.pixelSize: IslandStyle.sizeNormal
          font.weight: root.filterText.length > 0 ? Font.DemiBold : Font.Medium
          elide: Text.ElideLeft
        }
      }
    }

    // the wheel layout, clipped and centred so it opens from the middle
    Item {
      visible: root.mode !== "input"
      anchors.fill: parent
      clip: true
      Item {
        id: wheelLayout
        opacity: root.opened ? 1 : 0
        scale: root.opened ? 1 : IslandStyle.popFrom
        Behavior on opacity { IslandFade { duration: root.opened ? 260 : 90 } }
        Behavior on scale { IslandPop {} }
        anchors.centerIn: parent
        width: root.wheelCardWidth - root.wheelPad * 2
        height: root.wheelHeight

        // deeper menu slides in from the right, back from the left
        property string shownMenu: root.activeMenu
        Connections {
          target: root
          function onActiveMenuChanged() {
            const prev = wheelLayout.shownMenu
            wheelLayout.shownMenu = root.activeMenu
            if (!root.opened || root.mode === "input") return
            swapAnim.stop()
            swapSlide.from = (root.depthFor(root.activeMenu) >= root.depthFor(prev) ? 1 : -1) * 26
            swapAnim.start()
          }
        }
        ParallelAnimation {
          id: swapAnim
          NumberAnimation { id: swapSlide; target: swapLayer; property: "x"; to: 0; duration: 260; easing.type: Easing.OutCubic }
          NumberAnimation { target: swapLayer; property: "opacity"; from: 0; to: 1; duration: 200; easing.type: Easing.OutCubic }
        }

        Item {
          id: swapLayer
          width: parent.width
          height: parent.height

          // left: big accent icon, name (and the parent path) under it; the
          // search shows below the block so the block never moves
          Item {
            id: titlePane
            visible: !root.dmenuWheel
            width: 128
            height: parent.height
            anchors.left: parent.left
            anchors.leftMargin: 4
            Column {
              id: titleBlock
              width: parent.width
              anchors.verticalCenter: parent.verticalCenter
              spacing: 10
              Item {
                visible: root.menuIcon.length > 0
                width: parent.width
                height: menuIconText.implicitHeight
                Glow { target: menuIconText; anchors.fill: menuIconText; color: ThemeColors.notchAccent; strength: 0.8 }
                Text {
                  id: menuIconText
                  anchors.horizontalCenter: parent.horizontalCenter
                  textFormat: Text.PlainText
                  text: root.menuIcon
                  font.family: root.menuIconFont
                  font.pixelSize: 40
                  color: Qt.lighter(ThemeColors.notchAccent, 1.15)
                }
              }
              Column {
                width: parent.width
                spacing: 2
                Text {
                  visible: root.menuTrail.length > 0
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  textFormat: Text.PlainText
                  text: root.menuTrail
                  font.family: root.fontFamily
                  font.pixelSize: IslandStyle.sizeSmall
                  color: "white"
                  opacity: 0.38
                  elide: Text.ElideRight
                }
                Text {
                  width: parent.width
                  horizontalAlignment: Text.AlignHCenter
                  textFormat: Text.PlainText
                  text: root.menuTitle
                  font.family: root.fontFamily
                  font.pixelSize: 18
                  font.weight: Font.DemiBold
                  color: "white"
                  wrapMode: Text.WordWrap
                  maximumLineCount: 2
                  elide: Text.ElideRight
                }
              }
            }
            Text {
              visible: root.filterText.length > 0 && !root.calcMode   // the calculator shows its own
              anchors.top: titleBlock.bottom
              anchors.topMargin: 8
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: "⌕ " + root.filterText
              font.family: root.fontFamily
              font.pixelSize: IslandStyle.sizeDetail
              color: "white"
              opacity: 0.6
              elide: Text.ElideLeft
            }
          }

          Rectangle {
            id: wheelDivider
            visible: !root.dmenuWheel
            x: titlePane.x + titlePane.width + 8
            width: 1
            height: parent.height * 0.6
            anchors.verticalCenter: parent.verticalCenter
            color: "white"
            opacity: 0.12
          }

          // pick mode: the prompt (or the search) above the wheel
          Text {
            visible: root.dmenuWheel
            width: parent.width
            height: root.dmenuLabelH
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignTop
            textFormat: Text.PlainText
            text: root.filterText.length > 0 ? "⌕ " + root.filterText : root.dmenuPrompt.toUpperCase()
            color: Qt.rgba(1, 1, 1, root.filterText.length > 0 ? 0.6 : 0.38)
            font.family: IslandStyle.font
            font.pixelSize: root.filterText.length > 0 ? 12 : 9
            font.bold: root.filterText.length === 0
            font.letterSpacing: root.filterText.length > 0 ? 0 : 1
            elide: Text.ElideLeft
          }
          CalcPane {
            visible: root.calcMode
            menu: root
            anchors.left: wheelDivider.right
            anchors.leftMargin: 10
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
          }
          MenuWheel {
            visible: !root.calcMode
            menu: root
            model: displayModel
            active: root.opened
            plain: root.dmenuWheel
            anchors.left: root.dmenuWheel ? parent.left : wheelDivider.right
            anchors.leftMargin: root.dmenuWheel ? 0 : 10
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: root.dmenuWheel ? root.dmenuLabelH : 0
            anchors.bottom: parent.bottom
          }
        }
      }
    }
  }
}
