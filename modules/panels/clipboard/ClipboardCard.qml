import QtQuick 6.11
import Quickshell
import "../../../core/brain/util"
import "../../../Island"

// Clipboard history inside the notch. Left: header + preview of the selected
// entry. Right: wheel of entries (newest first, the current clipboard lit).
// Typing filters. Enter pastes, Shift+Enter only copies, Alt+Enter opens it,
// Ctrl+Enter (or the tray icon over the preview) puts it on the drop shelf,
// Delete or a right click removes one, Shift+Delete asks to clear everything.
// Esc clears the filter, then closes. Up/Down, PageUp/PageDown (6), Home/End.
HostedCard {
  id: root
  property var shell: null
  property var manifest: null

  property string filter: ""
  property int selected: 0
  property bool cursorOn: false
  property bool asking: false           // "delete all?" box shown
  property var shown: []                // rows from ClipboardData.rows()
  property var wheelRows: []

  cardItem: card
  closeWhenReplaced: true
  readonly property real screenW: Quickshell.screens.length > 0 ? Quickshell.screens[0].width : 1200
  readonly property real screenH: Quickshell.screens.length > 0 ? Quickshell.screens[0].height : 700
  cardWidth: Math.min(layout.width + 28, root.screenW - 40)
  cardHeight: Math.min(layout.height + 28, root.screenH - 80)
  readonly property var current: root.selected >= 0 && root.selected < root.shown.length ? root.shown[root.selected] : null

  function open(payloadJson) {
    root.opened = true
    root.filter = ""
    root.selected = 0
    root.cursorOn = true
    root.rebuild()
    Qt.callLater(() => keys.forceActiveFocus())
  }
  function close() {
    root.stopAsking()
    root.opened = false
  }
  function toggle() {
    if (root.opened) root.close()
    else root.open("{}")
  }
  function focusKeys() { keys.forceActiveFocus() }

  function rebuild() {
    root.shown = history.rows(root.filter)
    root.selected = Math.max(0, Math.min(root.selected, root.shown.length - 1))
    root.wheelRows = root.shown.map(r => {
      const one = r.preview.replace(/\s+/g, " ").trim()
      return {
        title: one !== "" ? one : (r.kind === "image" ? "Image" : "—"),
        detail: r.kind === "image" ? "Image" : (r.kind === "file" ? "File" : r.full.length + " chars"),
        icon: r.kind === "image" ? "󰋩" : (r.kind === "file" ? "󰈔" : "󰅍"),
        lit: r.index === 0,
        section: root.filter !== "" ? "MATCHES" : "HISTORY"
      }
    })
  }
  function setFilter(text) {
    root.filter = text
    root.selected = 0
    root.cursorOn = true
    root.rebuild()
  }
  // the first move after the cursor was off lands on the first (or last) row
  function move(step) {
    if (root.shown.length === 0) return
    if (!root.cursorOn) {
      root.cursorOn = true
      root.selected = step < 0 ? root.shown.length - 1 : 0
    } else root.selected = Math.max(0, Math.min(root.shown.length - 1, root.selected + step))
  }
  function moveTo(i) {
    if (root.shown.length === 0) return
    root.cursorOn = true
    root.selected = Math.max(0, Math.min(i, root.shown.length - 1))
  }
  function remove(i) {
    if (i < 0 || i >= root.shown.length) return
    const n = root.shown.length
    if (n <= 1) { root.selected = 0; root.cursorOn = false }
    else if (root.selected >= n - 1) root.selected = n - 2
    history.removeAt(root.shown[i].index)
    root.rebuild()
  }
  function use(i, how) {
    if (i < 0 || i >= root.shown.length) return
    const row = root.shown[i]
    root.opened = false
    if (how === "copy") history.copy(row)
    else if (how === "open") history.openIt(row)
    else if (how === "shelf") history.toShelf(row)
    else history.paste(row)
  }

  function askClear() {
    if (history.entries.length === 0) return
    confirm.selected = 1
    root.asking = true
  }
  function stopAsking() {
    root.asking = false
    Qt.callLater(() => keys.forceActiveFocus())
  }
  function clearAll() {
    history.clear()
    root.selected = 0
    root.cursorOn = false
    root.stopAsking()
    root.rebuild()
  }

  ClipboardData {
    id: history
    onUpdated: if (root.opened) root.rebuild()
  }

  Item {
    id: card
    width: root.cardWidth
    height: root.cardHeight
    anchors.horizontalCenter: parent.horizontalCenter
    MouseArea { anchors.fill: parent }       // clicks inside don't close

    Item {
      id: keys
      anchors.fill: parent
      z: root.asking ? 20 : 0
      focus: true
      Keys.priority: Keys.BeforeItem
      Keys.onPressed: event => {
        if (root.asking) {
          if (confirm.handleKey(event)) event.accepted = true
          return
        }
        const shift = event.modifiers & Qt.ShiftModifier
        const alt = event.modifiers & Qt.AltModifier
        const ctrl = event.modifiers & Qt.ControlModifier
        const k = event.key
        event.accepted = true
        if (k === Qt.Key_Escape) {
          if (root.filter) root.setFilter("")
          else root.close()
        }
        else if (Util.editsFilter(event, root.filter)) root.setFilter(Util.editedFilter(event, root.filter))
        else if (k === Qt.Key_Delete) {
          if (shift) root.askClear()
          else root.remove(root.selected)
        }
        else if (k === Qt.Key_Up) root.move(-1)
        else if (k === Qt.Key_Down) root.move(1)
        else if (k === Qt.Key_PageUp) root.move(-6)
        else if (k === Qt.Key_PageDown) root.move(6)
        else if (k === Qt.Key_Home) root.moveTo(0)
        else if (k === Qt.Key_End) root.moveTo(root.shown.length - 1)
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
          if (!root.cursorOn) { if (root.shown.length > 0) root.cursorOn = true }
          else root.use(root.selected, ctrl ? "shelf" : alt ? "open" : (shift ? "copy" : "paste"))
        }
        else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127)
          root.setFilter(root.filter + event.text)
        else event.accepted = false
      }

      SubConfirm {
        id: confirm
        anchors.fill: parent
        z: 10
        opened: root.asking
        message: "Delete entire clipboard history?"
        confirmText: "Delete"
        onCanceled: root.stopAsking()
        onConfirmed: root.clearAll()
      }
    }

    Item {
      anchors.fill: parent
      clip: true
      Item {
        anchors.centerIn: parent
        width: layout.width
        height: layout.height
        opacity: root.opened ? 1 : 0
        scale: root.opened ? 1 : IslandStyle.popFrom
        Behavior on opacity { IslandFade { shown: root.opened } }
        Behavior on scale { IslandPop {} }

        SubLayout {
          id: layout
          leftNeed: 210
          rightNeed: wheel.blockW
          minHeight: 240

          SubHeader {
            width: parent.width
            icon: "󰅌"
            iconLit: history.entries.length > 0
            title: "Clipboard"
            phrase: root.filter !== "" ? "⌕ " + root.filter : history.entries.length + " entries"
          }
          // preview of the selected entry
          Item {
            width: parent.width
            height: 120
            clip: true
            Image {
              visible: !!root.current && root.current.image !== ""
              anchors.fill: parent
              source: root.current && root.current.image !== "" ? Util.fileUrl(root.current.image) : ""
              fillMode: Image.PreserveAspectFit
              asynchronous: true
              smooth: true
            }
            Text {
              visible: !!root.current && root.current.image === ""
              anchors.fill: parent
              textFormat: Text.PlainText
              text: root.current ? root.current.full : ""
              color: IslandStyle.textDetail
              font { family: IslandStyle.font; pixelSize: 11 }
              wrapMode: Text.WrapAnywhere
              elide: Text.ElideRight
              maximumLineCount: 8
              horizontalAlignment: Text.AlignHCenter
            }
            Text {
              id: toShelf
              visible: !!root.current
              anchors { top: parent.top; right: parent.right }
              textFormat: Text.PlainText
              text: "\u{f1296}"          // tray-full: onto the shelf
              color: toShelfMouse.containsMouse ? ThemeColors.notchAccent : IslandStyle.textDetail
              font { family: IslandStyle.iconFont; pixelSize: 15 }
              MouseArea {
                id: toShelfMouse
                anchors { fill: parent; margins: -6 }
                hoverEnabled: true
                onClicked: root.use(root.selected, "shelf")
              }
            }
          }

          rightContent: SubWheel {
            id: wheel
            anchors.fill: parent
            rows: root.wheelRows
            selectedIndex: root.selected
            focused: root.cursorOn
            emptyText: history.entries.length === 0 ? "Clipboard is empty" : "No matches for “" + root.filter + "”"
            onSelectRequested: i => root.moveTo(i)
            onActivated: i => { root.cursorOn = true; root.selected = i; root.use(i, "paste") }
            onSecondary: i => root.remove(i)
          }
        }
      }
    }
  }
}
