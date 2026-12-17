import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../core/brain/util"
import "../../../Island"

// Emoji picker inside the notch: type to filter (by keyword), arrows and
// PageUp/PageDown move, Enter or a click types the emoji into the focused
// window (morpher-menu-emoji-insert). Esc clears the filter, then closes.
// Four rows of emojis tall.
HostedCard {
  id: root
  property var shell: null
  property var manifest: null

  property string filter: ""
  property int selected: 0
  property bool cursorOn: false
  property var all: []                 // [{ e: emoji, k: keywords }]

  cardItem: card
  closeWhenReplaced: true
  readonly property real screenW: Quickshell.screens.length > 0 ? Quickshell.screens[0].width : 1200
  readonly property real screenH: Quickshell.screens.length > 0 ? Quickshell.screens[0].height : 700
  readonly property int pad: IslandStyle.panelSpacing.panelPadding
  readonly property int gap: IslandStyle.panelSpacing.md
  readonly property int searchHeight: Math.max(IslandStyle.space(34), IslandStyle.panelText.title + IslandStyle.panelSpacing.controlPaddingY * 2)
  readonly property int cell: Math.max(IslandStyle.space(44), IslandStyle.panelText.display + IslandStyle.panelSpacing.md)
  readonly property int columns: Math.floor((root.cardWidth - root.pad * 2) / root.cell)
  readonly property int radius: 10
  cardWidth: Math.min(IslandStyle.space(440), root.screenW - 40)
  cardHeight: Math.min(root.pad * 2 + root.searchHeight + root.gap + root.cell * 4, root.screenH - 80)

  function open(payloadJson) {
    root.opened = true
    root.filter = ""
    root.selected = 0
    root.cursorOn = true
    root.rebuild()
    Qt.callLater(() => keys.forceActiveFocus())
  }
  function close() { root.opened = false }
  function focusKeys() { keys.forceActiveFocus() }
  function dismiss() {
    root.opened = false
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.manifest?.id || "morpher.emojis")
  }
  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function rebuild() {
    const needle = root.filter.trim().toLowerCase()
    shown.clear()
    for (const item of root.all) {
      if (!item || !item.e) continue
      if (needle && String(item.k || "").toLowerCase().indexOf(needle) < 0) continue
      shown.append({ emoji: item.e })
      if (shown.count >= 1000) break
    }
    root.selected = Math.max(0, Math.min(root.selected, shown.count - 1))
    root.cursorOn = shown.count > 0
    Qt.callLater(() => { if (shown.count > 0) grid.positionViewAtIndex(root.selected, GridView.Contain) })
  }
  function setFilter(text) {
    root.filter = text
    root.selected = 0
    root.cursorOn = true
    root.rebuild()
  }
  // step: ±1 = next/previous, ±columns = row, larger = page; the first move
  // after the cursor was off lands on the first (or last) emoji
  function move(step, wraps) {
    if (shown.count === 0) return
    if (!root.cursorOn) {
      root.cursorOn = true
      root.selected = step < 0 ? shown.count - 1 : 0
    } else if (wraps) {
      root.selected = (root.selected + step + shown.count) % shown.count
    } else {
      root.selected = Math.max(0, Math.min(shown.count - 1, root.selected + step))
    }
    grid.positionViewAtIndex(root.selected, GridView.Contain)
  }
  function pick(index) {
    if (index < 0 || index >= shown.count) return
    const emoji = shown.get(index).emoji
    if (!emoji) return
    root.dismiss()
    Quickshell.execDetached([Util.localPath(Qt.resolvedUrl("morpher-menu-emoji-insert")), emoji])
  }

  ListModel { id: shown }
  FileView {
    path: Quickshell.env("MORPHER_SHELL_ROOT") + "/modules/panels/emojis/emojis.json"
    onLoaded: {
      try {
        const data = JSON.parse(String(text() || ""))
        root.all = Array.isArray(data) ? data : []
      } catch (e) { root.all = [] }
      if (root.opened) root.rebuild()
    }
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
      focus: true
      Keys.priority: Keys.BeforeItem
      Keys.onPressed: event => {
        const rows = Math.max(1, Math.floor(grid.height / root.cell))
        event.accepted = true
        if (event.key === Qt.Key_Escape) {
          if (root.filter) root.setFilter("")
          else root.dismiss()
        }
        else if (Util.editsFilter(event, root.filter)) root.setFilter(Util.editedFilter(event, root.filter))
        else if (event.key === Qt.Key_Left) root.move(-1, true)
        else if (event.key === Qt.Key_Right) root.move(1, true)
        else if (event.key === Qt.Key_Up) root.move(-root.columns, false)
        else if (event.key === Qt.Key_Down) root.move(root.columns, false)
        else if (event.key === Qt.Key_PageUp) root.move(-root.columns * rows, false)
        else if (event.key === Qt.Key_PageDown) root.move(root.columns * rows, false)
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          if (root.cursorOn) root.pick(root.selected)
          else if (shown.count > 0) root.cursorOn = true
        }
        else if (event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127)
          root.setFilter(root.filter + event.text)
        else event.accepted = false
      }
    }

    Column {
      anchors.fill: parent
      anchors.margins: root.pad
      spacing: root.gap
      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1 : IslandStyle.popFrom
      Behavior on opacity { IslandFade { shown: root.opened } }
      Behavior on scale { IslandPop {} }

      Item {
        width: parent.width
        height: root.searchHeight
        Text {
          anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: root.filter || "Search emojis…"
          color: IslandStyle.text
          opacity: root.filter ? 1 : 0.58
          font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.heading }
        }
      }

      Item {
        width: parent.width
        height: parent.height - root.searchHeight - root.gap

        GridView {
          id: grid
          anchors.fill: parent
          model: shown
          clip: true
          cellWidth: root.cell
          cellHeight: root.cell
          boundsBehavior: Flickable.StopAtBounds
          delegate: Rectangle {
            required property int index
            required property string emoji
            width: root.cell
            height: root.cell
            radius: root.radius
            color: root.cursorOn && index === root.selected ? IslandStyle.text : "transparent"
            Text {
              anchors.centerIn: parent
              horizontalAlignment: Text.AlignHCenter
              verticalAlignment: Text.AlignVCenter
              textFormat: Text.PlainText
              text: parent.emoji
              font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.display }
            }
            MouseArea {
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onContainsMouseChanged: if (containsMouse) { root.cursorOn = true; root.selected = index }
              onClicked: { root.cursorOn = true; root.selected = index; root.pick(index) }
            }
          }
        }

        Column {
          anchors.centerIn: parent
          spacing: IslandStyle.space(8)
          visible: shown.count === 0
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: "󰈉"
            color: IslandStyle.text
            opacity: 0.8
            font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.displayLarge }
          }
          Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            text: "No matches for “" + root.filter + "”"
            color: IslandStyle.text
            opacity: 0.7
            font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.title }
          }
        }
      }
    }
  }
}
