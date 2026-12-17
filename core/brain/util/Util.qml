pragma Singleton
import QtQuick 6.11
import Quickshell

// Helpers shared by the whole shell. No state.
QtObject {
  // the sections a bar layout in shell.json can have
  readonly property var barSections: ["left", "centerBegin", "center", "centerEnd", "right", "tray"]

  // a command line, run by a login shell so the session PATH applies
  function execDetached(command) {
    Quickshell.execDetached(["bash", "-lc", command])
  }

  // an argv list, run without any shell parsing of its words
  function execArgv(argv) {
    Quickshell.execDetached(["bash", "-lc", 'exec "$@"', "bash"].concat(argv))
  }

  function shellQuote(value) {
    return "'" + String(value || "").split("'").join("'\\''") + "'"
  }

  // file:// URL; each path segment encoded so spaces, # and ? survive
  function fileUrl(path) {
    return path ? "file://" + String(path).split("/").map(encodeURIComponent).join("/") : ""
  }

  // a component URL (file:// or the shell's qs:@/qs/) back to a real path
  function localPath(url) {
    const s = String(url || "")
    if (s.startsWith("qs:@/qs/")) return Quickshell.shellDir + "/" + decodeURIComponent(s.slice(8))
    if (s.startsWith("file://")) return decodeURIComponent(s.slice(7))
    return s
  }

  function isVideoPath(path) {
    return /\.(mp4|m4v|mov|webm|mkv|avi)$/i.test(String(path || ""))
  }

  function isPlainObject(v) {
    return v !== null && typeof v === "object" && !Array.isArray(v)
  }

  function cloneJson(v) {
    return JSON.parse(JSON.stringify(v === undefined ? null : v))
  }

  // base64 of UTF-8 text back to text
  function decodeBase64(v) {
    const abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    const s = String(v || "").replace(/[^A-Za-z0-9+/]/g, "")
    let bits = 0, n = 0, hex = ""
    for (let i = 0; i < s.length; i++) {
      bits = (bits << 6) | abc.indexOf(s[i]); n += 6
      if (n >= 8) { n -= 8; hex += "%" + ((bits >> n) & 255).toString(16).padStart(2, "0") }
    }
    try { return decodeURIComponent(hex) } catch (e) { return "" }
  }

  // Wheel deltas to whole steps: a mouse notch (120) is one step, touchpad
  // crumbs collect in the remainder; turning back drops what was collected.
  function wheelSteps(rest, delta) {
    delta = Math.max(-120, Math.min(120, delta))
    if (rest * delta < 0) rest = 0
    const total = rest + delta
    const steps = Math.trunc(total / 120)
    return { steps: steps, remainder: total - steps * 120 }
  }

  // Search boxes: does this key edit the filter (Backspace, Ctrl+Backspace
  // for a word, Ctrl+U to clear), and what is left afterwards.
  function editsFilter(event, text) {
    if (!text || event.modifiers & (Qt.AltModifier | Qt.MetaModifier)) return false
    if (event.key === Qt.Key_U) return event.modifiers === Qt.ControlModifier
    return event.key === Qt.Key_Backspace
  }

  function editedFilter(event, text) {
    if (event.key === Qt.Key_U) return ""
    if (event.modifiers & Qt.ControlModifier) return text.replace(/\s+$/, "").replace(/\S+$/, "")
    return text.slice(0, -1)
  }
}
