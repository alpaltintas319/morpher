import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../Island"
import "../../../core/brain/util"
import "../../../core/compositor"

// Short name of the active keyboard layout ("TR", "US"). Hidden while only
// one layout is set up. Click = next layout, on every keyboard that shares
// the same layout list.
Item {
  id: widget

  property var bar: null
  property string moduleName: "morpher.keyboard-layout"
  property var settings: ({})

  property string keymap: ""           // xkb description, e.g. "Turkish"
  property string keyboard: ""         // the keyboard being shown
  property string lastSwitched: ""     // keyboard named by the last activelayout event
  property bool lost: false            // the last read found no usable keyboard
  property bool several: true          // more than one layout configured
  property int index: 0
  property int count: 0
  property var group: []               // keyboards with the same layout list
  property var shortNames: ({})        // description -> xkb short name ("Turkish" -> "tr")

  readonly property string label: {
    if (!keymap) return ""
    var name = shortNames[keymap] ? shortNames[keymap].split("-")[0] : keymap.split(/\s+/)[0]
    return name.substring(0, 3).toUpperCase()
  }

  // devices that carry a keymap but never type (power button, lid, hotkeys)
  readonly property var notTyping: /^(hl-virtual-keyboard|power-button|sleep-button|lid-switch|video-bus)|(-wmi-hotkeys|-wireless-radio-control)(-\d+)?$/
  function types(name) { return !notTyping.test(String(name || "")) }

  // ---- reading the keyboards (Compositor: name, layout, active_layout_index, active_keymap)

  property bool again: false
  function refresh() {
    if (devices.running) again = true
    else devices.running = true
  }

  function take(json) {
    var all
    try { all = JSON.parse(json || "null") } catch (e) { all = null }
    if (!Array.isArray(all)) { lost = true; return }
    var typing = all.filter(k => types(k.name))
    // the keyboard last switched on; otherwise the one furthest from its first layout
    var kb = typing.find(k => k.name === lastSwitched)
    if (!kb) for (var i = 0; i < typing.length; i++)
      if (!kb || (typing[i].active_layout_index || 0) > (kb.active_layout_index || 0)) kb = typing[i]
    if (!kb || !kb.active_keymap) {
      lost = true
      if (typing.length === 0) { keymap = ""; keyboard = "" }
      return
    }
    var layouts = kb.layout === undefined ? null : String(kb.layout)
    lost = false
    keyboard = String(kb.name || "")
    several = layouts === null || layouts.indexOf(",") !== -1
    index = kb.active_layout_index || 0
    count = layouts === null ? 0 : layouts.split(",").length
    group = all.filter(k => String(k.layout) === String(kb.layout) && k.name).map(k => String(k.name))
    keymap = kb.active_keymap
  }

  Process {
    id: devices
    command: Compositor.argv(["keyboards"])
    stdout: StdioCollector { onStreamFinished: widget.take(text) }
    onRunningChanged: {
      if (running) { hung.restart(); return }
      hung.stop()
      if (widget.again) { widget.again = false; widget.refresh() }
    }
  }

  // ---- short names from `xkbcli list`: "  brief: 'tr'" then "  description: Turkish"

  function readShortNames(listing) {
    var out = ({})
    var brief = ""
    var lines = String(listing || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      if (/^\s*- /.test(lines[i])) brief = ""
      var field = /^  (brief|description): (.*)$/.exec(lines[i])
      if (!field) continue
      if (field[1] === "brief") brief = field[2].replace(/^'|'$/g, "")
      else if (brief) { out[field[2]] = brief; brief = "" }
    }
    shortNames = out
  }

  Process {
    id: xkbList
    command: ["xkbcli", "list", "--load-exotic"]
    stdout: StdioCollector { onStreamFinished: widget.readShortNames(text) }
  }
  property bool askedNames: false
  onSeveralChanged: if (several && !askedNames) { askedNames = true; xkbList.running = true }

  // ---- switching

  function next() {
    if (count < 2 || group.length === 0) return
    var to = (index + 1) % count
    Compositor.switchLayout(group, to)
    settle.restart()
  }

  // the control center presses widgets through this
  function triggerPress(button) { next() }

  Timer { id: settle; interval: 600; onTriggered: widget.refresh() }
  Timer { id: hung; interval: 5000; onTriggered: { devices.running = false; settle.restart() } }
  // nothing usable yet: look again every 10 s
  Timer { interval: 10000; repeat: true; running: !widget.keyboard || widget.lost; onTriggered: widget.refresh() }

  Connections {
    target: Compositor
    function onKeyboardLayoutChanged(keyboard) {
      if (keyboard && widget.types(keyboard)) widget.lastSwitched = keyboard
      widget.refresh()
    }
    function onConfigReloaded() { widget.refresh() }
  }

  Component.onCompleted: refresh()

  // ---- look

  visible: label !== "" && several
  implicitWidth: Math.max(12, caption.implicitWidth + IslandStyle.space(6) * 2)
  implicitHeight: bar ? bar.barSize : IslandStyle.barSize("size-horizontal", 26)

  FontMetrics { id: metrics; font: caption.font }

  Text {
    id: caption
    anchors.centerIn: parent
    // center the capitals' optical middle, not the font box
    anchors.verticalCenterOffset: (metrics.descent - metrics.ascent + metrics.tightBoundingRect("0").height) / 2
    textFormat: Text.PlainText
    text: widget.label
    color: widget.bar ? widget.bar.barForeground : ThemeColors.foreground
    font.family: widget.bar ? widget.bar.fontFamily : IslandStyle.panelFont
    font.pixelSize: IslandStyle.panelText.caption
    renderType: Text.NativeRendering
    scale: press.pressed ? 0.9 : 1
    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.Bezier; easing.bezierCurve: [0.23, 1.0, 0.32, 1.0, 1.0, 1.0] } }
  }

  MouseArea {
    id: press
    anchors.fill: parent
    onClicked: widget.next()
  }
}
