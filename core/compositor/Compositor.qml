pragma Singleton
import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland

// The only part of the shell that talks to the compositor (Hyprland).
// Everything else asks here; another compositor = rewrite this folder.
// Scripts ask the morpher-compositor command beside it.
Singleton {
  id: root

  readonly property string command: String(Qt.resolvedUrl("morpher-compositor")).replace(/^file:\/\//, "")
  function argv(args) { return [root.command].concat(args) }
  function run(args) { Quickshell.execDetached(root.argv(args)) }

  // ---- workspaces and monitors
  readonly property var workspaces: Hyprland.workspaces
  readonly property int focusedWorkspaceId: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 0
  readonly property string focusedMonitorName: Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name) : ""
  function workspace(id) {
    for (const w of Hyprland.workspaces.values) if (w.id === id) return w
    return null
  }
  function windowCount(id) {
    const w = workspace(id)
    return w ? w.toplevels.values.length : 0
  }
  function focusWorkspace(id) { run(["focus-workspace", String(id)]) }
  // a fullscreen window on the workspace this monitor shows
  function fullscreenOn(monitorName) {
    for (const m of Hyprland.monitors.values)
      if (String(m.name) === monitorName) return !!m.activeWorkspace && !!m.activeWorkspace.hasFullscreen
    return false
  }

  // ---- window look the island copies
  property int windowRounding: 0
  property real outerGap: 10
  property bool animationsOn: true

  // ---- events
  signal configReloaded()
  signal windowOpened(string address, string windowClass)
  signal windowClosed(string address)
  signal keyboardLayoutChanged(string keyboard)

  function parts(event, count) {
    try { if (event && event.parse) return event.parse(count) } catch (e) {}
    return String(event && event.data ? event.data : "").split(",")
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      const name = String(event && event.name || "")
      if (name === "configreloaded") { root.readLook(); root.configReloaded() }
      else if (name === "openwindow") { const p = root.parts(event, 4); root.windowOpened(String(p[0] || ""), String(p[2] || "")) }
      else if (name === "closewindow") root.windowClosed(String(root.parts(event, 1)[0] || ""))
      else if (name === "activelayout") root.keyboardLayoutChanged(String(root.parts(event, 2)[0] || ""))
      else if (name.indexOf("activelayout") !== -1) root.keyboardLayoutChanged("")
    }
  }

  function readLook() { lookProc.running = true }
  Process {
    id: lookProc
    command: root.argv(["look"])
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const look = JSON.parse(text || "{}")
          if (isFinite(look.rounding) && look.rounding >= 0) root.windowRounding = look.rounding
          if (isFinite(look.gapsOut) && look.gapsOut >= 0) root.outerGap = look.gapsOut
          if (typeof look.animations === "boolean") root.animationsOn = look.animations
        } catch (e) {}
      }
    }
  }
  Component.onCompleted: readLook()

  // ---- keyboard layouts: `argv(["keyboards"])` prints the keyboards as JSON
  function switchLayout(keyboards, index) { run(["switch-layout", String(index)].concat(keyboards)) }

  // ---- night light: `argv(["night-get"])` prints the temperature
  function setNightTemperature(kelvin, neutral) { run(["night-set", String(kelvin)].concat(neutral ? ["neutral"] : [])) }

  // ---- a key that runs a command without taking it from the app (pass-through)
  function bindPassKey(key, cmd) { run(["bind-pass", key, cmd]) }
  function unbindKey(key) { run(["unbind", key]) }

  // ---- windows: address (0x...) or class:<name>; not found -> exit 1
  function focusWindowArgv(spec) { return root.argv(["focus-window", spec]) }

  function restoreStartupCursor() { run(["startup-cursor-restore"]) }

  // one id per compositor session
  readonly property string sessionId: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE") || ""
}
