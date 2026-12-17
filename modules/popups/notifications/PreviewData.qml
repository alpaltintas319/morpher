import QtQuick 6.11
import "../../../Island"
import "../../../core/brain/bus"

// The island's preview of a new notification: the newest row of the
// service's list, for 5 s (10 s when it has buttons). Its buttons are the
// sender's own actions, which only live notifications still have.
Item {
  id: root
  visible: false
  property bool canShow: true          // the island is free for it
  signal shown()

  readonly property var service: MorpherBus.notif
  readonly property var model: root.service ? root.service.popupModel : null
  property var entry: null
  property var actions: []
  property bool showing: false
  readonly property real wantedWidth: 300
  readonly property real wantedHeight: root.actions.length > 0 ? 92 : 64

  // the control center replays history into the same list: that is not news
  property bool quiet: false
  property string lastKey: ""
  property int lastCount: 0

  Connections {
    target: root.model
    function onCountChanged() {
      // the previewed one went away (dismissed, cleared, closed by its app)
      if (root.showing && !root.quiet && root.findShown() < 0) root.dismiss()
      // only an arrival is news: after a dismiss (SUPER+comma) the older one
      // on top is not new, so it is not previewed again
      const grew = !!root.model && root.model.count > root.lastCount
      root.lastCount = root.model ? root.model.count : 0
      if (!grew && !root.quiet) return
      if (!root.model || root.model.count === 0) return
      const top = root.model.get(0)
      if (!top || top.originalId === undefined || top.originalId < 0) return
      const key = String(top.originalId) + ":" + String(top.timestamp)
      if (root.quiet) { root.lastKey = key; return }
      if (key === root.lastKey) return
      root.lastKey = key
      root.show(top)
    }
  }

  function show(entry) {
    if (!root.canShow) return
    root.entry = entry
    root.shownId = entry.originalId
    root.shownStamp = entry.timestamp
    root.actions = root.actionsOf(entry)
    timer.interval = root.actions.length > 0 ? 10000 : 5000     // time to reach a button
    root.showing = true
    root.shown()
    timer.restart()
  }
  function dismiss() { root.showing = false; timer.stop() }
  Timer { id: timer; onTriggered: root.showing = false }

  // reload the history into the list without previewing it
  function refreshHistory() {
    if (!root.service) return
    root.quiet = true
    root.service.showRecentHistory()
    quietTimer.restart()
  }
  // past the replay's burst, short enough not to swallow a real new one
  // the replay rebuilt the rows: the shown entry pointed at a removed one
  // (it drew nothing), so take its new row, or let it go if it isn't there
  Timer {
    id: quietTimer
    interval: 400
    onTriggered: {
      root.quiet = false
      if (!root.showing) return
      const i = root.findShown()
      if (i < 0) { root.dismiss(); return }
      root.entry = root.model.get(i)
      root.actions = root.actionsOf(root.entry)
    }
  }
  // the shown one by id, not by row (rows are rebuilt on a replay)
  property var shownId: null
  property var shownStamp: null
  function findShown() {
    const m = root.model
    if (!m || root.shownId === null) return -1
    for (let i = 0; i < m.count; i++) {
      const r = m.get(i)
      if (r.originalId === root.shownId && r.timestamp === root.shownStamp) return i
    }
    return -1
  }

  // up to 3: "Open" (the default action, or Morpher's own click command) first
  function actionsOf(entry) {
    const svc = root.service
    if (!svc || !entry) return []
    const out = []
    let hasDefault = !!entry.execArgv
    try {
      if (!svc.isRestoredRow(entry)) {
        const ref = svc.liveRefs[entry.originalId]
        const acts = ref && ref.actions ? ref.actions : []
        for (let i = 0; i < acts.length; i++) {
          const a = acts[i]
          if (!a) continue
          if (a.identifier === "default") hasDefault = true
          else if (a.text) out.push({ identifier: a.identifier, text: String(a.text) })
        }
      }
    } catch (e) {}
    if (hasDefault) out.unshift({ identifier: "default", text: "Open" })
    return out.slice(0, 3)
  }
  function indexOf(entry) {
    const m = root.model
    if (!m || !entry) return -1
    for (let i = 0; i < m.count; i++) {
      const r = m.get(i)
      if (r.originalId === entry.originalId && r.timestamp === entry.timestamp) return i
    }
    return -1
  }
  function invoke(entry, identifier) {
    const svc = root.service
    const index = root.indexOf(entry)
    if (!svc || index < 0) return
    if (identifier === "default") { svc.invokePopupDefault(index); return }
    try {
      const ref = svc.isRestoredRow(entry) ? null : svc.liveRefs[entry.originalId]
      const acts = ref && ref.actions ? ref.actions : []
      for (let i = 0; i < acts.length; i++)
        if (acts[i] && acts[i].identifier === identifier) { acts[i].invoke(); break }
    } catch (e) { console.warn("notif action failed:", e) }
    svc.dismissPopup(index)
  }
}
