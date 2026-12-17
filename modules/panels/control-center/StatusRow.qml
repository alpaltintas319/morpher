import QtQuick 6.11
import "../../../Island"

// One "homeless" bar-widget icon (weather, agent limits, keyboard layout,
// update indicator, DND/nightlight/reminder indicators): widgets without a
// place in the clock-only island. No pill background, no full-width row:
// these sit side by side in a plain Row in ControlCenter, drawn by the widget
// itself (its own icon/label), small and secondary.
//
// Some native widgets intentionally show nothing some/most of the time
// (keyboard-layout only draws a label once a second layout is configured;
// system-update only draws an icon once an update is actually pending).
// This collapses to zero width itself when that's the case, so the Row
// doesn't leave a gap or extra spacing for it.
Item {
  id: root

  property var registry: null
  property string widgetId: ""
  property var barBridge: null
  property var settings: ({})
  property bool hasCursor: false
  // Optional: replaces the widget's own click action entirely, for both
  // keyboard (activate()) and mouse (the MouseArea below).
  property var activateOverride: null

  // Optional ({glyph, active}): replaces the widget's own visual with a Text
  // of that glyph, lit when active.
  property var visualOverride: null

  readonly property bool hasContent: nativeHost.hasContent
  function activate() {
    if (typeof root.activateOverride === "function") { root.activateOverride(); return }
    nativeHost.openNative()
  }

  // Gap owned by this item itself, not the parent Row's `spacing` — Row
  // only skips spacing around `visible: false` children, and this root
  // must stay `visible: true` always (an invisible ancestor stopped the
  // NativeWidgetHost's Loader below from ever instantiating its content in
  // practice — see NativeWidgetHost.qml / omaq memory for the full story).
  // Folding the gap into this item's own width means a collapsed icon
  // (widgetId with nothing to show right now) contributes exactly zero
  // width AND zero gap, so the Row never shows a dead stretch for it.
  property real gap: 14

  // Every icon's own natural size differs (weather/keyboard-layout can
  // carry a text label alongside their glyph, a plain indicator is just a
  // glyph). A real grid needs every cell to be the *same* fixed width no
  // matter what -- `slot` below is a fixed-size Item (not sized to
  // nativeHost at all), with the actual content anchors.centerIn'd inside
  // it. That's what makes both the spacing between icons and the
  // selection outline identical for every icon regardless of its own
  // content size, and lines up correctly between wrapped rows (a cell
  // that *grows* to fit wider content breaks column alignment against the
  // row below/above, even if the cell looks fine in isolation -- confirmed
  // live: an earlier version let contentWidth grow past the slot for
  // whichever icon had a wider implicitWidth, which visibly shifted that
  // column out of line with the row below it). Content wider than the
  // slot now just clips evenly on both sides (root's clip:true) instead
  // of growing the cell -- an acceptable tradeoff for actual grid
  // alignment, and none of the icons live here today are wide enough for
  // it to matter in practice.
  property real slotWidth: 20
  property real slotHeight: 20

  width: hasContent ? gap + root.slotWidth : 0
  height: 32
  clip: true

  Item {
    id: slot
    anchors.left: parent.left
    anchors.leftMargin: root.gap
    anchors.verticalCenter: parent.verticalCenter
    width: root.slotWidth
    height: root.slotHeight

    NativeWidgetHost {
      id: nativeHost
      anchors.centerIn: parent
      registry: root.registry
      widgetId: root.widgetId
      barBridge: root.barBridge
      hideVisual: false
      ipc: false
      extraSettings: root.settings
      opacity: root.visualOverride === null ? 1 : 0
    }

    Text {
      textFormat: Text.PlainText
      visible: root.visualOverride !== null
      anchors.centerIn: parent
      text: root.visualOverride ? root.visualOverride.glyph : ""
      // A plain opacity dip (1 vs 0.45) read as no change at all at this
      // size in a screenshot -- confirmed live, toggling DND on/off looked
      // pixel-identical. Color contrast (white vs a visibly muted gray,
      // matching how the *other* indicators' own inactive state actually
      // looks) is the clearer signal.
      color: (root.visualOverride && root.visualOverride.active) ? "white" : "#777"
      font.family: IslandStyle.iconFont
      font.pixelSize: 14
    }

    // Only present (and only takes clicks) when activateOverride is set --
    // every other icon's own native MouseArea (buried inside nativeHost's
    // loaded content) keeps handling clicks completely unaffected, exactly
    // as before. A disabled MouseArea passes events through to whatever's
    // beneath it, so this is a no-op overlay for every icon except the one
    // that actually sets an override.
    MouseArea {
      anchors.fill: parent
      enabled: root.activateOverride !== null
      onClicked: root.activate()
    }

    // Keyboard-cursor outline -- no fill (these icons have no pill
    // background of their own), just a stroke matching the notch's own
    // grayscale language, not a separate accent color. Fills the slot
    // exactly, so it's the same size on every icon by construction.
    Rectangle {
      visible: root.hasCursor
      anchors.fill: parent
      radius: 4
      color: "transparent"
      border.width: 2
      border.color: "white"
    }
  }
}
