import QtQuick 6.11
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import "../../../Island"
import "../../../core/brain/bus"
import "../../../core/brain/util"

// Picks one image inside the notch, for a waiting script (bin/morpher-menu-images:
// wallpapers, themes). Two looks:
//   wallpapers = WallpaperWheel, Left/Right turn it (it wraps)
//   themes (showLabels) = a 6-wide grid of boxes, each with a line in the
//     image's main color; typing filters by name, Up/Down move a row
// Enter or a click on the highlighted one picks it; Esc clears the filter,
// then cancels.
//
// The script's side: it passes a selectionFile and a doneFile. Picking writes
// the path into selectionFile, then creates doneFile; cancelling only creates
// doneFile. Every request gets its doneFile created exactly once, also when a
// newer request or another card replaces it, so no script waits forever.
// The images come as rows "path<TAB>thumbnail" (or are listed from imageDirs
// by list.sh); the same file name twice is shown once.
HostedCard {
  id: root
  property var shell: null
  property var manifest: null

  cardItem: card
  cardWidth: card.fullWidth
  cardHeight: card.fullHeight
  closeWhenReplaced: true
  // the notch waits until the images are in and laid out
  readonly property bool cardReady: root.loaded && root.settled && root.images.length > 0
  readonly property bool ready: root.opened && root.cardReady

  // ---- the request ----
  property string imageDirs: Quickshell.env("MORPHER_IMAGE_SELECTOR_DIRS") || Quickshell.env("MORPHER_IMAGE_SELECTOR_DIR")
                             || Quickshell.env("MORPHER_STOCK_BACKGROUNDS_DIR")
                             || Quickshell.env("HOME") + "/.local/state/morpher/current/theme/backgrounds"
  property string wanted: Quickshell.env("MORPHER_IMAGE_SELECTOR_SELECTED")   // highlighted at first
  property string selectionFile: ""
  property string doneFile: ""
  property bool waiting: false          // a script waits on doneFile
  property bool showLabels: false
  property bool filterable: false
  property int serial: 0                // bumps with every request; late answers of older ones are dropped
  property int pickSerial: 0

  // ---- the images ----
  property var images: []               // [{ filePath, fileName, thumbnailPath }]
  property string shownRows: ""         // rows behind `images`
  property bool loaded: false
  property bool settled: false
  property int selectedIndex: 0
  property string filterText: ""
  property var colors: ({})             // path -> "#rrggbb"
  onOpenedChanged: if (!root.opened) root.settled = false

  function yes(v) { return v === true || v === "true" }
  function baseName(path) { return String(path || "").split("/").pop().replace(/\.[^/.]+$/, "") }
  function labelForPath(path) {
    return root.baseName(path).replace(/[-_]+/g, " ").replace(/\b\w/g, c => c.toUpperCase())
  }
  function parseRows(rows) {
    const out = [], seen = {}
    for (const row of String(rows || "").split("\n")) {
      const [path, thumb] = row.split("\t")
      if (!path) continue
      const name = path.split("/").pop()
      if (seen[name]) continue
      seen[name] = true
      out.push({ filePath: path, fileName: name, thumbnailPath: thumb || path })
    }
    return out
  }
  function indexOfWanted(list) {
    const i = list.findIndex(img => img.filePath === root.wanted)
    return i < 0 ? 0 : i
  }

  // ---- filter + highlight ----
  function matches(i) {
    if (i < 0 || i >= root.images.length) return false
    const needle = root.filterText.toLowerCase()
    if (needle === "") return true
    const path = root.images[i].filePath
    return root.baseName(path).toLowerCase().indexOf(needle) >= 0 || root.labelForPath(path).toLowerCase().indexOf(needle) >= 0
  }
  readonly property var matchedIndices: {
    const out = []
    for (let i = 0; i < root.images.length; i++) if (root.matches(i)) out.push(i)
    return out
  }
  function currentPath() { return root.matches(root.selectedIndex) ? root.images[root.selectedIndex].filePath : "" }
  function currentLabel() {
    const p = root.currentPath()
    return p !== "" ? root.labelForPath(p) : (root.filterText !== "" ? "No matches" : "")
  }
  function select(i, force) {
    if (root.images.length === 0) return
    i = Math.max(0, Math.min(i, root.images.length - 1))
    if (!root.matches(i) || (i === root.selectedIndex && force !== true)) return
    root.selectedIndex = i
  }
  // next / previous match, wrapping round
  function selectAdjacent(dir) {
    const n = root.images.length
    for (let k = 1, i = root.selectedIndex; k <= n; k++) {
      i = (i + dir + n) % n
      if (root.matches(i)) { root.select(i); return }
    }
  }
  // a grid row up or down (stops at the ends)
  function moveBy(delta) {
    const list = root.matchedIndices
    if (list.length === 0) return
    const pos = Math.max(0, list.indexOf(root.selectedIndex))
    root.select(list[Math.max(0, Math.min(list.length - 1, pos + delta))])
  }
  function setFilter(text) {
    root.filterText = text
    if (!root.matches(root.selectedIndex)) {
      const first = root.matchedIndices.length > 0 ? root.matchedIndices[0] : -1
      if (first >= 0) root.selectedIndex = first
    }
  }

  // ---- answering the script ----
  function release(path) { if (path) Quickshell.execDetached(["sh", "-c", ': > "$1"', "sh", path]) }
  function endRequest() {
    root.waiting = false
    root.selectionFile = ""
    root.doneFile = ""
  }
  function applySelected() {
    const path = root.currentPath()
    if (!path || !root.selectionFile) { root.cancel(); return }
    pickProc.command = ["sh", "-c", 'printf "%s\\n" "$1" > "$2"; : > "$3"', "sh", path, root.selectionFile, root.doneFile]
    root.pickSerial = root.serial
    root.endRequest()
    pickProc.running = true
  }
  Process {
    id: pickProc
    onExited: if (root.pickSerial === root.serial) root.opened = false
  }
  function cancel() {
    if (root.waiting) root.release(root.doneFile)
    root.endRequest()
    root.opened = false
  }
  function close() { root.cancel() }
  function focusKeys() { if (root.ready) keys.forceActiveFocus() }

  // ---- called by the shell (image-selector IPC, summon) ----
  function open(payload) {
    let a = {}
    try { a = JSON.parse(payload || "{}") || {} } catch (e) { a = {} }
    root.start(String(a.imageDirs || root.imageDirs), String(a.imageRows || ""), String(a.selectedImage || root.wanted),
               String(a.selectionFile || ""), String(a.doneFile || ""), a.showLabels, a.filterable)
  }
  function closeSelector(otherDoneFile) {
    root.serial++
    if (root.waiting) root.release(root.doneFile)
    if (otherDoneFile && otherDoneFile !== root.doneFile) root.release(otherDoneFile)
    root.endRequest()
    root.filterText = ""
    root.opened = false
  }
  // theme hooks warm the rows up while nothing is shown
  function preloadRows(rows, selected, labels, filter) {
    if (root.opened || root.waiting) return
    root.serial++
    root.wanted = selected
    root.showLabels = root.yes(labels)
    root.filterable = root.yes(filter)
    root.filterText = ""
    root.settled = false
    if (rows && rows === root.shownRows && root.images.length > 0) {
      root.selectedIndex = root.indexOfWanted(root.images)
      root.loaded = true
    } else if (rows) root.useRows(rows, false)
  }
  // watchdog for bin/morpher-menu-images: shown | hidden | gone
  function requestState(doneF) {
    if (!root.waiting || !doneF || root.doneFile !== doneF) return "gone"
    return root.opened && MorpherBus.card === root ? "shown" : "hidden"
  }

  function start(dirs, rows, selected, selFile, doneF, labels, filter) {
    if (root.waiting && root.doneFile && root.doneFile !== doneF) root.release(root.doneFile)
    root.serial++
    root.imageDirs = dirs
    root.wanted = selected
    root.selectionFile = selFile
    root.doneFile = doneF
    root.waiting = doneF !== ""
    root.showLabels = root.yes(labels)
    root.filterable = root.yes(filter)
    root.filterText = ""
    root.settled = false

    if (rows && rows === root.shownRows && root.images.length > 0) {
      root.select(root.indexOfWanted(root.images), true)
      root.loaded = true
      root.show()
    } else if (rows) {
      root.images = []
      root.selectedIndex = 0
      root.loaded = true
      root.show()
      const s = root.serial
      Qt.callLater(() => { if (s === root.serial) root.useRows(rows, true) })
    } else {
      root.images = []
      root.selectedIndex = 0
      root.loaded = false
      root.opened = false
      root.list(root.serial, dirs)
    }
  }
  function useRows(rows, reveal) {
    const list = root.parseRows(rows)
    root.shownRows = rows
    root.selectedIndex = root.indexOfWanted(list)
    root.images = list
    root.loaded = true
    root.scanColors(rows)
    if (reveal) root.show()
  }
  // into the island; it grows once the layout has settled (next frame)
  function show() {
    root.opened = true
    MorpherBus.card = root
    const s = root.serial
    Qt.callLater(() => {
      if (s === root.serial && root.opened && root.loaded && root.images.length > 0) {
        root.settled = true
        root.focusKeys()
      }
    })
  }

  // no rows given: list.sh lists the folders (one listing at a time, the
  // newest request waits its turn)
  function list(s, dirs) {
    if (listProc.running) { listProc.nextSerial = s; listProc.nextDirs = dirs; return }
    listProc.forSerial = s
    listProc.nextSerial = 0
    listProc.command = [Quickshell.env("MORPHER_SHELL_ROOT") + "/modules/panels/image-picker/list.sh", dirs]
    listProc.running = true
  }
  Process {
    id: listProc
    property int forSerial: 0
    property int nextSerial: 0
    property string nextDirs: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (listProc.forSerial === root.serial) root.useRows(String(text || ""), true)
    }
    onExited: {
      const s = listProc.nextSerial
      listProc.forSerial = 0
      listProc.nextSerial = 0
      if (s > 0 && s === root.serial) root.list(s, listProc.nextDirs)
    }
  }

  // each image's main color (dominant.py, cached on disk; grey until known).
  // /usr/bin/python3: mise's python has no Pillow.
  function scanColors(rows) {
    if (!rows) return
    colorProc.running = false
    colorProc.command = ["/usr/bin/python3", Util.localPath(Qt.resolvedUrl("dominant.py")), rows]
    colorProc.running = true
  }
  Process {
    id: colorProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const map = {}
        for (const line of String(text || "").split("\n")) {
          const c = line.split("\t")
          if (c.length === 2) map[c[0]] = c[1]
        }
        root.colors = map
      }
    }
  }

  // ---- the card ----
  Item {
    id: card
    readonly property int pad: 14
    readonly property real fullWidth: root.showLabels ? 520 : 750
    readonly property real fullHeight: content.implicitHeight + pad * 2
    width: fullWidth
    height: fullHeight
    anchors.horizontalCenter: parent.horizontalCenter
    clip: true
    MouseArea { anchors.fill: parent }       // clicks inside don't close

    Item {
      id: keys
      anchors.fill: parent
      focus: true
      Keys.priority: Keys.BeforeItem
      Keys.onPressed: event => {
        const k = event.key
        const shift = event.modifiers & Qt.ShiftModifier
        event.accepted = true
        if (k === Qt.Key_Escape) { if (root.filterText) root.setFilter(""); else root.cancel() }
        else if (k === Qt.Key_Return || k === Qt.Key_Enter) root.applySelected()
        else if (k === Qt.Key_Backspace && root.filterText) root.setFilter(root.filterText.slice(0, -1))
        else if (k === Qt.Key_Left || k === Qt.Key_Backtab || (k === Qt.Key_Tab && shift)) root.selectAdjacent(-1)
        else if (k === Qt.Key_Right || k === Qt.Key_Tab) root.selectAdjacent(1)
        else if (k === Qt.Key_Up) { if (root.showLabels) root.moveBy(-grid.cols) }
        else if (k === Qt.Key_Down) { if (root.showLabels) root.moveBy(grid.cols) }
        else if (root.showLabels && event.text && event.text.length === 1 && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127
                 && (event.modifiers === Qt.NoModifier || event.modifiers === Qt.ShiftModifier))
          root.setFilter(root.filterText + event.text)
        else event.accepted = false
      }
    }

    Column {
      id: content
      x: card.pad
      y: card.pad
      width: card.fullWidth - card.pad * 2
      spacing: 10
      opacity: root.opened ? 1 : 0
      scale: root.opened ? 1 : IslandStyle.popFrom
      Behavior on opacity { IslandFade { shown: root.opened } }
      Behavior on scale { IslandPop {} }

      // wallpapers
      WallpaperWheel {
        visible: !root.showLabels
        width: parent.width
        picker: root
        active: root.ready
      }

      // themes: boxes with a glowing line in the image's color, 4 rows tall
      Flickable {
        id: grid
        visible: root.showLabels
        readonly property int cols: 6
        readonly property int boxH: 44
        readonly property int gap: 8
        readonly property int rows: Math.max(1, Math.ceil(root.matchedIndices.length / cols))
        width: parent.width
        height: Math.min(rows, 4) * boxH + (Math.min(rows, 4) - 1) * gap
        contentWidth: width
        contentHeight: rows * boxH + (rows - 1) * gap
        clip: true
        interactive: contentHeight > height
        boundsBehavior: Flickable.StopAtBounds
        Connections {
          target: root
          function onSelectedIndexChanged() {
            const pos = root.matchedIndices.indexOf(root.selectedIndex)
            if (pos < 0) return
            const top = Math.floor(pos / grid.cols) * (grid.boxH + grid.gap)
            if (top < grid.contentY) grid.contentY = top
            else if (top + grid.boxH > grid.contentY + grid.height) grid.contentY = top + grid.boxH - grid.height
          }
        }

        Flow {
          width: grid.width
          spacing: grid.gap
          Repeater {
            model: root.matchedIndices
            delegate: Rectangle {
              id: box
              required property int modelData
              readonly property bool picked: modelData === root.selectedIndex
              readonly property string path: root.images[modelData] ? root.images[modelData].filePath : ""
              readonly property color tone: root.colors[path] || "#555555"
              width: (grid.width - (grid.cols - 1) * grid.gap) / grid.cols
              height: grid.boxH
              radius: 9
              color: picked ? "#161616" : "#0d0d0d"
              border.width: picked ? 2 : 1
              border.color: picked ? "#ffffff" : "#222222"

              // a soft wide halo, plus a tight core that gives the brightness
              Glow {
                target: line
                anchors.fill: line
                color: box.tone
                strength: box.picked ? 0.75 : 0.55
              }
              MultiEffect {
                anchors.fill: line
                source: line
                shadowEnabled: true
                shadowColor: box.tone
                shadowBlur: 1.0
                blurMax: 6
                shadowHorizontalOffset: 0
                shadowVerticalOffset: 0
                shadowOpacity: box.picked ? 1 : 0.85
              }
              Rectangle {
                id: line
                anchors.centerIn: parent
                width: parent.width * 0.5
                height: 5
                radius: 2.5
                color: box.tone
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: box.picked ? root.applySelected() : root.select(box.modelData)
              }
            }
          }
        }
      }

      Rectangle {
        visible: root.showLabels
        width: parent.width
        height: 1
        color: "#333333"
      }

      // what was typed (left, while filtering) and the highlighted name (right)
      Item {
        visible: root.showLabels
        width: parent.width
        height: 20
        Text {
          id: typed
          visible: root.filterText.length > 0
          anchors { left: parent.left; verticalCenter: parent.verticalCenter }
          width: Math.min(implicitWidth, parent.width * 0.4)
          textFormat: Text.PlainText
          elide: Text.ElideLeft
          text: root.filterText
          color: IslandStyle.text
          opacity: 0.7
          font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal }
        }
        Text {
          anchors {
            left: typed.visible ? typed.right : parent.left
            leftMargin: typed.visible ? 12 : 0
            right: parent.right
            verticalCenter: parent.verticalCenter
          }
          horizontalAlignment: Text.AlignRight
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: root.currentLabel()
          color: IslandStyle.text
          font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: Font.DemiBold }
        }
      }
    }
  }
}
