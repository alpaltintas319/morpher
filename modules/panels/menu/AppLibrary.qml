import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../../core/brain/util"

// The installed apps for the menu's Apps submenu: the list (minus hidden
// ones), their icons, and launching with a "Launching…" OSD when the window
// takes longer than 2 s to show up.
Item {
  id: root
  visible: false

  readonly property string morpherPath: Quickshell.env("MORPHER_SHELL_ROOT")
  signal appsChanged()

  // hidden: ids in settings/launcher.hides + what hidden-entries.sh
  // finds for this desktop (NoDisplay / OnlyShowIn and friends)
  property var hiddenByConfig: ({})
  property var hiddenByDesktop: ({})
  function idSet(text) {
    const out = {}
    for (const line of String(text || "").split(/\n/)) {
      let id = line.trim()
      if (id.endsWith(".desktop")) id = id.slice(0, -8)
      if (id) out[id] = true
    }
    return out
  }

  function name(entry) { return String((entry && entry.name) || (entry && entry.id) || "") }
  function subtext(entry) { return String((entry && entry.genericName) || "") }
  // visible apps sorted by name
  function entries() {
    return (DesktopEntries.applications.values || []).filter(e => {
      const id = String((e && e.id) || "")
      return e && !e.noDisplay && !root.hiddenByConfig[id] && !root.hiddenByDesktop[id] && root.name(e) !== ""
    }).sort((a, b) => {
      const x = root.name(a).toLowerCase(), y = root.name(b).toLowerCase()
      return x < y ? -1 : x > y ? 1 : 0
    })
  }

  // ---- icons ----
  // Qt's icon lookup never sees icons installed after the shell started, so
  // app/device icons are also indexed from disk (svg before png, first wins)
  // and rescanned when the app list changes. The index is tried before the
  // theme: a plain themed lookup can turn "zoom" into an action icon.
  property var iconIndex: ({})
  property var nextIndex: ({})
  function iconSource(icon) {
    const v = String(icon || "")
    if (v === "") return Quickshell.iconPath("application-x-executable", true)
    if (v.startsWith("file://") || v.startsWith("image://")) return v
    if (v.charAt(0) === "/") return Util.fileUrl(v)
    if (root.iconIndex[v]) return Util.fileUrl(root.iconIndex[v])
    return Quickshell.iconPath(v, true) || Quickshell.iconPath("application-x-executable", true)
  }
  function refreshIcons() { if (!iconScan.running) iconScan.running = true }
  // non-login bash on purpose: a login shell runs mise, which touches
  // ~/.local/share, which the desktop-entry watcher sees -> endless rescans
  Process {
    id: iconScan
    command: ["bash", "-c", [
      'dirs="$HOME/.icons $HOME/.local/share/icons";',
      'IFS=":"; for d in ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do dirs="$dirs $d/icons"; done; unset IFS;',
      'for ext in svg png; do',
      '  for base in $dirs; do',
      '    [[ -d $base ]] && find "$base" \\( -path "*/apps/*" -o -path "*/devices/*" \\) -name "*.$ext" 2>/dev/null;',
      '  done;',
      '  find /usr/share/pixmaps -maxdepth 1 -name "*.$ext" 2>/dev/null;',
      'done'].join(" ")]
    onStarted: root.nextIndex = ({})
    stdout: SplitParser {
      onRead: line => {
        const p = String(line || "").trim()
        if (!p) return
        const file = p.slice(p.lastIndexOf("/") + 1)
        const dot = file.lastIndexOf(".")
        const n = dot > 0 ? file.slice(0, dot) : file
        if (n && root.nextIndex[n] === undefined) root.nextIndex[n] = p
      }
    }
    onExited: root.iconIndex = root.nextIndex
  }
  Timer { id: iconDelay; interval: 750; onTriggered: root.refreshIcons() }

  property string desktopOut: ""
  Process {
    id: hiddenScan
    command: ["bash", "-c", Util.shellQuote(root.morpherPath + "/modules/panels/menu/hidden-entries.sh") + " "
      + Util.shellQuote([Quickshell.env("XDG_CURRENT_DESKTOP"), Quickshell.env("XDG_SESSION_DESKTOP"), Quickshell.env("DESKTOP_SESSION")].filter(v => String(v || "") !== "").join(":"))]
    onStarted: root.desktopOut = ""
    stdout: SplitParser { onRead: line => root.desktopOut += line + "\n" }
    onExited: { root.hiddenByDesktop = root.idSet(root.desktopOut); root.appsChanged() }
  }
  FileView {
    path: root.morpherPath + "/settings/launcher.hides"
    watchChanges: true
    printErrors: false
    onLoaded: { root.hiddenByConfig = root.idSet(text()); root.appsChanged() }
    onFileChanged: { root.hiddenByConfig = root.idSet(text()); root.appsChanged() }
    onLoadFailed: { root.hiddenByConfig = ({}); root.appsChanged() }
  }
  Connections {
    target: DesktopEntries.applications
    function onValuesChanged() {
      hiddenScan.running = true
      iconDelay.restart()
      root.appsChanged()
    }
  }
  Component.onCompleted: {
    hiddenScan.running = true
    iconScan.running = true
  }

  // ---- launching ----
  // gtk-launch inside uwsm-app (so the app is not a child of the compositor
  // service); keep ".desktop" or ids like org.telegram.desktop fail
  property int serial: 0
  property int windowsBefore: 0
  property var focusedBefore: null
  property bool osdUp: false
  property string osdText: ""
  function windows() { try { return ToplevelManager.toplevels.values.length } catch (e) { return 0 } }
  function launch(desktopId, label) {
    const id = String(desktopId || "")
    if (!id) return
    root.serial++
    root.windowsBefore = root.windows()
    root.focusedBefore = ToplevelManager.activeToplevel
    root.osdText = "Launching " + String(label || "application") + "…"
    launchDelay.restart()
    launchTimeout.restart()
    Util.execDetached("uwsm-app -- gtk-launch " + Util.shellQuote(id + ".desktop"))
  }
  function launchSettled() { return root.windows() > root.windowsBefore || ToplevelManager.activeToplevel !== root.focusedBefore }
  function endLaunch(serial) {
    if (serial !== root.serial) return
    launchDelay.stop()
    launchTimeout.stop()
    if (root.osdUp) {
      Quickshell.execDetached(["morpher-shell", "osd", "close"])
      root.osdUp = false
    }
  }
  function checkLaunch() {
    if (!launchDelay.running && !launchTimeout.running && !root.osdUp) return
    if (root.launchSettled()) root.endLaunch(root.serial)
  }
  Connections { target: ToplevelManager.toplevels; function onValuesChanged() { root.checkLaunch() } }
  Connections { target: ToplevelManager; function onActiveToplevelChanged() { root.checkLaunch() } }
  Timer {
    id: launchDelay
    interval: 2000
    onTriggered: {
      if (root.launchSettled()) return
      root.osdUp = true
      Quickshell.execDetached(["morpher-shell", "osd", "show", JSON.stringify({ icon: "󱓞", message: root.osdText, duration: 0 })])
    }
  }
  Timer { id: launchTimeout; interval: 15000; onTriggered: root.endLaunch(root.serial) }
}
