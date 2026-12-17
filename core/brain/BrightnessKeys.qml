import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../compositor"

// Brightness keys on the laptop panel, done in process: one brightnessctl
// write, then the OSD. handle() returns false for any other display, and the
// caller runs morpher-brightness-display instead (DDC, Apple helper). Steps
// match that script: 1 % up to 5 %, 5 % above, kept within 1–100 %.
QtObject {
  id: keys

  property var host: null
  // backlight name from morpher-hw-display, re-read after every press
  property string device: ""

  function percentNow() {
    var max = readSys("max_brightness")
    return max > 0 ? Math.round(100 * readSys("brightness") / max) : -1
  }

  function stepFrom(percent, up) {
    var step = (up ? percent < 5 : percent <= 5) ? 1 : 5
    return Math.max(1, Math.min(100, percent + (up ? step : -step)))
  }

  function handle(action) {
    if (!/^(eDP|LVDS|DSI)-/.test(Compositor.focusedMonitorName) || !device) return false
    if (action !== "raise" && action !== "lower") return false
    // a press while the last write runs is dropped, so key repeat can't race
    if (writer.running) return true
    var percent = percentNow()
    if (percent < 0) return false
    writer.command = ["brightnessctl", "-q", "-d", device, "set", stepFrom(percent, action === "raise") + "%"]
    writer.running = true
    return true
  }

  // Blocking read: the value may have changed elsewhere (panel slider, script).
  function readSys(name) {
    var file = name === "brightness" ? levelFile : maxFile
    file.reload()
    file.waitForJob()
    return Number(String(file.text() || "").trim())
  }

  function showOsd() {
    var percent = percentNow()
    if (!host || percent < 0) return
    host.summon("morpher.osd", JSON.stringify({
      icon: "brightness", message: "", value: String(percent),
      progressText: percent + "%", max: "100", duration: ""
    }))
  }

  readonly property string sysDir: device ? "/sys/class/backlight/" + device + "/" : ""
  property FileView levelFile: FileView { path: keys.sysDir ? keys.sysDir + "brightness" : ""; blockLoading: true; printErrors: false }
  property FileView maxFile: FileView { path: keys.sysDir ? keys.sysDir + "max_brightness" : ""; blockLoading: true; printErrors: false }

  property Process writer: Process {
    onExited: {
      keys.showOsd()
      if (!finder.running) finder.running = true
    }
  }

  property Process finder: Process {
    command: ["morpher-hw-display"]
    running: true
    stdout: StdioCollector { onStreamFinished: keys.device = String(text || "").trim() }
  }
}
