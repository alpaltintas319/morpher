import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "util"

// The module list (core/brain/modules.json). A module is on when
// settings/shell.json names it: as bar.id (a bar), in a bar.layout section
// (a bar widget) or in plugins[] (everything else). Read-only: the shell
// never writes shell.json.
QtObject {
  id: registry

  readonly property string root: Quickshell.env("MORPHER_SHELL_ROOT").replace(/\/$/, "")

  // Host hands in a function returning the current shell.json object.
  property var configSource: null

  // { id: entry }, each entry from modules.json plus __sourceDir
  property var installedPlugins: ({})
  property int registryRevision: 0
  property bool scanning: false
  property bool firstScanDone: false

  signal pluginsChanged()
  signal scanFinished()
  signal pluginLoadFailed(string id, string error)
  signal localPluginChanged(string id)

  function config() {
    var c = configSource ? configSource() : null
    return Util.isPlainObject(c) ? c : ({})
  }

  function hasKind(entry, kind) {
    return !!entry && Array.isArray(entry.kinds) && entry.kinds.indexOf(kind) !== -1
  }

  function onBar(id) {
    var layout = Util.isPlainObject(config().bar) ? config().bar.layout : null
    if (!Util.isPlainObject(layout)) return false
    for (var section in layout) {
      var slots = layout[section]
      if (!Array.isArray(slots)) continue
      for (var i = 0; i < slots.length; i++)
        if (slots[i] && String(slots[i].id) === id) return true
    }
    return false
  }

  function inPluginList(id) {
    var list = config().plugins
    if (!Array.isArray(list)) return false
    for (var i = 0; i < list.length; i++)
      if (list[i] && String(list[i].id) === id) return true
    return false
  }

  function selectedBar() {
    var bar = config().bar
    return Util.isPlainObject(bar) && bar.id ? String(bar.id) : "core.bar"
  }

  function isEnabled(id) {
    var key = String(id)
    if (hasKind(installedPlugins[key], "bar")) return selectedBar() === key
    return onBar(key) || inPluginList(key)
  }

  // Old names (core.osd, core.media...) still used by binds and scripts
  // reach the module that carries them as alias.
  function resolveEnabledId(id) {
    var key = String(id || "")
    if (installedPlugins[key]) return key
    for (var candidate in installedPlugins)
      if (String(installedPlugins[candidate].alias || "") === key) return candidate
    return key
  }

  function entryPointUrl(entry, kind) {
    if (!entry || !entry.entryPoints || !entry.__sourceDir) return ""
    var file = entry.entryPoints[kind]
    return file ? Util.fileUrl(entry.__sourceDir + "/" + file) : ""
  }

  // A relative path that stays inside the morpher tree.
  function insideTree(path) {
    return typeof path === "string" && path !== "" && path.charAt(0) !== "/"
      && path.split("/").indexOf("..") === -1
  }

  function checkEntry(entry) {
    var id = Util.isPlainObject(entry) ? String(entry.id || "") : ""
    var why = ""
    if (!id || id.indexOf("/") !== -1 || id.indexOf("..") !== -1) why = "bad id"
    else if (id.indexOf("core.") === 0) why = "core.* ids are old names, use an alias"
    else if (!insideTree(entry.path)) why = "bad path"
    else if (!Array.isArray(entry.kinds) || entry.kinds.length === 0) why = "no kinds"
    else if (!Util.isPlainObject(entry.entryPoints)) why = "no entryPoints"
    else {
      for (var kind in entry.entryPoints)
        if (!insideTree(entry.entryPoints[kind])) why = "bad entry point " + kind
    }
    if (why) console.warn("modules.json: skipping " + (id || "an entry") + ": " + why)
    return why === ""
  }

  // Lines starting with // are switched-off modules; a trailing comma is fine.
  function readList(text) {
    var kept = String(text || "").split("\n").filter(function(line) { return !/^\s*\/\//.test(line) })
    try {
      var list = JSON.parse(kept.join("\n").replace(/,(\s*\])/, "$1"))
      if (Array.isArray(list)) return list
      console.warn("modules.json is not a list")
    } catch (e) {
      console.warn("modules.json unreadable: " + e)
    }
    return []
  }

  function build(text) {
    var list = readList(text)
    var next = ({})
    for (var i = 0; i < list.length; i++) {
      if (!checkEntry(list[i]) || next[list[i].id]) continue
      var entry = Util.cloneJson(list[i])
      entry.__sourceDir = root + "/" + String(entry.path).replace(/\/$/, "")
      next[entry.id] = entry
    }
    installedPlugins = next
    registryRevision++
    scanning = false
    firstScanDone = true
    pluginsChanged()
    scanFinished()
  }

  // The read finishes on a later turn of the event loop, so whatever a
  // reload unloaded is gone before the new modules start.
  property FileView listFile: FileView {
    path: registry.root + "/core/brain/modules.json"
    watchChanges: true
    printErrors: false
    onFileChanged: registry.localPluginChanged("modules.json")
    onLoaded: if (registry.scanning) registry.build(text())
    onLoadFailed: if (registry.scanning) registry.build("")
  }

  function rescan() {
    if (scanning) return
    scanning = true
    listFile.reload()
  }
}
