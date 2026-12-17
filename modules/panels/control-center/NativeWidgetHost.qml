import QtQuick 6.11

// Hosts one bar-widget component (audio, network, bluetooth, power, weather,
// agents, keyboard-layout, system-update, indicators: anything registered in
// BarWidgetRegistry) inside the notch, so its own logic and popup are reused
// as they are; this only chooses where it's parented and whether its own
// button visual shows through.
//
// Two ways this gets used:
//  - hideVisual: true  — the component's own bar-button UI is invisible
//    (opacity 0, but still laid out and positioned, so its popup anchors
//    exactly where our own tile/row visuals are drawn on top of it).
//    openNative() calls straight into the loaded Panel's open()/toggle(),
//    bypassing its hidden button's own click handling.
//  - hideVisual: false — the component's own UI IS the content (small
//    self-contained widgets like keyboard-layout / system-update /
//    indicators that have no separate popup worth re-skinning).
Item {
  id: root

  required property var registry
  required property string widgetId
  required property var barBridge
  property bool hideVisual: true
  // Passed straight through as the loaded widget's own `settings` — the
  // same inline per-instance config shell.json would give a real bar-widget
  // entry (e.g. core.indicators' `items`/`alwaysShow`).
  property var extraSettings: ({})
  // false: the loaded panel registers no commands (a glyph-only copy)
  property bool ipc: true

  readonly property var registryEntry: registry ? registry.widgets[widgetId] : null
  readonly property bool available: registryEntry !== null && registryEntry !== undefined
  readonly property var loadedItem: loader.item

  // Several native bar-widgets intentionally hide themselves when they have
  // nothing to show (keyboard-layout with only one layout configured sets
  // `visible: layoutLabel !== "" && multipleLayouts`; system-update sets
  // `visible: updateAvailable`). Exposed so a hideVisual:false host
  // (StatusRow) can collapse its own container to match, instead of showing
  // an empty pill for a widget that's deliberately not showing anything.
  // Deliberately just `visible`, not also implicitWidth: weather/agents/
  // indicators are always visible: true but their implicitWidth can read 0
  // transiently before their own internal text/icon metrics settle, which
  // would otherwise collapse rows that do have content to show.
  readonly property bool hasContent: !!loader.item && loader.item.visible !== false

  // hideVisual: true is meant to fill a tile's bounds exactly (so the popup
  // it opens anchors "below this tile"). hideVisual: false is meant to sit
  // inline at its own natural size (a small bar-widget icon shown as-is), so
  // it isn't force-stretched to whatever container it's dropped into.
  implicitWidth: hideVisual ? (parent ? parent.width : 200) : Math.max(1, loader.item ? loader.item.implicitWidth : 27)
  implicitHeight: hideVisual ? (parent ? parent.height : 40) : Math.max(1, loader.item ? loader.item.implicitHeight : 26)
  width: implicitWidth
  height: implicitHeight

  signal itemReady()

  Loader {
    id: loader
    anchors.fill: root.hideVisual ? parent : undefined
    active: root.available
    sourceComponent: root.available ? root.registryEntry.component : null
    opacity: root.hideVisual ? 0 : 1
    // A hidden loaded item must stay laid out (not visible:false) so its
    // anchorItem-based popup still resolves a real on-screen position —
    // opacity 0 keeps it "real" for mapToItem while painting nothing.
    onLoaded: {
      if (!item) return
      if ("bar" in item) item.bar = root.barBridge
      if ("moduleName" in item) item.moduleName = root.widgetId
      if ("settings" in item) item.settings = root.extraSettings
      if ("ipcOwner" in item) item.ipcOwner = root.ipc
      root.itemReady()
    }
  }

  // Panel-style widgets (audio/network/bluetooth/power, weather, agents)
  // expose open()/toggle(). Plain buttons that aren't a popup (the
  // indicators) have neither: their click calls triggerPress(button), so
  // keyboard activation calls the same function a real click does.
  //
  // An indicator container's own item has no triggerPress: the pressable item
  // sits several levels deeper, and two copies are loaded (active and
  // inactive block) with only one visible, hence findPressable's
  // `visible !== false` guard.
  function findPressable(item) {
    if (!item) return null
    if (typeof item.triggerPress === "function" && item.visible !== false) return item
    const kids = item.children || []
    for (var i = 0; i < kids.length; i++) {
      const found = findPressable(kids[i])
      if (found) return found
    }
    return null
  }
  function openNative() {
    if (!loader.item) return false
    if (typeof loader.item.open === "function") { loader.item.open(); return true }
    if (typeof loader.item.toggle === "function") { loader.item.toggle(); return true }
    if (typeof loader.item.triggerPress === "function") { loader.item.triggerPress(Qt.LeftButton); return true }
    const pressable = findPressable(loader.item)
    if (pressable) { pressable.triggerPress(Qt.LeftButton); return true }
    return false
  }

  function closeNative() {
    if (!loader.item) return
    if (typeof loader.item.close === "function") loader.item.close()
  }

  function isNativeOpen() {
    return loader.item && loader.item.opened === true
  }
}
