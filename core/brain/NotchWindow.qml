import QtQuick 6.11
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Services.Pipewire
import QtQml.Models
import "../../Island"
import "../../modules/popups/briefs"
import "../../modules/popups/notifications"
import "../../modules/popups/osd"
import "../../modules/panels/control-center"
import "../../modules/panels/tray"
import "bus"
import "../compositor"

// One notch per screen (Variants per screen, so plugging in a display just
// works). States: collapsed / hovering / expanded, plus the tray context
// menu, hosted cards, OSD and notification preview.
PanelWindow {
  id: notchWindow

  required property var screen
  required property var notch // Notch.qml root — shared bar-contract values + registry

  // Made here, per screen, NOT passed in from Notch.qml (see the NOTE there:
  // a windowless Item passed into a PanelWindow makes it paint nothing).
  // A plain `id:` is only visible within this file; ControlCenter reads this
  // as `notchWindow.notchData`, so it is re-exposed through an alias.
  readonly property alias notchData: notchDataItem
  NotchData {
    id: notchDataItem
  }

  Component.onCompleted: { notch.registerWindow(notchWindow); notchWindow.syncActivities() }
  Component.onDestruction: { notchWindow.unloadActivities(); notch.unregisterWindow(notchWindow) }

  // ---- bar-contract bridge: this window IS `bar` for any hosted bar-widget
  // component (see NativeWidgetHost.barBridge / Tile.barBridge). ----
  readonly property var shell: notch.shell
  readonly property string position: notch.position
  readonly property bool vertical: notch.vertical
  readonly property int barSize: notch.barSize
  readonly property color foreground: notch.foreground
  readonly property color barForeground: notch.barForeground
  readonly property color background: "#000000"
  readonly property color urgent: "#a55555"
  readonly property bool foregroundAnimationEnabled: true
  readonly property string fontFamily: notch.fontFamily
  function run(command) { notch.run(command) }
  function shellQuote(value) { return notch.shellQuote(value) }
  property var activePopout: null
  function requestPopout(owner) { notchWindow.activePopout = owner }
  function releasePopout(owner) { if (notchWindow.activePopout === owner) notchWindow.activePopout = null }
  function switchPanelFrom() { return false }
  // Hosted native widgets (weather/agents/keyboard-layout icons, etc. via
  // NativeWidgetHost with hideVisual:false) call these on hover. No shared
  // tooltip popup surface here yet — no-op rather than a hard TypeError.
  function showTooltip(target, text) { }
  function hideTooltip(target) { }

  // ---- sizes ----
  // One notch HEIGHT (36) for collapsed and split, so the split never
  // overlaps windows; width 160 collapsed / 300 split.
  property int collapsedWidth: 140
  property int collapsedHeight: 36
  // ---- divider / second activity ----
  // When something is live (music for now) the collapsed island widens by
  // a faint line splits clock | activity. One divider max. The divider sits
  // at the exact center; clock hugs the left, activity the right, both
  // `splitMargin` from the black body's edges (12 = concave top corner).
  property int splitWidth: 264
  property int splitHeight: notchWindow.collapsedHeight
  property int splitMargin: 14
  readonly property bool isCollapsedState: !notchWindow.trayMenuOpen && !notchWindow.inputOpen && !notchWindow.cardActive
    && !notchWindow.showingDrillIn && !notchWindow.expanded && !notchWindow.showingPreview
    && !notchWindow.showingOsd && !notchWindow.showingBrief && !notchWindow.hovering && notchWindow.openCard === "" && !notchWindow.showingAlert
  // ---- activities: every module of kind "activity" in modules.json that
  // shell.json switches on. The island knows them only through their Data
  // (Island/parts/ActivityData.qml): never by name.
  property var activities: []           // their Data, in modules.json order
  function activity(id) { return notchWindow.activities.find(m => m.activityId === id) || null }
  readonly property var activityEntries: {
    const reg = notch.pluginRegistry
    if (!reg) return []
    reg.registryRevision
    const out = []
    for (const id in reg.installedPlugins)
      if (reg.hasKind(reg.installedPlugins[id], "activity") && reg.isEnabled(id)) out.push(reg.installedPlugins[id])
    return out
  }
  onActivityEntriesChanged: notchWindow.syncActivities()
  Item { id: dataHost; visible: false }
  property var loadedActivities: ({})   // module id -> { data, views }
  function syncActivities() {
    const want = notchWindow.activityEntries
    const keep = {}
    for (const e of want) keep[e.id] = true
    for (const id in notchWindow.loadedActivities) if (!keep[id]) notchWindow.unloadActivity(id)
    const list = []
    for (const e of want) {
      if (!notchWindow.loadedActivities[e.id]) notchWindow.loadActivity(e)
      if (notchWindow.loadedActivities[e.id]) list.push(notchWindow.loadedActivities[e.id].data)
    }
    notchWindow.activities = list
    stripItem.update()
  }
  function loadActivity(e) {
    const url = notch.pluginRegistry.entryPointUrl(e, "activity")
    const c = Qt.createComponent(url)
    if (c.status !== Component.Ready) { console.warn("activity " + e.id + ": " + c.errorString()); return }
    const d = c.createObject(dataHost, { panel: notchWindow })
    if (!d) { console.warn("activity " + e.id + ": could not start"); return }
    const views = []
    const make = file => {
      if (String(file) === "") return null
      const vc = Qt.createComponent(file)
      if (vc.status !== Component.Ready) { console.warn("activity " + e.id + ": " + vc.errorString()); return null }
      const props = { panel: notchWindow }
      props[d.viewKey] = d
      const v = vc.createObject(moduleLayer, props)
      if (v) views.push(v)
      return v
    }
    d.activityItem = make(d.activityView)
    d.cardItem = make(d.cardView)
    if (d.cardItem) {
      d.cardItem.open = Qt.binding(() => d.cardOpen && !(d.systemCard && notchWindow.sysCardYields))
      d.cardMade(d.cardItem)
    }
    d.alertItem = make(d.alertView)
    d.inputItem = make(d.inputView)
    if (d.inputItem) {
      d.inputItem.open = Qt.binding(() => !!d.inputOpen)
      d.inputItem.close.connect(() => notchWindow.closeInput())
    }
    d.layerItem = make(d.layerView)
    if (d.activityItem) d.activeChanged.connect(() => notchWindow.activityMoved(d))
    const m = Object.assign({}, notchWindow.loadedActivities)
    m[e.id] = { data: d, views: views }
    notchWindow.loadedActivities = m
  }
  function unloadActivity(id) {
    const entry = notchWindow.loadedActivities[id]
    if (!entry) return
    if (notchWindow.openCard === entry.data.activityId) notchWindow.openCard = ""
    for (const v of entry.views) v.destroy()
    entry.data.destroy()
    const m = Object.assign({}, notchWindow.loadedActivities)
    delete m[id]
    notchWindow.loadedActivities = m
  }
  function unloadActivities() { for (const id in notchWindow.loadedActivities) notchWindow.unloadActivity(id) }
  // an activity came or went
  function activityMoved(d) {
    if (!d.active) {
      if (d.shutCardOnEnd) notchWindow.shutCard(d.activityId)
      stripItem.unhide(d.activityId)
    }
    stripItem.update()
  }

  readonly property bool secondaryActive: strip.visOrder.length > 0
  // right click: hide / unhide an activity (unless it handles the click itself)
  function toggleHide(id) {
    const m = notchWindow.activity(id)
    if (m && m.stripRightClick()) return
    if (strip.isHidden(id)) { strip.keepView = true; strip.unhide(id) }
    else strip.hide(id)
  }
  // a click on an activity in the strip: its own action, else its card
  function clickActivity(id) {
    const m = notchWindow.activity(id)
    if (!m || m.stripClick()) return
    if (m.cardItem) notchWindow.openCard = id
  }
  function browse(dir) { strip.browse(dir) }
  readonly property real islandVisW: strip.visibleWidth
  readonly property alias strip: stripItem
  Strip {
    id: stripItem
    entries: notchWindow.activities.filter(m => !!m.activityItem)
      .map(m => ({ id: m.activityId, active: !!m.active, yields: !!m.yields }))
    islandWidth: notchWindow.islandWidth
    splitWidth: notchWindow.splitWidth
    splitShown: notchWindow.splitShown
    wsCovered: notchWindow.isCollapsedState && notchWindow.showingWorkspaceBadge
    holdBrowse: notchWindow.clockHover
    canBrowse: notchWindow.isCollapsedState || notchWindow.hovering
    onBrowsed: notchWindow.hovering = false
  }

  // ---- briefs: modules/briefs (charging, Bluetooth, Wi-Fi, updated) ----
  readonly property alias briefs: briefData
  BriefData {
    id: briefData
    panel: notchWindow
    onShown: notchWindow.hovering = false
  }
  // not while anything else has the island (it just doesn't show)
  readonly property bool showingBrief: briefData.kind !== ""
    && !notchWindow.expanded && !notchWindow.trayMenuOpen && !notchWindow.inputOpen && !notchWindow.cardActive
    && !notchWindow.showingDrillIn && !notchWindow.showingPreview && !notchWindow.showingOsd
    && notchWindow.openCard === "" && !notchWindow.showingAlert

  // ---- the edge line: the progress of the module that drives it ----
  readonly property var edge: notchWindow.activities.find(m => m.drivesEdge) || noEdge
  QtObject {
    id: noEdge
    property string look: ""
    property bool active: false
    property bool failed: false
    property real frac: 0
    property string label: ""
    function jump() { }
    function finished() { }
  }
  // pointer on the clock half of the split: the clock becomes the job's %
  // or "Failed"; without a job, the workspaces
  readonly property bool clockHover: notchWindow.splitShown && !stripItem.dualSplit
    && bgMouse.containsMouse && bgMouse.mouseX < notchWindow.islandWidth / 2

  // the open card of an activity (one at a time): its id, or ""
  property string openCard: ""
  function shutCard(id) { if (notchWindow.openCard === id) notchWindow.openCard = "" }
  // IPC: close whatever is on top, then open this card (or just close it)
  function toggleCard(id) { const o = notchWindow.openCard !== id; notchWindow.closeOpen(); if (o) notchWindow.openCard = id }
  readonly property var openCardItem: { const m = notchWindow.activity(notchWindow.openCard); return m ? m.cardItem : null }
  readonly property bool sysCardOpen: { const m = notchWindow.activity(notchWindow.openCard); return !!m && m.systemCard }
  readonly property bool keyCardOpen: { const m = notchWindow.activity(notchWindow.openCard); return !!m && m.cardTakesKeys }
  // an OSD / notification preview / alert borrows the island: step aside, then return
  readonly property bool sysCardYields: notchWindow.showingOsd || notchWindow.showingPreview || notchWindow.showingAlert
  // anything bigger opening over a card (menu, tray, power, an input line, a panel) closes it
  readonly property bool biggerOpen: notchWindow.cardActive || notchWindow.trayMenuOpen || notchWindow.inputOpen
    || notchWindow.showingDrillIn
  onBiggerOpenChanged: if (notchWindow.biggerOpen) notchWindow.openCard = ""
  function closeSysCards() { if (notchWindow.sysCardOpen) notchWindow.openCard = "" }
  // an activity takes the island for its card: close what is open first
  function takeIsland() {
    for (let i = 0; i < 3 && notchWindow.somethingOpen; i++) notchWindow.closeOpen()
    notchWindow.hovering = false
  }

  // ---- alert: an activity's view over everything (a ringing call) ----
  readonly property var alertModule: notchWindow.activities.find(m => !!m.alerting && !!m.alertItem) || null
  readonly property bool showingAlert: !!notchWindow.alertModule
  function dismissAlert() { if (notchWindow.alertModule) notchWindow.alertModule.dismissAlert() }
  function clearForAlert() {
    notchWindow.openCard = ""
    notchWindow.closeCard()
    if (notchWindow.inputOpen) notchWindow.closeInput()
    if (notchWindow.trayMenuOpen) notchWindow.closeTrayMenu()
    if (notchWindow.showingDrillIn) notchWindow.closeDrillIn()
    if (notchWindow.expanded) notchWindow.toggleExpanded()
    if (notchWindow.showingPreview) notchWindow.dismissPreview()
    briefData.end()
  }

  // ---- input line: an activity's view that takes the island (reminders) ----
  readonly property var inputModule: notchWindow.activities.find(m => !!m.inputOpen && !!m.inputItem) || null
  readonly property bool inputOpen: !!notchWindow.inputModule
  function clearForInput() {
    notchWindow.closeCard()
    if (notchWindow.showingDrillIn) notchWindow.closeDrillIn()
    notchWindow.expanded = false
    notchWindow.trayMenuStack = []
    notchWindow.showingWorkspaceBadge = false
  }
  function dropInput() { for (const m of notchWindow.activities) if (m.inputOpen) m.inputOpen = false }
  function closeInput() {
    notchWindow.dropInput()
    notchWindow.hovering = false
  }

  property real nowSec: Date.now() / 1000
  Timer { interval: 1000; repeat: true; running: true; onTriggered: notchWindow.nowSec = Date.now() / 1000 }
  function fmtClock(sec) {
    sec = Math.max(0, Math.round(sec))
    const h = Math.floor(sec / 3600), m = Math.floor((sec % 3600) / 60), s = sec % 60
    const mm = (h > 0 && m < 10 ? "0" : "") + m, ss = (s < 10 ? "0" : "") + s
    return (h > 0 ? h + ":" : "") + mm + ":" + ss
  }
  // music starting while the pointer is on the notch: drop the hover so the split shows
  onSecondaryActiveChanged: if (notchWindow.secondaryActive) notchWindow.hovering = false
  readonly property bool splitShown: notchWindow.isCollapsedState && notchWindow.secondaryActive
  // 0..1, springs together with the island so clock/divider/bars move as one
  property real splitAmt: notchWindow.splitShown ? 1 : 0
  Behavior on splitAmt { IslandSpring { epsilon: 0.002 } }
  // The control center's fixed content width: one column (top items / icon
  // wheel / notification wheel).
  property int controlCenterContentWidth: 480
  property int historyPanelWidth: 0
  property int historyGap: 0
  // Everything in the expanded view (control center + notification panel) is
  // laid out at its design size and scaled uniformly by this factor, so
  // growing/shrinking the whole thing is one number.
  property real ccScale: 1.0
  readonly property int expandedWidth: Math.round((controlCenterContentWidth + historyGap + historyPanelWidth) * ccScale)
  property int expandedHeightMax: 460
  // Hover island size now comes from ClockCluster (date + workspace pills).
  readonly property real hoverWidth: clockCluster.hoverWidthWanted
  // ---- motion + glow ----
  // Motion lives in IslandSpring.qml (shared by every notch-style window).
  // Inner-glow colour for visualiser bars, OSD fill, occupied ws pills:
  // the theme accent tuned to read on black (ThemeColors.notchAccent);
  // follows theme switches live. Signal colours above stay fixed.
  property color glowColor: ThemeColors.notchAccent
  property real glowStrength: 1.0
  property real hoverTopMargin: 12
  property real hoverRowGap: 6
  property real wsItemSize: 12
  property real wsSpacing: 9
  property real hoverClockX: 32
  property real trayIconSize: 14
  property real traySpacing: 6
  property real trayMaxWidth: 56
  property real trayMenuWidth: trayMenu.wantedWidth   // sized by content
  property real trayMenuRowHeight: 24
  property real trayMenuMaxListHeight: 180
  property real trayMenuMargin: 8
  // a drill-in panel can ask for its own width (`notchWidth` on the panel
  // item, e.g. morpher.network = 600); others get 280.
  readonly property real drillInWidth: {
    const it = drillInHost.loadedItem
    return it && it.notchWidth > 0 ? it.notchWidth : 280
  }
  property real drillInHeightMax: 420

  // ---- diagnostic logging for the intermittent "collapses into an empty
  // hover-sized (or otherwise wrong-sized) black box" bug reported live,
  // not reliably reproducible in this sandbox (synthetic click/keyboard
  // input isn't trustworthy here — see prior gotchas). Cheap, always-on,
  // written to the journal (`journalctl --user _COMM=quickshell`) so the
  // exact flag state leading up to the *next* occurrence is captured
  // instead of guessed at. Remove once this is actually root-caused.
  function debugLog(tag) {
    console.log("[morpher.notch-debug] " + tag
      + " expanded=" + notchWindow.expanded
      + " hovering=" + notchWindow.hovering
      + " trayMenuOpen=" + notchWindow.trayMenuOpen
      + " showingDrillIn=" + notchWindow.showingDrillIn
      + " showingPreview=" + notchWindow.showingPreview
      + " showingOsd=" + notchWindow.showingOsd
      + " w=" + Math.round(notchWindow.islandWidth)
      + " h=" + Math.round(notchWindow.islandHeight))
  }

  // ---- state ----
  property bool expanded: false
  // the music card (modules/music), opened from the split's right half
  onExpandedChanged: if (notchWindow.expanded) notchWindow.openCard = ""
  property bool hovering: false
  // Which pane Tab-driven keyboard nav targets while expanded: the control
  // center (tiles/sliders/icons) or the notification history list beside
  // it. Reset whenever the panel closes so reopening always starts back on
  // the control center.
  property bool notifPaneFocused: false

  property bool showingWorkspaceBadge: false
  property int workspaceBadgeNum: 1
  property real workspaceBadgeExtraWidth: 0
  function showWorkspaceBadge(num) {
    if (notchWindow.hovering || notchWindow.expanded || notchWindow.trayMenuOpen) return
    notchWindow.workspaceBadgeNum = num
    notchWindow.showingWorkspaceBadge = true
    workspaceBadgeTimer.restart()
  }
  Timer { id: workspaceBadgeTimer; interval: 1500; repeat: false; onTriggered: notchWindow.showingWorkspaceBadge = false }

  property var trayMenuStack: []
  property string trayMenuAppTitle: ""
  readonly property bool trayMenuOpen: trayMenuStack.length > 0
  readonly property real trayMenuHeight: trayMenu.contentHeight + trayMenuMargin * 2

  function toggleExpanded() {
    notchWindow.debugLog("toggleExpanded-before")
    if (!notchWindow.expanded) notchWindow.closeCard()
    notchWindow.expanded = !notchWindow.expanded
    if (notchWindow.expanded) {
      notchWindow.showingWorkspaceBadge = false
      notchWindow.refreshNotificationHistory()
    } else {
      notchWindow.notifPaneFocused = false
      if (notchWindow.showingDrillIn) notchWindow.closeDrillIn()
      // `hovering` only changes on real pointer enter/exit. Collapsing shrinks
      // the surface out from under the cursor and Hyprland doesn't reliably
      // send a leave event for a resize, so `hovering` can stay true and the
      // collapsed island would draw at hover size. Force it false on every
      // collapse; a real mouse move re-enters if the cursor is still on it.
      notchWindow.hovering = false
    }
    notchWindow.debugLog("toggleExpanded-after")
  }
  // Bridges Notch.qml root's summonBarWidget()/hideBarWidget()/isBarWidgetOpen()
  // (the bar.* contract shell.qml calls into) down to a specific tile's drill-in.
  function openTileFor(id) {
    if (!notchWindow.expanded) { notchWindow.expanded = true; notchWindow.refreshNotificationHistory() }
    return controlCenter.openWidget(id)
  }
  function closeTileFor(id) { controlCenter.closeWidget(id); return true }
  function isTileOpen(id) { return controlCenter.isWidgetOpen(id) }

  function openTrayMenu(item) {
    notchWindow.expanded = false
    notchWindow.showingWorkspaceBadge = false
    notchWindow.trayMenuAppTitle = item.title
    notchWindow.trayMenuStack = [item.menu]
  }
  // Same stale-hovering risk as toggleExpanded()'s collapse branch above —
  // openTrayMenu() always sets expanded=false first, so closing the tray
  // menu drops straight from trayMenuWidth down to whatever `hovering`
  // happens to be, without ever passing back through toggleExpanded()'s own
  // reset.
  function closeTrayMenu() {
    notchWindow.debugLog("closeTrayMenu-before")
    notchWindow.trayMenuStack = []
    notchWindow.hovering = false
    notchWindow.debugLog("closeTrayMenu-after")
  }
  function trayMenuDrillIn(entry) { notchWindow.trayMenuStack = notchWindow.trayMenuStack.concat([entry]) }
  function trayMenuBack() {
    if (notchWindow.trayMenuStack.length > 1) notchWindow.trayMenuStack = notchWindow.trayMenuStack.slice(0, -1)
  }

  // ---- hosted cards (ONE ISLAND rule): overlay plugins don't open their own
  // windows; their card item is moved into `cardHost` below.
  readonly property bool isCardHost: Quickshell.screens.length === 0 || notchWindow.screen === Quickshell.screens[0]
  readonly property var hostedCard: notchWindow.isCardHost ? MorpherBus.card : null
  // optional `cardReady` (e.g. the menu waits for its rows)
  readonly property bool cardActive: !!notchWindow.hostedCard && !!notchWindow.hostedCard.opened
    && (notchWindow.hostedCard.cardReady === undefined || !!notchWindow.hostedCard.cardReady)
  readonly property real cardIslandWidth: notchWindow.cardActive ? notchWindow.hostedCard.cardWidth + 24 : 0
  readonly property real cardIslandHeight: notchWindow.cardActive ? Math.max(notchWindow.collapsedHeight, notchWindow.hostedCard.cardHeight) : 0
  function adoptCard() {
    const c = notchWindow.hostedCard
    for (let i = 0; i < cardHost.children.length; i++) cardHost.children[i].visible = false
    if (!c || !c.cardItem) return
    c.cardItem.parent = cardHost
    c.cardItem.visible = true
  }
  onHostedCardChanged: { notchWindow.adoptCard(); if (notchWindow.cardActive) focusPrimeTimer.restart() }
  onCardActiveChanged: {
    if (!notchWindow.cardActive) { notchWindow.hovering = false; return }
    notchWindow.adoptCard()
    if (notchWindow.showingDrillIn) notchWindow.closeDrillIn()
    notchWindow.expanded = false
    notchWindow.trayMenuStack = []
    notchWindow.dropInput()
    notchWindow.showingWorkspaceBadge = false
  }
  function closeCard() { if (notchWindow.cardActive) notchWindow.hostedCard.close() }

  // ---- notification preview: modules/notifications ----
  readonly property var notifService: MorpherBus.notif
  readonly property alias preview: previewData
  PreviewData {
    id: previewData
    // the incoming-call alert wins over any preview (it stays in history)
    canShow: !notchWindow.expanded && !notchWindow.trayMenuOpen && !notchWindow.showingAlert
    onShown: notchWindow.showingWorkspaceBadge = false
  }
  readonly property bool showingPreview: previewData.showing
  // a popup (preview, OSD) is drawn only while it is the island's state:
  // anything above it in targetWidthRaw covers it, here and in the overlay
  // window (which would otherwise paint its island over a panel or card)
  readonly property bool popupCovered: notchWindow.showingAlert || notchWindow.cardActive || notchWindow.inputOpen
    || notchWindow.trayMenuOpen || notchWindow.showingDrillIn || notchWindow.expanded
  readonly property bool previewOnTop: notchWindow.showingPreview && !notchWindow.popupCovered
  readonly property bool osdOnTop: notchWindow.showingOsd && !notchWindow.popupCovered
  function dismissPreview() { previewData.dismiss() }

  // ---- confirmation toast (small, expanded-state-only cousin of the
  // notification preview) ----
  // Hosted widgets get no tooltip surface (NativeWidgetHost no-ops
  // showTooltip/hideTooltip), so toggling e.g. DND/StayAwake shows its text
  // here instead. Same look as the notification preview, but it shows while
  // expanded, which the real preview refuses to do on purpose.
  property bool showingConfirmation: false
  property string confirmationText: ""
  function showConfirmation(text) {
    notchWindow.confirmationText = text
    notchWindow.showingConfirmation = true
    confirmationRevertTimer.restart()
  }
  Timer { id: confirmationRevertTimer; interval: 1800; repeat: false; onTriggered: notchWindow.showingConfirmation = false }

  // ---- OSD: modules/osd (its own timer ends it) ----
  readonly property var osdInstance: MorpherBus.osd
  readonly property bool showingOsd: !!notchWindow.osdInstance && notchWindow.osdInstance.opened
    && !notchWindow.expanded && !notchWindow.trayMenuOpen && !notchWindow.showingDrillIn && !notchWindow.showingPreview
    && !notchWindow.showingAlert

  // the control center shows the history: reload it on every open
  function refreshNotificationHistory() { previewData.refreshHistory() }

  // ---- drill-in (panels morphed inline) ----
  // A tile's chevron can drill in two ways: `native` (default) opens the
  // widget's own popup window via the tile's hidden NativeWidgetHost.
  // `inline` (opt-in per tile, e.g. morpher.power) renders the panel inside
  // the island instead, replacing the control center, and the island morphs
  // to fit it.
  property string drillInWidgetId: ""
  readonly property bool showingDrillIn: drillInWidgetId !== ""
  // A hosted panel can close itself (e.g. Wi-Fi launching the speed test or QR
  // overlay). When it does, collapse the island instead of leaving an empty
  // black drill-in card behind. Our own closeDrillIn() clears the flag first,
  // so a normal back/Escape never triggers this.
  property bool drillInWasOpened: false
  Connections {
    target: drillInHost.loadedItem
    ignoreUnknownSignals: true
    function onOpenedChanged() {
      const item = drillInHost.loadedItem
      if (!item || notchWindow.drillInWidgetId === "") return
      if (item.opened) { notchWindow.drillInWasOpened = true; return }
      if (!notchWindow.drillInWasOpened) return
      notchWindow.drillInWasOpened = false
      // Deferred: collapsing unloads the hosted panel, and its own handler
      // (e.g. summonSpeedTest) is still on the stack calling summon().
      Qt.callLater(function() {
        if (notchWindow.expanded) notchWindow.toggleExpanded()
        else notchWindow.closeDrillIn()
      })
    }
  }

  function openDrillIn(id) {
    notchWindow.closeCard()
    if (notchWindow.drillInWidgetId === id) return
    notchWindow.drillInWasOpened = false
    notchWindow.drillInWidgetId = id
    Qt.callLater(() => { if (notchWindow.drillInWidgetId === id) drillInHost.openNative() })
  }
  function closeDrillIn() {
    notchWindow.debugLog("closeDrillIn-before")
    notchWindow.drillInWasOpened = false
    drillInHost.closeNative()
    notchWindow.drillInWidgetId = ""
    notchWindow.debugLog("closeDrillIn-after")
  }

  readonly property real hoverHeight: clockCluster.hoverHeightWanted
  readonly property real expandedHeight: Math.min(notchWindow.expandedHeightMax * notchWindow.ccScale,
    (controlCenter.implicitHeight + 32) * notchWindow.ccScale)
  readonly property real drillInHeight: Math.min(notchWindow.drillInHeightMax, drillInHost.implicitHeight + (drillInHeader.redesigned ? 32 : 48))

  // ---- FIXED-SIZE WINDOW, animated island inside ----
  // Resizing the layer surface every frame stutters: every size change is a
  // compositor configure round-trip. So the window is constant (big enough
  // for the largest state + spring overshoot), the black island (`island`
  // below) animates inside it, and `mask` makes the empty part click-through.
  // never smaller than the collapsed island
  readonly property real targetWidth: Math.max(notchWindow.collapsedWidth, targetWidthRaw)
  readonly property real targetHeight: Math.max(notchWindow.collapsedHeight, targetHeightRaw)
  // the island's size: the first state that is up wins
  readonly property real targetWidthRaw: notchWindow.showingAlert ? notchWindow.alertModule.alertItem.wantedWidth
    : notchWindow.cardActive ? notchWindow.cardIslandWidth
    : notchWindow.inputOpen ? notchWindow.inputModule.inputItem.wantedWidth
    : notchWindow.trayMenuOpen ? notchWindow.trayMenuWidth
    : notchWindow.showingDrillIn ? notchWindow.drillInWidth
    : notchWindow.expanded ? notchWindow.expandedWidth
    : notchWindow.showingPreview ? previewData.wantedWidth
    : notchWindow.showingOsd ? osdMorph.wantedWidth
    : notchWindow.showingBrief ? briefData.wantedWidth
    : notchWindow.openCardItem ? notchWindow.openCardItem.wantedWidth
    : notchWindow.hovering ? notchWindow.hoverWidth
    : notchWindow.secondaryActive ? notchWindow.splitWidth
    : notchWindow.collapsedWidth
  readonly property real targetHeightRaw: notchWindow.showingAlert ? notchWindow.alertModule.alertItem.wantedHeight
    : notchWindow.cardActive ? notchWindow.cardIslandHeight
    : notchWindow.inputOpen ? notchWindow.collapsedHeight
    : notchWindow.trayMenuOpen ? notchWindow.trayMenuHeight
    : notchWindow.showingDrillIn ? notchWindow.drillInHeight
    : notchWindow.expanded ? notchWindow.expandedHeight
    : notchWindow.showingPreview ? previewData.wantedHeight
    : notchWindow.showingOsd ? osdMorph.wantedHeight
    : notchWindow.showingBrief ? briefData.wantedHeight
    : notchWindow.openCardItem ? notchWindow.openCardItem.wantedHeight
    : notchWindow.hovering ? notchWindow.hoverHeight
    : notchWindow.secondaryActive ? notchWindow.splitHeight
    : notchWindow.collapsedHeight
  property real islandWidth: notchWindow.targetWidth
  property real islandHeight: notchWindow.targetHeight
  Behavior on islandWidth { IslandSpring {} }
  Behavior on islandHeight { IslandSpring {} }
  // For morpher-notch-check (journal): the size each state morphs to.
  onTargetWidthChanged: sizeLogTimer.restart()
  onTargetHeightChanged: sizeLogTimer.restart()
  Timer { id: sizeLogTimer; interval: 1; onTriggered: console.log("[morpher.notch-size] target=" + Math.round(notchWindow.targetWidth) + "x" + Math.round(notchWindow.targetHeight)) }

  implicitWidth: Math.ceil(Math.max(notchWindow.expandedWidth, 640, previewData.wantedWidth, 400) * 1.1)
  implicitHeight: Math.ceil(Math.max(notchWindow.expandedHeightMax * notchWindow.ccScale, notchWindow.drillInHeightMax, 200) * 1.1)
  // click-away: the window spans the full screen width (top/bottom
  // positions); mask = island + `sideCatcher`, a strip as tall as the reserved
  // exclusive zone (no app window ever sits there) that only exists while
  // something is open. A click on it closes whatever is open.
  mask: Region { item: island; Region { item: sideCatcher } }

  color: "transparent"
  surfaceFormat.opaque: false
  WlrLayershell.namespace: "morpher-bar"
  // Top layer: Hyprland hides it behind a fullscreen window, which is wanted
  // for the island's own states (a fullscreen game stays clean). A live switch
  // to Overlay does not take on an already-mapped surface, so the OSD and
  // notification preview are drawn a second time by TransientOverlay.qml
  // (always Overlay, click-through) to stay visible over fullscreen windows.
  WlrLayershell.layer: notchWindow.onOverlay ? WlrLayer.Overlay : WlrLayer.Top
  // The one exception: an activity asks to be seen over a fullscreen window
  // (`overFullscreen`, e.g. a reminder's Time's up) while this screen shows
  // one. A mapped surface ignores a live layer change, so the window is
  // unmapped, moved to Overlay and mapped again (and back the same way).
  readonly property bool fullscreenHere: Compositor.fullscreenOn(notchWindow.screen ? String(notchWindow.screen.name) : "")
  readonly property bool wantsOverlay: notchWindow.fullscreenHere && notchWindow.activities.some(m => !!m.overFullscreen)
  property bool onOverlay: false
  onWantsOverlayChanged: relayer.restart()
  Timer {
    id: relayer
    interval: 50
    onTriggered: {
      if (notchWindow.onOverlay === notchWindow.wantsOverlay) return
      notchWindow.visible = false
      notchWindow.onOverlay = notchWindow.wantsOverlay
      Qt.callLater(() => { notchWindow.visible = true })
    }
  }
  // Fixed, not implicitHeight-bound: hover/expanded/tray-menu growth lies on
  // top of windows instead of pushing them down every time the notch grows.
  // 27 so windows start below the 36 px island (gaps add ~10)
  exclusiveZone: 27
  // Exclusive, not OnDemand: OnDemand only grants focus on certain
  // compositor-side input events and is unreliable for layer-shell surfaces
  // on Hyprland (Escape would do nothing here).
  WlrLayershell.keyboardFocus: (notchWindow.expanded || notchWindow.trayMenuOpen || notchWindow.inputOpen || notchWindow.cardActive || notchWindow.keyCardOpen)
    ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

  // Opening via a mouse click reliably grabs keyboard focus; opening via
  // the SUPER+C keybind's IPC call did not (confirmed live, repeatedly).
  // Root cause, isolated by comparing against `morpher-menu` (which grabs
  // focus instantly on a keybind-triggered open, no hover needed): Menu.qml
  // actually unmaps its surface when closed and remaps fresh on open --
  // Hyprland reliably honors a layer's requested keyboard_interactivity at
  // *map* time. This window never unmaps (it's the persistent bar surface,
  // just resizing between collapsed/expanded), so toggling
  // WlrLayershell.keyboardFocus alone changes the request but Hyprland
  // doesn't proactively re-grant focus for an already-mapped surface --
  // confirmed live, it only does so once some pointer event (even a bare
  // hover, no click) prompts a refocus pass. `Ui/KeyboardPanel.qml` hit
  // this same "still-mapped, state-changing" case for its own fade-out/
  // reopen path and solved it with a *timed* Exclusive prime (75ms, their
  // own comment: "enough time for multiple Qt/Wayland commit cycles"), not
  // an immediate Qt.callLater -- a single event-loop tick fires before
  // Hyprland has actually processed the interactivity change over the wire.
  readonly property bool needsKeyboard: notchWindow.expanded || notchWindow.trayMenuOpen || notchWindow.inputOpen || notchWindow.cardActive
  onNeedsKeyboardChanged: if (notchWindow.needsKeyboard) focusPrimeTimer.restart()
  Timer {
    id: focusPrimeTimer
    interval: 75
    repeat: false
    onTriggered: {
      if (!notchWindow.needsKeyboard) return
      if (notchWindow.cardActive && typeof notchWindow.hostedCard.focusKeys === "function") notchWindow.hostedCard.focusKeys()
      else keyCatcher.forceActiveFocus()
    }
  }

  anchors {
    top: notchWindow.position === "top"
    bottom: notchWindow.position === "bottom"
    left: notchWindow.position !== "right"
    right: notchWindow.position !== "left"
  }

  readonly property bool horizontalBar: notchWindow.position === "top" || notchWindow.position === "bottom"
  readonly property bool somethingOpen: notchWindow.cardActive || notchWindow.showingAlert || notchWindow.inputOpen
    || notchWindow.trayMenuOpen || notchWindow.showingDrillIn || notchWindow.expanded
    || notchWindow.openCard !== ""
  function closeOpen() {
    if (notchWindow.cardActive) notchWindow.closeCard()
    else if (notchWindow.showingAlert) notchWindow.dismissAlert()
    else if (notchWindow.inputOpen) notchWindow.closeInput()
    else if (notchWindow.trayMenuOpen) notchWindow.closeTrayMenu()
    else if (notchWindow.showingDrillIn) notchWindow.closeDrillIn()
    else if (notchWindow.expanded) notchWindow.toggleExpanded()
    else if (notchWindow.openCard !== "") notchWindow.openCard = ""
  }

  // Invisible click-away strip beside the island (below it in z: the island
  // keeps its own clicks). Draws nothing.
  Item {
    id: sideCatcher
    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: notchWindow.position === "bottom" ? undefined : parent.top
    anchors.bottom: notchWindow.position === "bottom" ? parent.bottom : undefined
    height: (notchWindow.horizontalBar && notchWindow.somethingOpen) ? notchWindow.exclusiveZone : 0
    MouseArea {
      anchors.fill: parent
      enabled: parent.height > 0
      acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
      onClicked: { notchWindow.debugLog("click-away"); notchWindow.closeOpen() }
    }
  }

  Item {
  id: island
  width: notchWindow.islandVisW
  height: notchWindow.islandHeight
  anchors.horizontalCenter: parent.horizontalCenter
  anchors.top: notchWindow.position === "bottom" ? undefined : parent.top
  anchors.bottom: notchWindow.position === "bottom" ? parent.bottom : undefined

  Island {
    anchors.fill: parent
  }

  // BeforeItem priority (matching Menu.qml's keyCatcher pattern) so this
  // sees Escape/arrow keys before any descendant (a TextInput inside a
  // drill-in, a MouseArea, etc.) can grab active focus and swallow them.
  Item {
    id: keyCatcher
    anchors.fill: parent
    focus: notchWindow.expanded || notchWindow.trayMenuOpen || notchWindow.inputOpen || notchWindow.keyCardOpen
    Keys.priority: Keys.BeforeItem
    // Arrow/Return/Space keys route to whichever surface is currently on
    // top: tray menu / power menu > drill-in (the loaded native panel's own
    // handleKey, if it implements one) > control center. Same "one thing
    // active at a time" precedence toggleExpanded()/openDrillIn() already use.
    Keys.onPressed: function(event) {
      if (notchWindow.inputOpen) {
        const input = notchWindow.inputModule.inputItem
        if (event.key === Qt.Key_Escape) input.clearOrClose()
        else input.typeKey(event)
        event.accepted = true
        return
      }
      if (event.key === Qt.Key_Escape) {
        if (notchWindow.keyCardOpen) notchWindow.shutCard(notchWindow.openCard)
        else if (notchWindow.trayMenuOpen) notchWindow.closeTrayMenu()
        else if (notchWindow.showingDrillIn) notchWindow.closeDrillIn()
        else if (notchWindow.expanded) notchWindow.toggleExpanded()
        event.accepted = true
        return
      }
      if (notchWindow.trayMenuOpen) {
        if (trayMenu.handleKey(event)) event.accepted = true
        return
      }
      if (notchWindow.showingDrillIn) {
        const item = drillInHost.loadedItem
        if (item && typeof item.handleKey === "function" && item.handleKey(event)) event.accepted = true
        return
      }
      if (notchWindow.expanded) {
        if (controlCenter.handleKey(event)) event.accepted = true
        return
      }
    }
  }

  // Hard clip everything below to the panel's own rectangle, so content drawn
  // inline (control center, tray menu) never bleeds past the notch's shape.
  // Popup *windows* are separate surfaces and aren't affected.
  Item {
    id: contentArea
    anchors.fill: parent
    clip: true

    MouseArea {
      id: bgMouse
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: (mouse) => {
        // right-click (collapsed only): on an activity = hide it until its
        // reason ends (SUPER + scroll peeks at hidden ones)
        if (mouse.button === Qt.RightButton) {
          if (!notchWindow.isCollapsedState) return
          const onRight = mouse.x > notchWindow.islandWidth / 2
          let id = ""
          if (notchWindow.splitShown && stripItem.visOrder.length > 0 && (onRight || stripItem.dualSplit))
            id = onRight ? stripItem.visOrder[stripItem.visOrder.length - 1] : stripItem.visOrder[0]
          if (id !== "") notchWindow.toggleHide(id)
          return
        }
        // incoming-call alert: a click on its empty part dismisses it
        // (Answer / Decline have their own MouseAreas on top)
        if (notchWindow.showingAlert) notchWindow.dismissAlert()
        else if (notchWindow.inputOpen) notchWindow.closeInput()
        else if (notchWindow.trayMenuOpen) notchWindow.closeTrayMenu()
        else if (notchWindow.showingDrillIn) notchWindow.closeDrillIn()
        else if (notchWindow.showingPreview) notchWindow.dismissPreview()
        // cards: empty-space click closes them
        else if (notchWindow.openCard !== "") notchWindow.openCard = ""
        // split: right half = newest visible activity, left half (dual) = the
        // older visible one; otherwise the left half / clock = control center
        else if (notchWindow.splitShown && stripItem.visOrder.length > 0
                 && (mouse.x > notchWindow.islandWidth / 2 || stripItem.dualSplit)) {
          const id = mouse.x > notchWindow.islandWidth / 2
            ? stripItem.visOrder[stripItem.visOrder.length - 1] : stripItem.visOrder[0]
          notchWindow.clickActivity(id)
        }
        // clock / idle click = the Morpher menu (control center stays on
        // SUPER+C; a click still closes it when it is open)
        else if (notchWindow.expanded) notchWindow.toggleExpanded()
        else notchWindow.run("morpher-menu toggle root")
      }
      onEntered: {
        // No hover while the divider split is up (music etc.).
        if (!notchWindow.expanded && !notchWindow.secondaryActive && notchWindow.openCard === "" && !notchWindow.showingAlert) { notchWindow.hovering = true; notchWindow.showingWorkspaceBadge = false }
        notchWindow.debugLog("mouseArea-entered")
      }
      onExited: { notchWindow.hovering = false; notchWindow.debugLog("mouseArea-exited") }
    }

    ClockCluster {
      id: clockCluster
      panel: notchWindow
    }

    // dividers (1 px, white 20 %, middle 56 % of the height), one on the
    // left edge of each activity, moving with it (see the strip above)
    Repeater {
      model: stripItem.ids
      delegate: Rectangle {
        required property string modelData
        readonly property var sl: stripItem.slotOf(modelData)
        readonly property real p: sl.effP
        readonly property real leave: sl.leave
        readonly property real presence: sl.presence
        width: 1
        height: Math.round(notchWindow.islandHeight * 0.56)
        x: Math.round(stripItem.slotX(p) - stripItem.slotPitch / 2)
        y: Math.round((notchWindow.islandHeight - height) / 2)
        color: Qt.rgba(1, 1, 1, 0.2)
        opacity: stripItem.clamp01(notchWindow.splitAmt) * presence * stripItem.divFade(p) * (1 - leave)
        visible: opacity > 0.01
      }
    }

    // every activity's views (strip, card, alert, input, layer), made by
    // loadActivity(); they place themselves in the island
    Item {
      id: moduleLayer
      anchors.fill: parent
    }

    BriefMorph { panel: notchWindow; briefs: briefData; shown: notchWindow.showingBrief }

    // Tray icons live in ControlCenter's icon wheel, reachable by keyboard
    // too, not in the hover row.

    TrayMenu {
      id: trayMenu
      panel: notchWindow
      anchors.fill: parent
    }

    // hosted card plugins live here (see adoptCard); their card item centers
    // itself (anchors.horizontalCenter, y 0) and is revealed by contentArea's clip
    Item {
      id: cardHost
      anchors.fill: parent
      z: 50
      visible: opacity > 0
      opacity: notchWindow.cardActive ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: notchWindow.cardActive ? 180 : 110; easing.type: Easing.OutCubic } }
    }

    // centres itself (no anchors from here)
    NotificationPreview {
      id: notificationPreview
      preview: previewData
      shown: notchWindow.previewOnTop
    }

    OsdMorph {
      id: osdMorph
      panel: notchWindow
      shown: notchWindow.osdOnTop
    }

    // Confirmation toast -- see NotchWindow's showConfirmation() comment
    // for why this is a separate, simpler cousin of NotificationPreview
    // rather than the same component: no app icon, no window resize, and
    // it has to work while expanded (drawn above the drill-in view too,
    // z-order after everything else in contentArea).
    Rectangle {
      id: confirmationToast
      // Declared before controlCenter/historyPanel/drillInPanel in this
      // file, so without an explicit z it painted *behind* them (QML
      // siblings stack in declaration order by default) -- confirmed live,
      // only a sliver poked out above the Wi-Fi/Bluetooth tiles. Forced
      // above everything else in contentArea instead of relying on
      // reordering the file.
      z: 100
      visible: notchWindow.showingConfirmation
      opacity: visible ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
      // Centered over the control center specifically, not the whole
      // (potentially wider, history-panel-included) window -- centering
      // on the full width put this dead center over the notification
      // panel's own "Notifications" header, overlapping it.
      // Centered over the (scaled) control center column.
      x: (16 + (notchWindow.controlCenterContentWidth - 32) / 2) * notchWindow.ccScale - width / 2
      anchors.top: parent.top
      anchors.topMargin: 10
      width: confirmationText.implicitWidth + 24
      height: confirmationText.implicitHeight + 16
      radius: IslandStyle.radiusButton
      color: "#000000"
      border.width: 1
      border.color: "#333"

      Text {
        textFormat: Text.PlainText
        id: confirmationText
        anchors.centerIn: parent
        text: notchWindow.confirmationText
        color: "white"
        font.pixelSize: 11
        font.weight: Font.Medium
      }
    }

    // Fixed content width (not anchors.right — that would stretch it to
    // fill the whole notch, fighting the "shift left, open a panel to the
    // right" layout the history panel needs) so it stays put at its own
    // size regardless of whether the history panel beside it is open.
    Item {
      id: ccLayer
      width: notchWindow.controlCenterContentWidth + notchWindow.historyGap + notchWindow.historyPanelWidth
      height: controlCenter.implicitHeight + 32
      scale: notchWindow.ccScale
      transformOrigin: Item.TopLeft

    ControlCenter {
      id: controlCenter
      panel: notchWindow
      notchData: notchWindow.notchData
      registry: notchWindow.notch.barWidgetRegistry
      visible: notchWindow.expanded && !notchWindow.showingDrillIn
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.margins: 16
      width: notchWindow.controlCenterContentWidth - 32
    }

    }

    // Panel content morphed inline: replaces the control center while active
    // (same "one thing at a time" pattern as the tray menu). Only tiles set to
    // `inline` land here; the rest open their own popup via the tile's host.
    Item {
      id: drillInPanel
      visible: notchWindow.showingDrillIn
      opacity: visible ? 1 : 0
      Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
      anchors.top: parent.top
      anchors.left: parent.left
      anchors.margins: 16
      width: notchWindow.drillInWidth - 32

      // back arrow: hidden for panels that declare notchWidth; Esc goes back
      // instead
      Item {
        id: drillInHeader
        readonly property bool redesigned: !!drillInHost.loadedItem && drillInHost.loadedItem.notchWidth > 0
        visible: !drillInHeader.redesigned
        width: parent.width
        height: drillInHeader.redesigned ? 0 : 20
        Text {
          textFormat: Text.PlainText
          text: "‹"
          color: "#ccc"
          font.pixelSize: IslandStyle.sizeTitle
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          MouseArea {
            anchors.fill: parent
            anchors.margins: -6
            onClicked: notchWindow.closeDrillIn()
          }
        }
      }

      NativeWidgetHost {
        id: drillInHost
        anchors.top: drillInHeader.bottom
        anchors.topMargin: drillInHeader.redesigned ? 0 : 8
        anchors.left: parent.left
        registry: notchWindow.notch.barWidgetRegistry
        widgetId: notchWindow.drillInWidgetId
        barBridge: notchWindow
        hideVisual: false
      }
    }
  }
  // above all content, outside contentArea's clip (its glow reaches out)
  EdgeLine { panel: notchWindow; anchors.fill: parent }
  } // island
}
