import QtQuick 6.11
import "../../Island"

// The strip of activities next to the clock in the collapsed island.
// Slots in island x: 0 = left half, 1 = right half, -1 / 2 = off the edges.
// One activity: slot 1, the clock in 0. Two: the older in 0, the newer in 1,
// the clock out left. More: the two newest show, the rest wait off the left
// edge until a slot frees up. A newcomer enters from the right; a leaver on
// the right slides out right, on the left shrinks into the divider, and the
// last one shrinks in place.
// Hidden (right click): out of the strip until its reason ends. Browsing
// (SUPER + scroll) steps back through pairs of every active one, hidden ones
// included, and returns to normal after 4 s.
// A `yields` activity (the idle phone) only shows when nothing else does,
// and shrinks / grows in place instead of sliding across the clock.
Item {
  id: strip
  visible: false

  // ---- from the island ----
  property var entries: []          // [{ id, active, yields }] in a fixed order
  property real islandWidth: 0
  property real splitWidth: 0
  property bool splitShown: false
  property bool wsCovered: false    // the workspace number takes the left slot
  property bool holdBrowse: false   // pointer on the clock: don't leave browsing yet
  property bool canBrowse: false
  signal browsed()

  readonly property var ids: (strip.entries || []).map(e => e.id)
  property var allOrder: []         // arrival order of every active one
  property var actOrder: []         // the same without hidden ones
  property var visOrder: []         // what shows: the 2 newest, or a browse window
  readonly property bool dualSplit: strip.visOrder.length === 2
  property var hidden: []
  property string forceNewest: ""   // comes back as the newest (e.g. Time's up)
  property bool keepView: false     // an unhide while browsing stays in view

  // ---- the slots ----
  StripSlot { id: parked; sid: ""; presence: 0 }
  property var slots: ({})
  Instantiator {
    model: strip.ids
    delegate: StripSlot {
      required property string modelData
      sid: modelData
      presence: strip.visOrder.length > 0 ? 1 : 0
    }
    onObjectAdded: (i, o) => { const m = Object.assign({}, strip.slots); m[o.sid] = o; strip.slots = m }
  }
  function slotOf(id) { return strip.slots[id] || parked }

  // the clock's own slot: 0, or -1 (out left) in the dual split
  property bool clockAnim: true
  property real clockP: 0
  property real clockT: 0
  Behavior on clockP { enabled: strip.clockAnim; IslandSpring { epsilon: 0.002 } }

  // ---- geometry ----
  function clamp01(v) { return Math.max(0, Math.min(1, v)) }
  readonly property real slotPitch: strip.islandWidth / 2 - 12
  // items in slots 0..1 show fully, fading beyond
  function posFade(p) { return strip.clamp01(1 - Math.max(0, -p, p - 1) * 2) }
  // an item's divider (at p - 0.5): visible at the centre, gone at the edges
  function divFade(p) { const d = p - 0.5; return strip.clamp01(Math.min(d + 0.5, 1.5 - d) * 3) }
  function slotX(p) { return strip.islandWidth / 4 + 6 + p * strip.slotPitch + strip.stretch / 2 }
  // an item's centre from the island centre (a collapsing one stays where it was)
  function itemOffset(id) {
    const sl = strip.slotOf(id)
    if (sl.collapse) return strip.splitWidth / 4 - 6
    return strip.slotX(sl.effP) - strip.visibleWidth / 2
  }
  function leaveScale(l) { return Math.max(0.05, 1 - l) }

  // while things move the island bulges a little (0 at rest, most mid-move),
  // so sliding items stay over black
  function motionOf(sl) { return Math.max(Math.abs(sl.p - sl.t) * sl.presence, sl.leaving ? 0.5 : 0) }
  readonly property real motion: {
    if (strip.visOrder.length === 0) return 0
    let m = Math.abs(strip.clockP - strip.clockT)
    for (const id of strip.ids) m = Math.max(m, strip.motionOf(strip.slotOf(id)))
    return strip.clamp01(m)
  }
  readonly property real stretch: strip.splitShown ? 28 * 4 * strip.motion * (1 - strip.motion) : 0
  readonly property real visibleWidth: strip.islandWidth + strip.stretch

  // workspace number over the left slot of the dual split
  property real wsHide: strip.dualSplit && strip.wsCovered ? 1 : 0
  Behavior on wsHide { NumberAnimation { duration: strip.wsHide > 0.5 ? 220 : 120; easing.type: Easing.OutCubic } }
  function stripHidden(p) { return p < 0.5 ? strip.wsHide : 0 }

  // ---- hiding ----
  function isHidden(id) { return strip.hidden.indexOf(id) >= 0 }
  function hide(id) { if (!strip.isHidden(id)) strip.hidden = strip.hidden.concat([id]) }
  function unhide(id) { if (strip.isHidden(id)) strip.hidden = strip.hidden.filter(x => x !== id) }
  function restoreHidden() { strip.hidden = [] }
  onHiddenChanged: strip.update()

  // ---- browsing ----
  property int browseIdx: 0
  property int prevBrowseIdx: 0
  property real lastBrowseMs: 0
  // the normal pair, then pairs further back, then the clock + the oldest
  function browseWindows() {
    const all = strip.allOrder, n = all.length
    const w = [strip.actOrder.slice(-2)]
    for (let k = 1; k <= Math.max(1, n - 1); k++) {
      const win = all.slice(Math.max(0, n - k - 1), n - k + 1)
      if (win.length > 0 && win.join() !== w[w.length - 1].join()) w.push(win)
    }
    if (n > 1) w.push([all[0]])
    return w
  }
  function browse(dir) {
    const now = Date.now()
    if (now - strip.lastBrowseMs < 280) return   // touchpad: one step per 280 ms
    strip.lastBrowseMs = now
    if (!strip.canBrowse) return
    const w = strip.browseWindows()
    const next = Math.max(0, Math.min(w.length - 1, strip.browseIdx + (dir === "back" ? 1 : -1)))
    browseIdle.restart()
    if (next === strip.browseIdx) return
    strip.browsed()
    strip.browseIdx = next
    strip.update()
  }
  Timer {
    id: browseIdle
    interval: 4000
    onTriggered: {
      if (strip.holdBrowse) browseIdle.restart()
      else if (strip.browseIdx !== 0) { strip.browseIdx = 0; strip.update() }
    }
  }

  // after a left leaver (shrinking into the divider) whatever takes the left
  // slot starts a moment later, so it doesn't run over it
  property string pendingLeft: ""
  Timer {
    id: leftDelay
    interval: 140
    onTriggered: {
      if (strip.pendingLeft === "clock") strip.clockP = strip.clockT
      else if (strip.pendingLeft !== "") { const sl = strip.slotOf(strip.pendingLeft); sl.p = sl.t }
      strip.pendingLeft = ""
    }
  }

  // ---- the move ----
  // deferred: the change handlers that ask for it run before `entries` updates
  function update() { Qt.callLater(strip.apply) }
  function apply() {
    const entries = strip.entries || []
    const active = entries.filter(e => e.active).map(e => e.id)
    const yielder = (entries.find(e => e.active && e.yields) || {}).id || ""
    let all = strip.allOrder.filter(id => active.indexOf(id) >= 0)
    const arrived = active.filter(id => all.indexOf(id) < 0)
    const fn = strip.forceNewest
    strip.forceNewest = ""
    if (fn !== "" && all.indexOf(fn) >= 0) { all = all.filter(id => id !== fn); arrived.push(fn) }
    all = all.concat(arrived)
    strip.allOrder = all
    const present = all.filter(id => !strip.isHidden(id))
    if (yielder !== "" && present.length > 1 && present.indexOf(yielder) >= 0) present.splice(present.indexOf(yielder), 1)

    const prevVis = strip.visOrder
    const added = present.filter(id => strip.actOrder.indexOf(id) < 0)
    strip.actOrder = present
    // a newcomer resets browsing; otherwise keep the view (or clamp it)
    const wins = strip.browseWindows()
    if (arrived.length > 0) strip.browseIdx = 0
    else if (strip.keepView) {
      const at = wins.findIndex(w => w.join() === prevVis.join())
      if (at >= 0) strip.browseIdx = at
    }
    strip.keepView = false
    if (strip.browseIdx > wins.length - 1) strip.browseIdx = wins.length - 1
    const browsing = strip.browseIdx > 0
    const wasBrowsing = strip.prevBrowseIdx > 0
    strip.prevBrowseIdx = strip.browseIdx
    const vis = wins[strip.browseIdx]
    const idx = id => all.indexOf(id)
    const prevMin = prevVis.length ? Math.min.apply(null, prevVis.map(idx).filter(i => i >= 0).concat([1e9])) : 1e9
    const visMax = vis.length ? Math.max.apply(null, vis.map(idx)) : -1
    let leftLeaver = false
    for (const id of vis) strip.slotOf(id).resetLeave()

    const calm = yielder !== "" && !browsing && !wasBrowsing
    const yields = calm && prevVis.indexOf(yielder) >= 0 && vis.indexOf(yielder) < 0
    const returns = calm && vis.length === 1 && vis[0] === yielder && prevVis.length > 0 && prevVis.indexOf(yielder) < 0
    for (const id of strip.ids) {
      if (vis.indexOf(id) >= 0) continue
      const sl = strip.slotOf(id)
      const isActive = all.indexOf(id) >= 0
      if (id === yielder && yields) { sl.startLeave(true); continue }
      if (prevVis.indexOf(id) >= 0) {
        if (vis.length === 0) sl.startLeave(true)                              // last one: shrink in place
        else if (isActive && (browsing || wasBrowsing || !strip.isHidden(id)))
          sl.go(idx(id) > visMax ? 2 : -1)                                     // browsed past / pushed out
        else if (sl.p < 0.5) { leftLeaver = true; sl.startLeave(false) }      // left: into the divider
        else sl.go(2)                                                          // right: slide out right
      } else if (!isActive) { sl.resetLeave(); sl.jump(2) }                    // absent: park right
    }
    if (vis.length === 2) {
      for (let i = 0; i < 2; i++) {
        const id = vis[i], sl = strip.slotOf(id)
        // entering: older than what showed comes from the left, else the right
        if (prevVis.indexOf(id) < 0) { if (added.indexOf(id) < 0 && idx(id) < prevMin) sl.jump(-1); else sl.jump(2) }
        if (leftLeaver && i === 0 && prevVis.indexOf(id) < 0 && added.indexOf(id) < 0) {
          sl.t = 0; strip.pendingLeft = id; leftDelay.restart()                // a waiting one comes back
        } else sl.go(i)
      }
      strip.clockT = -1
      strip.clockP = -1
    } else {
      if (vis.length === 1) {
        const id = vis[0], sl = strip.slotOf(id)
        if (returns) { sl.jump(1); sl.enterGrow() }                            // grows back in place
        else if (prevVis.length === 0) sl.jump(1)                              // a fresh single appears in place
        else if (prevVis.indexOf(id) < 0) { if (idx(id) < prevMin) sl.jump(-1); else sl.jump(2); sl.go(1) }
        else sl.go(1)
      }
      strip.clockT = 0
      if (leftLeaver) { strip.pendingLeft = "clock"; leftDelay.restart() }
      else strip.clockP = 0
    }
    strip.visOrder = vis
  }
}
