import QtQuick 6.11
import Quickshell
import Quickshell.Services.SystemTray
import "../../../Island"

// In-panel tray context menu — the notch grows to show this (right-click a
// tray icon in the control center's icon wheel). No icons: app / submenu
// name as a small caps label on top, the entries on a plain SubWheel (separators skipped; "›" = submenu, "✓" = checked,
// disabled = faint). Keys: Up/Down turn, Enter/Right = activate or open the
// submenu, Left/Backspace = back. Width/height follow the content.
// Two QsMenuOpeners are still needed to drill into a real submenu without the
// DBusMenu tree being torn down mid-open (see the second opener's comment).
Item {
  id: root
  required property var panel
  readonly property bool open: root.panel.trayMenuOpen
  readonly property real labelH: 14
  readonly property real wheelH: root.entries.length <= 1 ? 26 : 76
  readonly property real contentHeight: root.labelH + root.wheelH
  // island width wanted (content + margins), read by NotchWindow
  readonly property real wantedWidth: Math.round(Math.max(170, Math.min(420, Math.max(wheel.blockW, titleMetrics.advanceWidth) + 44)))   // 44 = 2 × (ear 12 + margin 8) + 4 slack (title elided at exact fit)

  property int selectedIndex: 0
  Connections {
    target: root.panel
    function onTrayMenuStackChanged() { root.selectedIndex = 0 }
  }

  QsMenuOpener {
    id: trayMenuOpener
    menu: root.panel.trayMenuStack.length > 0 ? root.panel.trayMenuStack[root.panel.trayMenuStack.length - 1] : null
  }
  // Keeps the underlying DBusMenu tree alive for as long as the tray menu is
  // open at any depth — required for drilling into a real submenu (one with
  // actual children) to work. A second, otherwise-unused opener anchored to
  // the root (index 0, never changes while drilling in/back) keeps that
  // refcount above 0 so the display-facing opener above can switch freely
  // between levels of the same tree without destroying it.
  QsMenuOpener {
    menu: root.panel.trayMenuStack.length > 0 ? root.panel.trayMenuStack[0] : null
  }

  // selectable entries only (separators dropped)
  readonly property var entries: {
    const all = trayMenuOpener.children ? trayMenuOpener.children.values : []
    const out = []
    for (let i = 0; i < all.length; i++) if (all[i] && !all[i].isSeparator) out.push(all[i])
    return out
  }
  onEntriesChanged: if (root.selectedIndex >= root.entries.length) root.selectedIndex = Math.max(0, root.entries.length - 1)
  readonly property var rows: root.entries.map(e => ({
    title: (e.checkState === Qt.Checked ? "✓ " : "") + String(e.text || "").replace(/_/g, ""),
    detail: !e.enabled ? "Unavailable" : "",
    lock: e.hasChildren ? "›" : "",
    disabled: !e.enabled
  }))
  readonly property string title: root.panel.trayMenuStack.length > 1
    ? String(root.panel.trayMenuStack[root.panel.trayMenuStack.length - 1].text || "").replace(/_/g, "")
    : root.panel.trayMenuAppTitle

  function activate(i) {
    const e = root.entries[i]
    if (!e) return
    if (e.hasChildren) root.panel.trayMenuDrillIn(e)
    else if (e.enabled) { e.triggered(); root.panel.closeTrayMenu() }
  }
  function handleKey(event) {
    const n = root.entries.length
    switch (event.key) {
      case Qt.Key_Down: if (n > 0) root.selectedIndex = Math.min(n - 1, root.selectedIndex + 1); return true
      case Qt.Key_Up: root.selectedIndex = Math.max(0, root.selectedIndex - 1); return true
      case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Right: case Qt.Key_Space:
        root.activate(root.selectedIndex); return true
      case Qt.Key_Left: case Qt.Key_Backspace:
        if (root.panel.trayMenuStack.length > 1) root.panel.trayMenuBack()
        return true
      default: return false
    }
  }

  TextMetrics { id: titleMetrics; font.family: IslandStyle.font; font.pixelSize: 9; font.bold: true; font.letterSpacing: 1; text: root.title.toUpperCase() }

  Item {
    anchors.fill: parent
    // body spans 12..W-12 (concave ears), like the other cards: insetting only
    // the margin lets the wheel's black fade strips spill into the ears
    anchors.topMargin: root.panel.trayMenuMargin
    anchors.bottomMargin: root.panel.trayMenuMargin
    anchors.leftMargin: 12 + root.panel.trayMenuMargin
    anchors.rightMargin: 12 + root.panel.trayMenuMargin
    visible: opacity > 0
    opacity: root.open ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: root.open ? 220 : 90; easing.type: Easing.OutCubic } }

    Text {
      id: label
      width: parent.width
      height: root.labelH
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: (root.panel.trayMenuStack.length > 1 ? "‹  " : "") + root.title.toUpperCase()
      color: IslandStyle.textFaint
      font.family: IslandStyle.font
      font.pixelSize: 9
      font.bold: true
      font.letterSpacing: 1
      elide: Text.ElideRight
      MouseArea {
        anchors.fill: parent
        enabled: root.panel.trayMenuStack.length > 1
        cursorShape: Qt.PointingHandCursor
        onClicked: root.panel.trayMenuBack()
      }
    }
    SubWheel {
      id: wheel
      anchors.top: label.bottom
      width: parent.width
      height: root.wheelH
      plain: true
      rows: root.rows
      selectedIndex: root.selectedIndex
      focused: true
      emptyText: "Empty menu"
      onSelectRequested: (i) => root.selectedIndex = i
      onActivated: (i) => { root.selectedIndex = i; root.activate(i) }
    }
  }
}
