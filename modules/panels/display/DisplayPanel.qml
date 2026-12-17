import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../core/brain/util"
import "Scales.js" as Scales
import "../../../Island"
import "../../../core/compositor"

// Display panel inside the notch. Left: brightness and the Text size slider
// (morpher-display-text-size: shell + GTK + terminals), then screen details.
// Right: a wheel of scales, plus the screens and mirroring when an external
// screen is there. Keys start on the wheel: Up/Down turn, Enter applies,
// Left goes to the sliders; there Up/Down pick one, Left/Right change it,
// Down past the last or Tab goes back. In the control center row it is a
// small icon whose wheel changes brightness.
Panel {
  id: root
  moduleName: "core.monitor"
  ipcTarget: "core.monitor"
  manageIpc: false

  property int brightness: 0                     // percent
  property bool hasBrightness: false
  property int brightnessToSet: 0
  property bool setAgain: false                  // a change came while one was being set
  property string internalMonitor: ""
  property string externalMonitor: ""
  property string focusedMonitor: ""
  property bool mirrored: false
  property string screenScale: ""
  property var displays: []
  property int enabledCount: 0
  property real wheelRest: 0                     // touchpad wheel steps between events

  readonly property var focusedDisplay: root.displays.find(d => d && d.focused) || null
  readonly property var scalePresets: ["1", "1.25", "1.6", "2", "3", "4"]
  readonly property var scales: root.focusedDisplay
    ? Scales.availableScales(root.scalePresets, root.focusedDisplay.width, root.focusedDisplay.height) : root.scalePresets
  function activeScaleIndex() {
    const d = root.focusedDisplay
    return d ? Scales.matchingScaleIndex(root.scales, root.screenScale, d.width, d.height) : -1
  }
  function realScale(value) {
    const d = root.focusedDisplay
    return d ? Scales.cleanScale(value, d.width, d.height) : Scales.normalizeScale(value)
  }

  // ---- text size: the slider snaps to these px; while a change is on its
  // way, the chosen stop shows instead of the live base-size
  readonly property var textStops: [9, 10, 11, 12, 14, 16, 20]
  property int textPreview: -1
  function nearestStop(px) {
    let best = 0
    for (let i = 1; i < root.textStops.length; i++)
      if (Math.abs(root.textStops[i] - px) < Math.abs(root.textStops[best] - px)) best = i
    return best
  }
  function textIndex() { return root.textPreview >= 0 ? root.textPreview : root.nearestStop(IslandStyle.textBase) }
  function textPx() { return root.textPreview >= 0 ? root.textStops[root.textPreview] : IslandStyle.textBase }
  function setTextIndex(index) {
    root.textPreview = Math.max(0, Math.min(root.textStops.length - 1, index))
    textSetter.command = [Util.localPath(Qt.resolvedUrl("morpher-display-text-size")), String(root.textStops[root.textPreview])]
    if (!textSetter.running) textSetter.running = true
  }
  Connections {
    target: IslandStyle
    function onTextBaseChanged() {
      if (root.textPreview >= 0 && root.nearestStop(IslandStyle.textBase) === root.textPreview) root.textPreview = -1
    }
  }
  Process { id: textSetter; stdout: StdioCollector { waitForEnd: true } }   // the shell follows the file by itself

  // ---- brightness ----
  function setBrightness(value) {
    const percent = Scales.clampBrightness(value)
    root.brightness = percent
    root.brightnessToSet = percent
    if (brightnessSetter.running) { root.setAgain = true; return }
    root.setAgain = false
    brightnessSetter.command = ["morpher-brightness-display", "--no-osd", "--monitor", root.focusedMonitor, percent + "%"]
    brightnessSetter.running = true
  }
  // no re-read after setting: reading back races the driver and can give 0;
  // the open-time and 5 s refreshes catch outside changes
  Process {
    id: brightnessSetter
    stdout: StdioCollector { waitForEnd: true }
    onRunningChanged: if (!running && root.setAgain) root.setBrightness(root.brightnessToSet)
  }

  // ---- screens ----
  function toggleDisplay(name, enabled) {
    if (!name || (enabled && root.enabledCount <= 1)) return   // never the last screen
    action.command = Compositor.argv(["monitor-enabled", name, enabled ? "off" : "on"])
    if (!action.running) action.running = true
  }
  function toggleMirror() {
    if (!root.externalMonitor || !root.internalMonitor) return
    action.command = Compositor.argv(["monitor-mirror", root.externalMonitor, root.mirrored ? "off" : root.internalMonitor])
    if (!action.running) action.running = true
  }
  function setScale(value) {
    action.command = Compositor.argv(["scaling"].concat(String(value).split(" ").filter(w => w !== "")))
    if (!action.running) action.running = true
  }
  Process {
    id: action
    stdout: StdioCollector { waitForEnd: true }
    onRunningChanged: if (!running) root.refresh()
  }

  // morpher-monitor-state lines: brightness (or "unavailable"), internal,
  // external, internal enabled, mirrored onto, focused, scale, displays JSON
  function refresh() { if (!reader.running) reader.running = true }
  Process {
    id: reader
    command: [Util.localPath(Qt.resolvedUrl("morpher-monitor-state"))]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const lines = String(text || "").split("\n")
        const line = i => String(lines[i] || "").trim()
        root.hasBrightness = line(0) !== "unavailable" && line(0) !== ""
        root.brightness = root.hasBrightness ? Math.max(0, Math.min(100, parseInt(line(0), 10))) : 0
        root.internalMonitor = line(1)
        root.externalMonitor = line(2)
        root.mirrored = line(4) === root.externalMonitor && root.externalMonitor !== ""
        root.focusedMonitor = line(5)
        root.screenScale = Scales.normalizeScale(line(6))
        const parsed = Scales.parseDisplays(line(7) || "[]")
        root.displays = parsed.displays
        root.enabledCount = parsed.enabledDisplayCount
      }
    }
  }
  Component.onCompleted: root.refresh()
  onOpenedChanged: if (root.opened) { root.refresh(); root.resetCursor() }
  Timer { interval: 5000; running: root.opened; repeat: true; onTriggered: root.refresh() }

  Command {
    enabled: root.ipcOwner
    target: "core.monitor"
    function brightness(percent: string): string { root.setBrightness(Number(percent)); return "got " + root.brightnessToSet }
    function state(): string {
      return JSON.stringify({ brightness: root.brightness, brightnessAvailable: root.hasBrightness,
        focusedMonitor: root.focusedMonitor, scale: root.screenScale, displays: root.displays })
    }
    function open() { root.open() }
    function close() { root.close() }
    function toggle() { root.toggle() }
    function show() { root.open() }
    function hide() { root.close() }
  }

  // ---- keys and the wheel ----
  property string section: "wheel"               // "wheel" or "sliders"
  property int slider: 0                         // 0 brightness, 1 text size
  property int selected: 0
  property bool cursorMoved: false
  readonly property var rows: {
    const out = root.scales.map((value, index) => ({ kind: "scale", value: value, index: index }))
    if (root.displays.length > 1) for (const d of root.displays) out.push({ kind: "display", display: d })
    if (root.internalMonitor !== "" && root.externalMonitor !== "") out.push({ kind: "mirror" })
    return out
  }
  readonly property var wheelRows: {
    const active = root.activeScaleIndex()
    return root.rows.map(r => {
      if (r.kind === "scale") return {
        title: root.realScale(r.value) + "×", detail: r.index === active ? "Active" : "",
        icon: "󰩨", lit: r.index === active,
        section: root.focusedMonitor !== "" && root.enabledCount > 1 ? "SCALE · " + root.focusedMonitor : "SCALE"
      }
      if (r.kind === "display") {
        const d = r.display || {}
        const canToggle = !d.enabled || root.enabledCount > 1
        return { title: d.name || "", detail: (d.enabled ? "On" : "Off") + (d.focused ? " · focused" : "") + (canToggle ? "" : " · last screen"),
                 icon: "󰍹", lit: !!d.enabled, section: "DISPLAYS" }
      }
      return { title: "Mirror", detail: root.externalMonitor + " → " + root.internalMonitor, icon: "󰍺", lit: root.mirrored, section: "MIRROR" }
    })
  }
  onRowsChanged: if (root.selected >= root.rows.length) root.selected = Math.max(0, root.rows.length - 1)
  onScreenScaleChanged: if (root.opened && !root.cursorMoved) root.selected = Math.max(0, root.activeScaleIndex())
  onScalesChanged: if (root.opened && !root.cursorMoved) root.selected = Math.max(0, root.activeScaleIndex())
  function resetCursor() {
    root.cursorMoved = false
    root.section = "wheel"
    root.slider = 0
    root.selected = Math.max(0, root.activeScaleIndex())
  }
  function activate(i) {
    const r = root.rows[i]
    if (!r) return
    if (r.kind === "scale") root.setScale(r.value)
    else if (r.kind === "display") root.toggleDisplay(r.display.name, r.display.enabled)
    else root.toggleMirror()
  }
  function nudge(direction) {
    if (root.slider === 0 && root.hasBrightness) root.setBrightness(root.brightness + 5 * direction)
    else root.setTextIndex(root.textIndex() + direction)
  }
  function handleKey(event) {
    const k = event.key
    const firstSlider = root.hasBrightness ? 0 : 1
    if (root.section === "wheel") {
      if (k === Qt.Key_Down) { root.cursorMoved = true; if (root.rows.length > 0) root.selected = Math.min(root.rows.length - 1, root.selected + 1); return true }
      if (k === Qt.Key_Up) { root.cursorMoved = true; root.selected = Math.max(0, root.selected - 1); return true }
      if (k === Qt.Key_Left) { root.section = "sliders"; root.slider = firstSlider; return true }
      if (k === Qt.Key_Right) return true
    } else {
      if (k === Qt.Key_Left) { root.nudge(-1); return true }
      if (k === Qt.Key_Right) { root.nudge(1); return true }
      if (k === Qt.Key_Up) { root.slider = Math.max(firstSlider, root.slider - 1); return true }
      if (k === Qt.Key_Down) {
        if (root.slider < 1) root.slider = 1
        else if (root.rows.length > 0) root.section = "wheel"
        return true
      }
    }
    if (k === Qt.Key_Tab) {
      root.section = root.section === "wheel" ? "sliders" : "wheel"
      if (root.section === "sliders") root.slider = firstSlider
      return true
    }
    if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
      if (root.section === "wheel") root.activate(root.selected)
      return true
    }
    return false
  }

  // ---- the look ----
  readonly property color tint: ThemeColors.notchAccent
  readonly property real notchWidth: layout.width + 32
  // small in the control center row, the big layout once opened
  implicitWidth: root.opened ? layout.width : icon.implicitWidth
  implicitHeight: root.opened ? layout.height : icon.implicitHeight

  IconButton {
    id: icon
    visible: !root.opened
    anchors.fill: parent
    bar: root.bar
    text: Quickshell.screens.length > 1 ? "󰍺" : "󰍹"
    onPressed: b => root.toggle()
    onWheelMoved: delta => {
      if (!root.hasBrightness) return
      const wheel = Util.wheelSteps(root.wheelRest, delta)
      root.wheelRest = wheel.remainder
      if (wheel.steps === 0) return
      root.setBrightness(root.brightness + wheel.steps * 5)
      if (root.bar && root.bar.shell) root.bar.shell.summon("morpher.osd", JSON.stringify({ icon: "brightness", value: root.brightness }))
    }
  }

  SubLayout {
    id: layout
    visible: root.opened
    leftNeed: 190
    rightNeed: wheel.blockW

    SubHeader {
      width: parent.width
      tint: root.tint
      icon: root.displays.length > 1 ? "󰍺" : "󰍹"
      iconLit: true
      title: "Display"
      phrase: root.hasBrightness ? Scales.brightnessName(root.brightness) : "Fixed brightness"
    }
    Column {
      width: parent.width
      spacing: 10
      SubSlider {
        visible: root.hasBrightness
        label: "Brightness"
        glyph: "󰃠"
        value: root.brightness / 100
        maxValue: 1
        selected: root.section === "sliders" && root.slider === 0
        onMoved: v => { root.section = "sliders"; root.slider = 0; root.setBrightness(Math.round(v * 100)) }
      }
      SubSlider {
        label: "Text size"
        glyph: "󰛂"
        value: root.textIndex() / Math.max(1, root.textStops.length - 1)
        maxValue: 1
        valueText: root.textPx() + "px"
        selected: root.section === "sliders" && root.slider === 1
        onMoved: v => { root.section = "sliders"; root.slider = 1; root.setTextIndex(Math.round(v * (root.textStops.length - 1))) }
      }
    }
    Column {
      width: parent.width
      spacing: 3
      SubDetail { label: "Screen"; value: root.focusedMonitor || "—" }
      SubDetail {
        label: "Resolution"
        value: root.focusedDisplay && root.focusedDisplay.width ? root.focusedDisplay.width + "×" + root.focusedDisplay.height : "—"
      }
      SubDetail { label: "Scale"; value: root.screenScale ? root.realScale(root.screenScale) + "×" : "—" }
    }

    rightContent: SubWheel {
      id: wheel
      anchors.fill: parent
      tint: root.tint
      rows: root.wheelRows
      selectedIndex: root.selected
      focused: root.section === "wheel"
      emptyText: "No display settings"
      onSelectRequested: i => { root.cursorMoved = true; root.section = "wheel"; root.selected = i }
      onActivated: i => { root.section = "wheel"; root.selected = i; root.activate(i) }
    }
  }
}
