import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../core/brain/util"

// Clipboard history, newest first, at most 300 entries, kept in
// ~/.local/state/morpher/clipboard-history.json. Two wl-paste watchers (text
// and PNG) hand every copy to capture.sh, which prints it as one JSON entry:
//   { "type": "text", "text": ... }  or  { "type": "image", "path", "mime", "capturedAt" }
// The paste scripts read entries back from the file by their position.
Item {
  id: root
  visible: false

  readonly property int keep: 300
  readonly property int listed: 50          // rows shown at once
  readonly property int scanned: 8192       // characters of one text searched + shown
  readonly property string file: Quickshell.env("HOME") + "/.local/state/morpher/clipboard-history.json"
  readonly property string capture: Quickshell.env("MORPHER_SHELL_ROOT") + "/modules/panels/clipboard/capture.sh"
  property var entries: []
  signal updated()

  // ---- entries ----
  function clean(v) {
    if (typeof v === "string") return v.trim() !== "" ? { type: "text", text: v } : null
    if (!v || typeof v !== "object") return null
    const type = String(v.type || v.kind || "")
    if (type === "text") {
      const text = String(v.text || "")
      return text.trim() !== "" ? { type: "text", text: text } : null
    }
    if (type === "image" && v.path) {
      const e = { type: "image", path: String(v.path), mime: String(v.mime || "image/png") }
      if (v.capturedAt !== undefined && v.capturedAt !== null) e.capturedAt = String(v.capturedAt)
      return e
    }
    return null
  }
  function keyOf(e) { return e.type === "image" ? "image:" + e.path : "text:" + e.text }

  function load(raw) {
    let list = []
    try { list = JSON.parse(String(raw || "[]")) } catch (err) { list = [] }
    root.entries = Array.isArray(list) ? list.map(root.clean).filter(e => e !== null) : []
    root.updated()
  }
  function save() { store.setText(JSON.stringify(root.entries.slice(0, root.keep), null, 2) + "\n") }
  function change(list) { root.entries = list; root.save(); root.updated() }

  function add(entry) {
    const e = root.clean(entry)
    if (!e) return
    const k = root.keyOf(e)
    root.change([e].concat(root.entries.filter(old => root.keyOf(old) !== k)).slice(0, root.keep))
  }
  function addLine(line) {
    const raw = String(line || "").trim()
    if (raw === "") return
    try { root.add(JSON.parse(raw)) } catch (err) {}
  }
  function removeAt(i) {
    if (i < 0 || i >= root.entries.length) return
    const list = root.entries.slice()
    list.splice(i, 1)
    root.change(list)
  }
  function clear() { root.change([]) }

  // ---- what the card shows ----
  // A copied file is text made of file:// lines; every such line is one path.
  function pathsIn(text) {
    const out = []
    for (const lineRaw of String(text).split(/\r?\n/)) {
      let s = lineRaw.trim()
      if (!s.startsWith("file://")) continue
      s = s.substring(7)
      if (s.startsWith("localhost/")) s = s.substring(9)
      if (!s.startsWith("/")) continue
      try { out.push(decodeURIComponent(s)) } catch (err) { out.push(s) }
    }
    return out
  }
  function baseName(path) { return path.split("/").pop() }
  function filesLabel(paths) {
    if (paths.length === 0) return ""
    return paths.length === 1 ? root.baseName(paths[0]) : paths.length + " files"
  }
  // long texts: only the start is searched and shown, cut at a line break so a
  // file:// line is never cut in half (pasting reads the whole entry again)
  function head(text) {
    if (text.length <= root.scanned) return text
    const cut = text.lastIndexOf("\n", root.scanned)
    return text.slice(0, cut > 0 ? cut : root.scanned)
  }

  // [{ kind: text|file|image, full, preview, image, path, mime, index }]
  function rows(query) {
    const needle = String(query || "").trim().toLowerCase()
    const out = []
    for (let i = 0; i < root.entries.length && out.length < root.listed; i++) {
      const e = root.entries[i]
      if (e.type === "image") {
        const stamp = e.capturedAt || ""
        if (needle && ("image screenshot " + e.mime + " " + stamp).toLowerCase().indexOf(needle) < 0) continue
        out.push({ kind: "image", full: "", image: e.path, path: e.path, mime: e.mime, index: i,
                   preview: stamp === "" ? "Image" : (e.mime === "image/png" ? "Screenshot" : "Image") + " from " + stamp })
        continue
      }
      const text = root.head(e.text)
      const paths = root.pathsIn(text)
      const files = root.filesLabel(paths)
      if (needle && (text + " " + files).toLowerCase().indexOf(needle) < 0) continue
      const one = paths.length === 1 ? paths[0] : ""
      out.push({ kind: paths.length > 0 ? "file" : "text",
                 full: paths.length > 0 ? paths.join("\n") : text,
                 preview: files !== "" ? files : text.replace(/\s+/g, " "),
                 image: /\.(png|jpe?g|webp|gif|bmp|tiff?)$/i.test(one) ? one : "",
                 path: one, mime: "text/plain", index: i })
    }
    return out
  }

  // ---- paste, copy, open (they close the card first) ----
  function paste(row) {
    if (row.kind === "image") Quickshell.execDetached([Util.localPath(Qt.resolvedUrl("morpher-clipboard-paste-file")), row.mime, row.path])
    else if (row.full) Quickshell.execDetached([Util.localPath(Qt.resolvedUrl("morpher-clipboard-paste-text")), "--shift-insert", "--history-index", String(row.index)])
  }
  function copy(row) {
    if (row.kind === "image") Quickshell.execDetached([Util.localPath(Qt.resolvedUrl("morpher-clipboard-paste-file")), "--copy-only", row.mime, row.path])
    else if (row.full) Quickshell.execDetached([Util.localPath(Qt.resolvedUrl("morpher-clipboard-paste-text")), "--copy-only", "--history-index", String(row.index)])
  }
  // onto the drop shelf: text (a link becomes a link), copied files, an image
  function toShelf(row) {
    const e = root.entries[row.index]
    if (!e) return
    if (row.kind === "image") Quickshell.execDetached(["morpher-shell", "-q", "activity.shelf", "keep", row.path])
    else if (row.kind === "file") Quickshell.execDetached(["morpher-shell", "-q", "activity.shelf", "files", row.full])
    else Quickshell.execDetached(["morpher-shell", "-q", "activity.shelf", "text", String(e.text)])
  }
  function openIt(row) { Quickshell.execDetached([Util.localPath(Qt.resolvedUrl("morpher-clipboard-open")), "--history-index", String(row.index)]) }

  FileView {
    id: store
    path: root.file
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.load(text())
    onLoadFailed: root.load("[]")
    onFileChanged: reload()
  }

  // ---- watchers ----
  // Old watchers from an earlier shell are killed first. setpriv --pdeathsig
  // makes the kernel stop ours when this shell exits, however it exits. A
  // watcher that dies is started again after a second, or copies would stop
  // being recorded without any sign.
  Component.onCompleted: sweep.running = true
  Process {
    id: sweep
    command: ["pkill", "-f", "wl-paste .*--watch .*/clipboard/capture\\.sh"]
    onExited: { now.running = true; textWatch.running = true; imageWatch.running = true }
  }
  Process {
    id: now
    command: [root.capture]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.addLine(text) }
  }
  Process {
    id: textWatch
    command: ["setpriv", "--pdeathsig", "TERM", "wl-paste", "--type", "text", "--watch", root.capture, "text"]
    onExited: revive.restart()
    stdout: SplitParser { onRead: data => root.addLine(data) }
  }
  Process {
    id: imageWatch
    command: ["setpriv", "--pdeathsig", "TERM", "wl-paste", "--type", "image/png", "--watch", root.capture, "image/png"]
    onExited: revive.restart()
    stdout: SplitParser { onRead: data => root.addLine(data) }
  }
  Timer {
    id: revive
    interval: 1000
    onTriggered: {
      if (!textWatch.running) textWatch.running = true
      if (!imageWatch.running) imageWatch.running = true
    }
  }
}
