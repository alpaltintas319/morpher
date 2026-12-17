import QtQuick 6.11

// Receives whatever is dragged onto the island from another app, in every
// island state except an alert (a ringing call): files; notes and
// attachments out of Obsidian (obsidian:// → the real file); an image out of
// a web page; a link; text. Always answers "copy", so the source app never
// deletes anything. Our own chips being dragged out are ignored.
DropArea {
  id: root
  required property var panel
  required property ShelfData shelf

  anchors.fill: parent
  enabled: !root.panel.showingAlert

  readonly property var imageTypes: ["image/png", "image/jpeg", "image/webp", "image/gif"]
  function wide(text) { return String(text || "").replace(/\u0000/g, "") }      // Firefox's UTF-16 strings
  function data(drop, format) { return drop.formats.includes(format) ? String(drop.getDataAsString(format)) : "" }

  onEntered: (drag) => {
    const usable = drag.hasUrls || drag.hasText || drag.formats.some(f => root.imageTypes.includes(f))
    if (root.shelf.draggingOut || !usable) { drag.accepted = false; return }
    drag.accept(Qt.CopyAction)
    root.shelf.stopClosing()
    root.shelf.dropping = true
    root.shelf.show(true)
  }
  onExited: { root.shelf.dropping = false; root.shelf.mayClose(500) }
  onDropped: (drop) => {
    root.shelf.dropping = false
    const uris = root.data(drop, "text/uri-list").split(/\r?\n/).map(u => u.trim()).filter(u => u !== "" && !u.startsWith("#"))
    const paths = uris.filter(u => root.shelf.isFile(u)).map(u => root.shelf.pathOf(u))
      .concat(uris.filter(u => u.startsWith("obsidian://")).map(u => root.shelf.obsidianPath(u)).filter(p => p !== ""))
    const web = uris.filter(u => /^https?:\/\//.test(u))
    const imageType = root.imageTypes.find(f => drop.formats.includes(f)) || ""
    // an image on its own (not a link wrapped around a picture, like a video thumbnail)
    const imageUrl = root.wide(root.data(drop, "application/x-moz-file-promise-url"))
    const lone = imageType !== "" && (web.length === 0 || web[0] === imageUrl || /\.(png|jpe?g|webp|gif|avif|svg)(\?|$)/i.test(web[0]))

    let kind = "nothing", n = 0
    if (paths.length > 0) { kind = "files"; n = root.shelf.add(paths) }
    else if (lone) {
      kind = "image"
      root.shelf.addImage(drop.getDataAsArrayBuffer(imageType), root.wide(root.data(drop, "application/x-moz-file-promise-dest-filename")))
    }
    else if (web.length > 0) {
      kind = "link"
      const title = root.data(drop, "_NETSCAPE_URL").split("\n")[1] || root.wide(root.data(drop, "text/x-moz-url-desc"))
      for (let i = 0; i < web.length; i++) n += root.shelf.addLink(web[i], i === 0 ? title : "")
    }
    else if (drop.hasText) { kind = "text"; n = root.shelf.addText(drop.text) }
    console.log("[morpher.notch] shelf: dropped " + kind + ", new " + n)
    drop.accept(Qt.CopyAction)
    if (n > 0) root.shelf.unhide()
    root.shelf.mayClose(2500)
  }
}
