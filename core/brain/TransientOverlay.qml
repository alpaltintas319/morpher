import QtQuick 6.11
import Quickshell
import Quickshell.Wayland
import "../../Island"
import "../../modules/popups/notifications"
import "../../modules/popups/osd"

// Sibling window to NotchWindow, one per screen (made in Notch.qml's second
// Variants block), so the OSD and notification previews still show over a
// fullscreen window (a game). NotchWindow sits on WlrLayer.Top, which Hyprland
// hides behind fullscreen windows; this one is WlrLayer.Overlay from the start
// (a live layer change on a mapped surface doesn't take) and toggles `visible`
// per alert, so Hyprland gets a real unmap/remap.
// Click-through (`mask: Region {}`, no keyboard focus): it must never block
// the fullscreen window under it. It only draws; NotchWindow's own copies stay
// the clickable ones, and both coincide on screen when both are visible.
PanelWindow {
  id: overlayWindow

  required property var screen
  required property var notch

  // Looked up reactively, not passed in directly -- Notch.qml's two
  // per-screen Variants blocks (NotchWindow's and this one) both populate
  // from the same Quickshell.screens model with no guaranteed ordering
  // between the two blocks, so this window can exist for a tick before its
  // paired NotchWindow has registered itself. `notch.windows` is a plain
  // property Notch.qml reassigns (not mutates) on every register, so this
  // binding re-evaluates automatically the moment the match appears.
  readonly property var notchWindow: {
    for (const w of notch.windows) if (w.screen === overlayWindow.screen) return w
    return null
  }
  readonly property bool ready: !!overlayWindow.notchWindow

  readonly property bool active: overlayWindow.ready
    && (overlayWindow.notchWindow.osdOnTop || overlayWindow.notchWindow.previewOnTop)
  visible: overlayWindow.active

  // Fixed size = the notch window's; the island inside is glued to the
  // notch's own animated island size (no separate animation -> no drift).
  implicitWidth: !overlayWindow.ready ? 1 : overlayWindow.notchWindow.implicitWidth
  implicitHeight: !overlayWindow.ready ? 1 : overlayWindow.notchWindow.implicitHeight

  color: "transparent"
  surfaceFormat.opaque: false
  WlrLayershell.namespace: "morpher-bar-overlay"
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  exclusionMode: ExclusionMode.Ignore
  mask: Region {}

  anchors {
    top: overlayWindow.notch.position === "top"
    bottom: overlayWindow.notch.position === "bottom"
    left: overlayWindow.notch.position === "left"
    right: overlayWindow.notch.position === "right"
  }

  Item {
  id: island
  width: overlayWindow.ready ? overlayWindow.notchWindow.islandWidth : 1
  height: overlayWindow.ready ? overlayWindow.notchWindow.islandHeight : 1
  anchors.horizontalCenter: parent.horizontalCenter
  anchors.top: parent.top

  Island {
    anchors.fill: parent
  }

  // Only constructed once a paired NotchWindow exists, so OsdMorph/
  // NotificationPreview never bind their `panel` to null.
  Loader {
    anchors.fill: parent
    active: overlayWindow.ready
    sourceComponent: Item {
      anchors.fill: parent
      OsdMorph { panel: overlayWindow.notchWindow; shown: overlayWindow.notchWindow.osdOnTop }
      NotificationPreview { preview: overlayWindow.notchWindow.preview; shown: overlayWindow.notchWindow.previewOnTop }
    }
  }
  } // island
}
