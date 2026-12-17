import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import "util"
import "../../Island"

// The notch: a morphing island with a collapsed clock, hover glance and
// click-to-expand control center. Audio/wifi/bluetooth/battery status reads
// Pipewire/Bluez/UPower directly (multi-client, no ownership conflicts); the
// control center's drill-in pages load the bar-widget components from
// BarWidgetRegistry (see NativeWidgetHost.qml).
Item {
  id: root

  // ---- injected by Host.inject() ----
  // NOT `required`: Host assigns these after the object is constructed, and a
  // `required` property must have its value at construction time.
  property string morpherPath: ""
  property var barWidgetRegistry: null
  property var barConfig: null
  property var shell: null
  property var manifest: null
  property var pluginRegistry: null

  // ---- bar-contract values shared by every screen's NotchWindow ----
  readonly property string position: (barConfig && barConfig.position) ? String(barConfig.position) : "top"
  readonly property bool vertical: position === "left" || position === "right"
  readonly property int barSize: 26
  property bool barHidden: false
  // the island draws with IslandStyle, not the theme engine's tokens
  readonly property string fontFamily: IslandStyle.font
  readonly property color foreground: "white"
  readonly property color barForeground: foreground

  function run(command) { Util.execDetached(command) }
  function shellQuote(value) { return Util.shellQuote(value) }

  // Both sink and source must be tracked for their `.audio.volume`/`.audio.muted`
  // bindings to stay reactive: PwObjectTracker must track every Pipewire node
  // you want reactive properties from. One tracker for the whole plugin, not
  // one per screen.
  PwObjectTracker {
    objects: [Pipewire.defaultAudioSink, Pipewire.defaultAudioSource]
  }

  // NOTE: NotchData is made PER SCREEN inside NotchWindow.qml, not shared from
  // here: passing a windowless Item as a property into a PanelWindow makes that
  // window paint nothing at all (no errors; looks like a Quickshell / Qt Quick
  // scenegraph window-association quirk). The cost is one extra poller per
  // extra screen.

  // ---- live per-screen window registry, for external summon/IPC ----
  property var windows: []
  function registerWindow(w) { windows = windows.concat([w]) }
  function unregisterWindow(w) { windows = windows.filter(x => x !== w) }
  function primaryWindow() {
    for (const w of windows) if (w.expanded) return w
    return windows.length > 0 ? windows[0] : null
  }

  // ---- bar.* contract shell.qml calls on `shell.bar` directly ----
  function summonBarWidget(id) {
    const w = root.primaryWindow()
    return w ? w.openTileFor(String(id)) : false
  }
  function hideBarWidget(id) {
    const w = root.primaryWindow()
    if (!w) return false
    w.closeTileFor(String(id))
    return true
  }
  function isBarWidgetOpen(id) {
    const w = root.primaryWindow()
    return w ? w.isTileOpen(String(id)) : false
  }
  function panelWidgetIdAt(section, index) { return "" }
  function debugBarGeometry() { return [] }
  function toggleTransparency() { return "no-bar" } // not a concept this bar has (yet)

  Variants {
    model: Quickshell.screens

    delegate: Component {
      NotchWindow {
        required property var modelData
        screen: modelData
        notch: root
      }
    }
  }

  // Separate per-screen window, Overlay layer, purely for OSD/notification-
  // preview visibility above a fullscreen client -- see TransientOverlay.qml
  // for the full reasoning. Its own `notchWindow` lookup is reactive, so
  // this Variants block doesn't need to run after the one above.
  Variants {
    model: Quickshell.screens

    delegate: Component {
      TransientOverlay {
        required property var modelData
        screen: modelData
        notch: root
      }
    }
  }

  // `notch` IPC target so a keybind can toggle the control center directly,
  // e.g. `morpher-shell notch toggle`. Registered once here (not per window)
  // so several screens don't produce duplicate-handler warnings; always acts
  // on primaryWindow().
  Command {
    target: "notch"
    function toggle(): void { const w = root.primaryWindow(); if (w) w.toggleExpanded() }
    function open(): void { const w = root.primaryWindow(); if (w && !w.expanded) w.toggleExpanded() }
    function close(): void { const w = root.primaryWindow(); if (w && w.expanded) w.toggleExpanded() }
    // SUPER + scroll (hypr bindings.lua): "back" = older activities, "forward" = newer
    function browse(dir: string): void { const w = root.primaryWindow(); if (w) w.browse(dir) }
    // debug: fake a Bluetooth-connected flash (pct -1 = no battery info)
    function btflash(name: string, icon: string, pct: real): void { const w = root.primaryWindow(); if (w) w.briefs.fakeBt(name, icon, pct, false) }
    // debug: fake a Wi-Fi-connected flash
    function wififlash(ssid: string, signal: int): void { const w = root.primaryWindow(); if (w) w.briefs.fakeWifi(ssid, signal) }
    function btoff(name: string, icon: string): void { const w = root.primaryWindow(); if (w) w.briefs.fakeBt(name, icon, -1, true) }
    // Each activity has its own IPC target, activity.<id> (see its Data).
    // space-separated list of the fakes that are on (menu ✓ marks)
    function fakes(): string {
      const w = root.primaryWindow(); if (!w) return ""
      let on = []
      for (const m of w.activities) on = on.concat(m.fakes())
      return on.join(" ")
    }
  }
}
