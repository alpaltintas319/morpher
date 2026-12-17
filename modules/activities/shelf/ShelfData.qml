import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../Island"
import "../../../core/brain/bus"
import "../../../core/brain/util"

// The drop shelf keeps file PATHS, never copies: the files stay where they
// are, and taking one off the shelf never touches it. It also keeps links and
// text (no file), and images dragged out of a web page (a file in a RAM
// folder, deleted when its chip leaves). The list is shared by every screen
// (MorpherBus) and saved, so it survives a restart.
ActivityData {
  id: root
  activityId: "shelf"
  viewKey: "shelf"
  activityView: Qt.resolvedUrl("ShelfActivity.qml")
  cardView: Qt.resolvedUrl("ShelfCard.qml")
  layerView: Qt.resolvedUrl("ShelfDrop.qml")
  systemCard: true
  shutCardOnEnd: false
  readonly property var phone: root.module("phone")
  readonly property bool phoneConnected: !!root.phone && root.phone.connected   // the phone, or the test phone
  readonly property string phoneId: !!root.phone && root.phone.reachable ? root.phone.deviceId : ""   // empty for the test phone

  readonly property var files: MorpherBus.shelf       // [{ kind, path, name, title, dir, gone, until }]
  // kind "file": path = the file; "link": path = the url; "text": path = the text
  readonly property int count: root.files.length
  readonly property bool active: root.count > 0

  // what the pointer is doing
  property bool dropping: false         // files from another app hover over the island
  property bool draggingOut: false      // one of our chips is being dragged away
  property bool hovered: false          // the pointer is on the card

  // ---- paths and urls ----
  function isFile(url) { return String(url).startsWith("file://") }
  function pathOf(url) {
    const path = String(url).replace(/^file:\/\/[^\/]*/, "")
    try { return decodeURIComponent(path) } catch (e) { return path }
  }
  function urlOf(path) { return "file://" + path.split("/").map(encodeURIComponent).join("/") }

  // links, text, web images and clipboard images leave by themselves after
  // this many minutes (0 = they stay until taken off, like files)
  readonly property int keepMinutes: 10
  function keepUntil() { return root.keepMinutes > 0 ? Date.now() + root.keepMinutes * 60000 : 0 }
  // web images live here (RAM, gone on reboot); deleted when their chip leaves
  readonly property string tempDir: Quickshell.env("XDG_RUNTIME_DIR") + "/morpher-shelf"
  readonly property string clipboardImages: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/morpher/clipboard-images/"
  // a real file of the user's: these get the trash button
  function own(f) { return f.kind === "file" && !f.gone && !f.path.startsWith(root.tempDir + "/") && !f.path.startsWith(root.clipboardImages) }

  // ---- the list ----
  function replace(list) {
    const dropped = root.files.filter(f => f.path.startsWith(root.tempDir + "/") && !list.some(g => g.path === f.path)).map(f => f.path)
    if (dropped.length > 0) Quickshell.execDetached(["rm", "-f", "--"].concat(dropped))
    MorpherBus.shelf = list
    if (root.selected.length > 0) root.selected = root.selected.filter(path => list.some(f => f.path === path))
    root.save()
  }

  // ---- selection (a click on a chip's badge): drag, remove, trash or send
  // several at once. Not saved; cleared when the card closes.
  property var selected: []             // paths
  function toggleSelect(path) {
    root.selected = root.selected.includes(path) ? root.selected.filter(p => p !== path) : root.selected.concat([path])
  }
  function unselect() { root.selected = [] }
  readonly property var picked: root.files.filter(f => root.selected.includes(f.path))
  readonly property int ownPicked: root.picked.filter(f => root.own(f)).length
  function removeSelected() { const out = root.selected; root.replace(root.files.filter(f => !out.includes(f.path))) }
  function trashSelected() { for (const f of root.picked) if (root.own(f)) root.trash(f.path) }
  // gives how many were new
  // until: when the file leaves the shelf by itself (ms), 0 = stays
  function add(paths, until) {
    const list = root.files.slice()
    let added = 0
    for (let path of paths) {
      if (path.length > 1) path = path.replace(/\/+$/, "")
      if (!path.startsWith("/") || list.some(f => f.path === path)) continue
      list.push({ kind: "file", path: path, name: path.substring(path.lastIndexOf("/") + 1) || path, title: "", dir: false, gone: false, until: until || 0 })
      added++
    }
    if (added > 0) { root.replace(list); root.check() }
    return added
  }
  function remove(path) { root.replace(root.files.filter(f => f.path !== path)) }
  function clear() { root.replace([]) }
  // gio, not xdg-open: xdg-open (generic DE) runs a Terminal=true app like nvim
  // without a terminal; gio starts it through xdg-terminal-exec
  function open(path) { Quickshell.execDetached(["gio", "open", path]) }

  // ---- links and text
  function addEntry(kind, key, name, title, until) {
    if (key === "" || root.files.some(f => f.path === key)) return 0
    root.replace(root.files.concat([{ kind: kind, path: key, name: name, title: title, dir: false, gone: false, until: until }]))
    return 1
  }
  function addLink(url, title, until) {
    title = String(title || "").replace(/\s+/g, " ").trim()
    if (title.length < 3 || /^[\d:.\s]+$/.test(title) || title === url) title = ""   // a video's "18:56" is no title
    const short = url.replace(/^https?:\/\/(www\.)?/, "").replace(/\/$/, "")
    return root.addEntry("link", url, title || short, title, until === undefined ? root.keepUntil() : until)
  }
  function addText(text, until) {
    const one = String(text).trim()
    if (one === "") return 0
    if (/^https?:\/\/\S+$/.test(one)) return root.addLink(one, "", until)
    const flat = one.replace(/\s+/g, " ")
    return root.addEntry("text", String(text), flat.length > 30 ? flat.substring(0, 30) + "…" : flat, "", until === undefined ? root.keepUntil() : until)
  }
  // a file that isn't the user's own (a clipboard image): leaves like links do
  function keep(path) { const n = root.add([path], root.keepUntil()); if (n > 0) root.comeBack(); return n }
  function copyText(text) { Quickshell.execDetached(["wl-copy", "--", text]); root.say("Copied") }
  // click on a chip
  function use(f) {
    if (f.kind === "text") root.copyText(f.path)
    else root.open(f.path)
  }

  // ---- obsidian://open?vault=V&file=F (any drag out of Obsidian) → the real file
  property var vaults: ({})           // vault name → folder
  FileView {
    path: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/obsidian/obsidian.json"
    printErrors: false
    watchChanges: true
    onFileChanged: reload()
    onLoaded: {
      try {
        const known = {}
        const all = JSON.parse(text()).vaults || {}
        for (const id in all) {
          const folder = String(all[id].path || "")
          if (folder !== "") { known[folder.substring(folder.lastIndexOf("/") + 1)] = folder; known[id] = folder }
        }
        root.vaults = known
      } catch (e) { console.log("[morpher.notch] shelf: obsidian.json: " + e) }
    }
  }
  function obsidianPath(url) {
    const query = String(url).replace(/^obsidian:\/\/open\?/, "")
    if (query === String(url)) return ""
    const args = {}
    for (const part of query.split("&")) {
      const eq = part.indexOf("=")
      if (eq < 0) continue
      try { args[part.substring(0, eq)] = decodeURIComponent(part.substring(eq + 1)) } catch (e) {}
    }
    if (args.path) return args.path
    const folder = root.vaults[args.vault]
    if (!folder || !args.file) return ""
    // a note comes without ".md"; attachments keep their extension
    const last = args.file.substring(args.file.lastIndexOf("/") + 1)
    return folder + "/" + args.file + (/\.[A-Za-z][A-Za-z0-9]{0,4}$/.test(last) ? "" : ".md")
  }

  // ---- an image dragged out of a web page: written to the RAM folder first
  Component {
    id: imageFile
    FileView { printErrors: false; blockLoading: true; preload: false }
  }
  function addImage(bytes, name) {
    const base = String(name || "image").replace(/[\/\x00]/g, "_").replace(/\.[A-Za-z0-9]{1,5}$/, "") || "image"
    const path = root.tempDir + "/" + Date.now() + "-" + base + ".png"
    Quickshell.execDetached(["mkdir", "-p", root.tempDir])
    Qt.callLater(() => {
      const file = imageFile.createObject(root, { path: path })
      file.saved.connect(() => { file.destroy(); if (root.keep(path) > 0) root.say("Image") })
      file.saveFailed.connect(error => { console.log("[morpher.notch] shelf: image not saved " + error); file.destroy() })
      file.setData(bytes)
    })
  }

  // a word in the strip for a moment: "Received", "Screenshot"
  property string flash: ""
  Timer { id: flashOver; interval: 4000; onTriggered: root.flash = "" }
  function say(word) { root.flash = word; flashOver.restart() }

  // a file sent from the phone: onto the shelf, and "Received" for a moment
  function receive(url) {
    if (!root.isFile(url)) return false       // a shared link: KDE Connect opens it itself
    const added = root.add([root.pathOf(url)])
    console.log("[morpher.notch] shelf: received from phone, new " + added)
    root.say("Received")
    return true
  }

  // a screenshot (morpher-capture-screenshot): on the shelf for 10 minutes
  // from the moment it was taken; using it doesn't keep it longer
  readonly property int shotMinutes: 10
  function shot(path) {
    if (root.add([path], Date.now() + root.shotMinutes * 60000) === 0) return
    root.say("Screenshot")
    root.comeBack()
  }
  function expire() {
    const now = Date.now()
    if (root.files.some(f => f.until > 0 && f.until <= now)) root.replace(root.files.filter(f => !(f.until > 0 && f.until <= now)))
  }
  Timer {
    interval: 5000
    repeat: true
    running: root.files.some(f => f.until > 0)
    onTriggered: root.expire()
  }

  // ---- "Trash": the real file goes to the desktop trash (gio trash), so it
  // can still be brought back from there; then it leaves the shelf
  property var trashQueue: []
  function trash(path) {
    if (!root.trashQueue.includes(path)) root.trashQueue = root.trashQueue.concat([path])
    if (!trasher.running) root.trashNext()
  }
  function trashNext() {
    if (root.trashQueue.length === 0) return
    trasher.asked = root.trashQueue
    root.trashQueue = []
    trasher.command = ["bash", "-c", 'for f; do gio trash -- "$f" && echo "$f"; done', "shelf-trash"].concat(trasher.asked)
    trasher.running = true
  }
  Process {
    id: trasher
    property var asked: []
    stdout: StdioCollector {
      onStreamFinished: {
        const done = this.text.split("\n").filter(line => line !== "")
        console.log("[morpher.notch] shelf: trashed " + done.length + " of " + trasher.asked.length)
        if (done.length > 0) root.replace(root.files.filter(f => !done.includes(f.path)))
        if (done.length < trasher.asked.length) { root.say("Not trashed"); root.check() }
      }
    }
    onExited: Qt.callLater(root.trashNext)
  }

  // ---- show in the file manager, with the file selected. Deleting happens
  // there; a file shown this way and then deleted or moved leaves the shelf.
  property var shownInManager: []
  function reveal(path) {
    if (!root.shownInManager.includes(path)) root.shownInManager = root.shownInManager.concat([path])
    lookAgain.ticks = 0
    lookAgain.restart()
    Quickshell.execDetached(["bash", "-c",
      'gdbus call --session --dest org.freedesktop.FileManager1 --object-path /org/freedesktop/FileManager1 --method org.freedesktop.FileManager1.ShowItems "[\\"$1\\"]" "" >/dev/null 2>&1 || xdg-open "$(dirname "$2")"',
      "shelf-reveal", root.urlOf(path), path])
  }
  Timer {                                // every 3 s, for 3 minutes
    id: lookAgain
    property int ticks: 0
    interval: 3000
    repeat: true
    onTriggered: { root.check(); if (++lookAgain.ticks >= 60 || root.count === 0) lookAgain.stop() }
  }

  // ---- which paths are folders, which are gone (on add, and when the card opens)
  function check() {
    if (!root.files.some(f => f.kind === "file")) return
    if (checker.running) { checker.again = true; return }
    checker.asked = root.files.filter(f => f.kind === "file").map(f => f.path)
    checker.command = ["bash", "-c", 'for f; do if [ -d "$f" ]; then echo d; elif [ -e "$f" ]; then echo f; else echo x; fi; done', "shelf"].concat(checker.asked)
    checker.running = true
  }
  Process {
    id: checker
    property var asked: []
    property bool again: false
    stdout: StdioCollector {
      onStreamFinished: {
        const kinds = this.text.trim().split("\n")
        const list = root.files.map(f => {
          const i = checker.asked.indexOf(f.path)
          return i < 0 ? f : Object.assign({}, f, { dir: kinds[i] === "d", gone: kinds[i] === "x" })
        })
        // gone: shown in the file manager and deleted there, or a web image whose RAM folder is gone
        const kept = list.filter(f => !(f.gone && (root.shownInManager.includes(f.path) || f.path.startsWith(root.tempDir + "/"))))
        root.shownInManager = root.shownInManager.filter(path => kept.some(f => f.path === path))
        if (kept.length < list.length) root.replace(kept)
        // only on a change: a new list rebuilds the chips, which would cut off a drag
        else if (JSON.stringify(list) !== JSON.stringify(root.files)) MorpherBus.shelf = list
      }
    }
    onExited: if (checker.again) { checker.again = false; Qt.callLater(root.check) }
  }

  // ---- "Add files": the desktop file chooser
  function pick() { if (!picker.running) picker.running = true }
  Process {
    id: picker
    command: ["morpher-file-select", "--title", "Add to shelf", "--multiple"]
    stdout: StdioCollector { onStreamFinished: root.add(this.text.split("\n").filter(line => line !== "")) }
  }

  // ---- "Send to phone" over KDE Connect. Only single files that still exist;
  // "sent" means KDE Connect took them, it can't tell when they arrive.
  readonly property var sendable: (root.selected.length > 0 ? root.picked : root.files).filter(f => f.kind === "file" && !f.dir && !f.gone).map(f => f.path)
  property string sendState: ""        // "", "sending", "sent", "failed"
  property int sentCount: 0
  function sendToPhone() {
    if (root.sendState === "sending" || root.sendable.length === 0 || !root.phoneConnected) return
    sendStateOver.stop()
    root.sentCount = 0
    if (root.phoneId === "") { root.sendState = "failed"; sendStateOver.restart(); return }   // test phone
    root.sendState = "sending"
    sender.command = ["bash", "-c", 'id=$1; shift; n=0; for f; do timeout 15 kdeconnect-cli -d "$id" --share "$f" >/dev/null 2>&1 && n=$((n+1)); done; echo "$n $#"',
      "shelf-send", root.phoneId].concat(root.sendable)
    sender.running = true
  }
  Process {
    id: sender
    stdout: StdioCollector {
      onStreamFinished: {
        const [sent, asked] = this.text.trim().split(" ").map(x => parseInt(x) || 0)
        root.sentCount = sent
        root.sendState = sent > 0 && sent === asked ? "sent" : "failed"
        console.log("[morpher.notch] shelf: sent to phone " + this.text.trim())
        sendStateOver.restart()
      }
    }
  }
  Timer { id: sendStateOver; interval: 3000; onTriggered: root.sendState = "" }

  // ---- saved as a list of paths; a file that leaves by itself as { path, until }
  // a moment later, so a change right after loading isn't lost in the load
  function save() { saveSoon.restart() }
  Timer {
    id: saveSoon
    interval: 300
    onTriggered: store.setText(JSON.stringify(root.files.map(f =>
      f.kind === "file" && !(f.until > 0) ? f.path : { kind: f.kind, path: f.path, title: f.title || undefined, until: f.until || undefined }), null, 1) + "\n")
  }
  FileView {
    id: store
    path: Quickshell.env("HOME") + "/.local/state/morpher/shelf.json"
    printErrors: false
    onLoaded: {
      if (MorpherBus.shelfLoaded) return          // another screen loaded it
      MorpherBus.shelfLoaded = true
      try {
        const saved = JSON.parse(text())
        if (!Array.isArray(saved)) return
        const now = Date.now()
        root.add(saved.filter(item => typeof item === "string"))
        for (const item of saved) {
          if (!item || typeof item.path !== "string") continue
          const until = item.until || 0
          if (until > 0 && until <= now) continue
          if (item.kind === "link") root.addLink(item.path, item.title, until)
          else if (item.kind === "text") root.addText(item.path, until)
          else root.add([item.path], until)
        }
        // web images that are no longer on the shelf
        const keepPaths = root.files.map(f => f.path)
        Quickshell.execDetached(["bash", "-c", 'dir=$1; shift; for f in "$dir"/*; do [ -f "$f" ] || continue; keep=0; for k; do [ "$f" = "$k" ] && keep=1; done; [ $keep = 0 ] && rm -f -- "$f"; done', "shelf-tidy", root.tempDir].concat(keepPaths))
      } catch (e) { console.log("[morpher.notch] shelf.json: " + e) }
    }
    onLoadFailed: MorpherBus.shelfLoaded = true    // first run: no file yet
  }

  // ---- in the island. Files dragged over it open the card (ShelfDrop); a
  // card opened that way closes itself again once the pointer is gone.
  property bool byDrag: false           // opened by a drag, not by the user
  function show(drag) {
    if (root.cardOpen) return
    root.panel.takeIsland()
    root.byDrag = drag
    root.panel.openCard = root.activityId
  }
  function mayClose(ms) {
    if (!root.cardOpen || !root.byDrag) return
    autoClose.interval = ms
    autoClose.restart()
  }
  function stopClosing() { autoClose.stop() }
  Timer {
    id: autoClose
    onTriggered: if (!root.dropping && !root.draggingOut && !root.hovered) root.shutCard()
  }
  onCardOpenChanged: { if (root.cardOpen) root.check(); else { autoClose.stop(); root.hovered = false; root.unselect() } }
  onHoveredChanged: if (root.hovered) autoClose.stop(); else root.mayClose(1200)
  onDraggingOutChanged: if (!root.draggingOut) root.mayClose(1200)
  // a file from the phone: onto the shelf, always in view on the right
  function take(url) { if (root.receive(url)) root.comeBack() }
  function stripClick() { root.show(false); return true }
  function cardMade(card) { card.done.connect(() => root.panel.closeSysCards()) }
  Command {
    target: "activity.shelf"
    enabled: !!root.panel && root.panel.isCardHost
    function toggle(): void { if (root.cardOpen) root.panel.closeSysCards(); else root.show(false) }
    function add(path: string): void { root.add([path]) }
    function send(): void { root.sendToPhone() }
    function reveal(path: string): void { root.reveal(path) }
    function shot(path: string): void { root.shot(path) }
    function select(path: string): void { root.toggleSelect(path) }
    function trash(path: string): void { root.trash(path) }
    function text(text: string): void { if (root.addText(text) > 0) { root.say("On shelf"); root.comeBack() } }
    function keep(path: string): void { if (root.keep(path) > 0) root.say("On shelf") }
    function files(lines: string): void { if (root.add(lines.split("\n").filter(line => line !== "")) > 0) { root.say("On shelf"); root.comeBack() } }
    function clear(): void { root.clear() }
  }
}
