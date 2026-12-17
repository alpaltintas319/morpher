import QtQuick 6.11
import Quickshell.Io
import "OsdIcons.js" as OsdIcons
import "../../../Island"
import "../../../core/brain/bus"
import "../../../core/brain/util"

// What the volume/brightness/status popup shows; the notch draws it.
// Open with {"icon", "message", "value", "max", "progressText", "duration"}:
// a value without a message gives a bar plus the percentage (or
// progressText), a message gives just the icon and the message. Closes
// itself after `duration` ms (default 1200, 0 = stays).
Item {
  id: root
  visible: false
  property var shell: null
  property var manifest: null

  property bool opened: false
  property string icon: ""
  property string iconKey: ""
  property string message: ""
  property bool hasProgress: true
  property int value: 0
  property int maxValue: 100
  property int duration: 1200

  Component.onCompleted: MorpherBus.osd = root
  Component.onDestruction: if (MorpherBus.osd === root) MorpherBus.osd = null

  function show(iconName, text, rawValue, rawMax, progressText, rawDuration) {
    const max = Math.max(1, parseInt(rawMax || "100", 10))
    const parsed = parseInt(rawValue || "0", 10)
    const progress = rawValue !== "" && !isNaN(parsed) && text === ""
    const value = progress ? Math.max(0, Math.min(max, parsed)) : 0
    const percent = progress ? Math.round(value * 100 / max) : -1
    const time = parseInt(rawDuration || "1200", 10)
    // set everything before opening, so a fresh popup starts at its value
    root.iconKey = String(iconName || "").toLowerCase()
    root.maxValue = max
    root.hasProgress = progress
    root.value = value
    root.message = String(text || (progress ? (progressText || percent + "%") : ""))
    root.icon = OsdIcons.iconFor(iconName, percent)
    root.duration = isNaN(time) ? 1200 : Math.max(0, time)
    root.opened = true
    if (root.duration > 0) hideLater.restart()
    else hideLater.stop()
  }

  function open(payloadJson) {
    try {
      const p = JSON.parse(payloadJson || "{}")
      root.show(p.icon || "", p.message || "",
        p.value === undefined ? "" : String(p.value),
        p.max === undefined ? "100" : String(p.max),
        p.progressText || "",
        p.duration === undefined ? "1200" : String(p.duration))
    } catch (e) {}
  }
  function close() { root.opened = false }

  Timer { id: hideLater; interval: root.duration; onTriggered: root.opened = false }

  Command {
    target: "osd"
    function show(payloadJson: string): string { root.open(payloadJson); return "ok" }
    function close(): string { root.close(); return "ok" }
    function state(): string { return root.opened ? "open" : "closed" }
    function ping(): string { return "ok" }
  }
}
