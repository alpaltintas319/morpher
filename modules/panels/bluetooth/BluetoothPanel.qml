import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import "Devices.js" as Devices
import "../../../Island"
import "../../../core/brain/util"

// Bluetooth panel inside the notch. Left: the power icon and adapter
// details (with each connected device's battery). Right: one wheel of
// connected, paired and (while scanning) found devices. Keys start on the
// power icon: Right goes to the wheel, Left back, Up/Down turn it, Enter
// toggles power or connects/disconnects, Delete forgets a paired device.
// Open = scanning. A device that connects takes over the audio output.
Panel {
  id: root
  moduleName: "core.bluetooth"
  ipcTarget: "core.bluetooth"
  manageIpc: false

  readonly property var adapter: Bluetooth.defaultAdapter
  readonly property bool powered: !!(root.adapter && root.adapter.enabled)
  readonly property var devices: Bluetooth.devices ? Bluetooth.devices.values : []
  readonly property var groups: Devices.deviceLists(root.devices)
  readonly property var connected: root.groups.connected || []
  readonly property var paired: root.groups.known || []
  readonly property var found: root.groups.discovered || []
  readonly property bool showFound: !!(root.adapter && root.adapter.discovering) && root.found.length > 0

  // ---- actions; a pending one shows in the row until the device catches up
  // (or 20 s pass)
  property var pending: ({})           // address -> "connecting" | "disconnecting" | "forgetting"
  function setPending(address, what) {
    if (!address) return
    const next = Object.assign({}, root.pending)
    if (what) next[address] = what
    else delete next[address]
    root.pending = next
    if (what) pendingTimeout.restart()
  }
  Timer { id: pendingTimeout; interval: 20000; onTriggered: root.pending = ({}) }
  function run(device, what, label) {
    if (!device || !device.address) return
    root.setPending(device.address, label)
    Quickshell.execDetached([Util.localPath(Qt.resolvedUrl("morpher-bluetooth-device")), what, device.address])
  }
  function connectDevice(device) {
    if (!device || device.connected) return
    root.run(device, device.paired || device.bonded || device.trusted ? "connect" : "pair", "connecting")
  }
  function disconnectDevice(device) {
    if (!device || !device.address || !device.connected) return
    root.setPending(device.address, "disconnecting")
    if (device.disconnect) device.disconnect()
    Quickshell.execDetached([Util.localPath(Qt.resolvedUrl("morpher-bluetooth-device")), "disconnect", device.address])
  }
  function forgetDevice(device) { root.run(device, "forget", "forgetting") }
  function togglePower() {
    if (root.adapter) Quickshell.execDetached(["morpher-bluetooth-power", root.adapter.enabled ? "off" : "on"])
  }
  function settlePending() {
    const next = Object.assign({}, root.pending)
    let changed = false
    for (const address in next) {
      const what = next[address]
      const device = Devices.toArray(root.devices).find(d => d && d.address === address) || null
      const done = (what === "connecting" && device && device.connected)
        || (what === "disconnecting" && device && !device.connected)
        || (what === "forgetting" && (!device || (!device.paired && !device.bonded && !device.trusted)))
      if (!done) continue
      if (what === "connecting") root.moveAudioTo(device)
      delete next[address]
      changed = true
    }
    if (changed) root.pending = next
  }
  onConnectedChanged: root.settlePending()
  onPairedChanged: root.settlePending()
  onFoundChanged: root.settlePending()

  // ---- a new connection takes the audio output, once its sink shows up
  // (tried every 0.5 s, 8 times)
  property var audioTarget: null
  property int audioTries: 0
  function moveAudioTo(device) {
    root.audioTarget = { address: device?.address || "", name: device?.name || "", deviceName: device?.deviceName || "" }
    root.audioTries = 0
    audioRetry.restart()
  }
  Timer {
    id: audioRetry
    interval: 500
    onTriggered: {
      if (!root.audioTarget) return
      const nodes = Pipewire.nodes ? Pipewire.nodes.values : []
      const sink = Devices.toArray(nodes).find(n => n && n.isSink && !n.isStream && Devices.bluetoothSinkMatchesDevice(n, root.audioTarget))
      if (sink) {
        Pipewire.preferredDefaultAudioSink = sink
        if (sink.id !== undefined && sink.name) Quickshell.execDetached(["morpher-audio-output-set-default", String(sink.id), String(sink.name)])
        root.audioTarget = null
        return
      }
      if (++root.audioTries >= 8) { root.audioTarget = null; return }
      audioRetry.restart()
    }
  }

  // ---- scanning while open. Two copies of this panel exist (control center
  // row, drill-in): whichever started the scan stops it after closing,
  // unless the other is still open, which then takes the duty over.
  property bool owesScanStop: false
  function openSibling() {
    if (!root.bar || typeof root.bar.moduleWidgets !== "function") return null
    return root.bar.moduleWidgets(root.moduleName).find(w => w && w !== root && w.opened === true) || null
  }
  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.opened && root.powered && !root.adapter.discovering
    onTriggered: { root.owesScanStop = true; root.adapter.discovering = true }
  }
  Timer {
    id: scanStop
    interval: 1000
    repeat: true
    property int tries: 0
    running: !root.opened && root.owesScanStop && root.adapter !== null && root.adapter.discovering === true
    onRunningChanged: if (running) tries = 0
    onTriggered: {
      const sibling = root.openSibling()
      if (sibling) { sibling.owesScanStop = true; root.owesScanStop = false; return }
      if (++tries > 3) { root.owesScanStop = false; return }
      root.adapter.discovering = false
    }
  }
  Connections {
    target: root.adapter
    function onDiscoveringChanged() { if (!root.adapter.discovering) root.owesScanStop = false }
  }
  Component.onDestruction: {
    if (!root.owesScanStop) return
    const others = root.bar && typeof root.bar.moduleWidgets === "function" ? root.bar.moduleWidgets(root.moduleName) : []
    const other = others.find(w => w && w !== root)
    if (other) { other.owesScanStop = true; return }
    if (root.adapter !== null && root.adapter.discovering) root.adapter.discovering = false
  }

  onOpenedChanged: if (root.opened) {
    if (root.adapter !== null && root.adapter.discovering) root.owesScanStop = true
    root.section = "header"
    root.selected = 0
  }

  Command {
    enabled: root.ipcOwner
    target: "core.bluetooth"
    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function toggleBluetooth() { root.togglePower() }
  }

  // ---- the phrase ----
  readonly property var phrases: [
    "Untangling wires", "Streaming vikings", "Pairing mysteries", "Herding headsets",
    "Taming radios", "Summoning speakers", "Wrangling codecs", "Polishing packets"
  ]
  property int phraseIndex: 0
  readonly property string phrase: !root.adapter ? "No adapter" : !root.adapter.enabled ? "Turned Off"
    : root.phrases[root.phraseIndex % root.phrases.length]
  Timer {
    interval: 2800
    running: root.opened && root.powered
    repeat: true
    onTriggered: phraseSwap.restart()
  }
  SequentialAnimation {
    id: phraseSwap
    PropertyAnimation { target: header.phraseItem; property: "opacity"; to: 0; duration: 180; easing.type: Easing.OutQuad }
    ScriptAction { script: root.phraseIndex = (root.phraseIndex + 1) % root.phrases.length }
    PropertyAnimation { target: header.phraseItem; property: "opacity"; to: 1; duration: 260; easing.type: Easing.InQuad }
  }
  onPoweredChanged: if (!root.powered) { phraseSwap.stop(); header.phraseItem.opacity = 1 }

  // ---- keys and the wheel ----
  property string section: "header"   // "header" (power icon) or "wheel"
  property int selected: 0
  readonly property var rows: root.connected.map(d => ({ device: d, section: "CONNECTED" }))
    .concat(root.paired.map(d => ({ device: d, section: "PAIRED" })))
    .concat(root.showFound ? root.found.map(d => ({ device: d, section: "AVAILABLE" })) : [])
  onRowsChanged: if (root.selected >= root.rows.length) root.selected = Math.max(0, root.rows.length - 1)
  function status(d) {
    const what = d.address && root.pending[d.address] ? root.pending[d.address] : ""
    const state = d.state !== undefined ? d.state : -1
    if (what === "forgetting") return "Forgetting…"
    if (what === "disconnecting" || state === 2) return "Disconnecting…"
    if (d.connected) return d.batteryAvailable ? "Connected · " + Math.round(d.battery * 100) + "%" : "Connected"
    if (what === "connecting" || state === 3 || d.pairing === true) return "Connecting…"
    return ""
  }
  readonly property var wheelRows: root.rows.map(r => ({
    title: Devices.deviceLabel(r.device) || "Device", detail: root.status(r.device),
    icon: r.device.connected ? "󰂱" : "󰂯", lit: !!r.device.connected, section: r.section
  }))
  function selectedDevice() { return root.rows[root.selected] ? root.rows[root.selected].device : null }
  function activate() {
    if (root.section === "header") { root.togglePower(); return }
    const d = root.selectedDevice()
    if (!d) return
    if (d.connected) root.disconnectDevice(d)
    else root.connectDevice(d)
  }
  function handleKey(event) {
    const n = root.rows.length
    switch (event.key) {
      case Qt.Key_Down: if (root.section === "wheel" && n > 0) root.selected = Math.min(n - 1, root.selected + 1); return true
      case Qt.Key_Up: if (root.section === "wheel" && n > 0) root.selected = Math.max(0, root.selected - 1); return true
      case Qt.Key_Right: if (n > 0) root.section = "wheel"; return true
      case Qt.Key_Left: root.section = "header"; return true
      case Qt.Key_Tab: root.section = root.section === "header" && n > 0 ? "wheel" : "header"; return true
      case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: root.activate(); return true
      case Qt.Key_Delete: {
        const d = root.section === "wheel" ? root.selectedDevice() : null
        if (d && (d.paired || d.bonded || d.trusted)) root.forgetDevice(d)
        return true
      }
      default: return false
    }
  }

  // ---- the look ----
  readonly property real notchWidth: layout.width + 32
  readonly property color tint: IslandStyle.bluetooth
  visible: root.opened && root.adapter !== null
  implicitWidth: layout.width
  implicitHeight: layout.height

  SubLayout {
    id: layout
    leftNeed: 190
    rightNeed: wheel.blockW

    SubHeader {
      id: header
      width: parent.width
      tint: root.tint
      icon: !root.adapter ? "" : !root.adapter.enabled ? "󰂲" : root.connected.length > 0 ? "󰂱" : "󰂯"
      title: "Bluetooth"
      phrase: root.phrase
      iconDim: !root.powered
      iconLit: root.powered
    }
    SubIconRow {
      id: iconRow
      anchors.horizontalCenter: parent.horizontalCenter
      focused: root.section === "header"
      current: 0
      SubIcon {
        grow: iconRow.weight(0)
        tint: root.tint
        glyph: root.powered ? "󰂯" : "󰂲"
        lit: root.powered
        selected: root.section === "header"
        onClicked: { root.section = "header"; root.togglePower() }
      }
    }
    Column {
      width: parent.width
      spacing: 3
      SubDetail { label: "Adapter"; value: root.adapter ? (root.adapter.name || root.adapter.adapterId || "--") : "None" }
      SubDetail { label: "State"; value: !root.adapter ? "--" : !root.adapter.enabled ? "Off" : root.adapter.discovering ? "On · scanning" : "On" }
      SubDetail { label: "Connected"; value: String(root.connected.length) }
      SubDetail { label: "Paired"; value: String(root.paired.length + root.connected.length) }
      Repeater {
        model: root.connected
        delegate: SubDetail {
          required property var modelData
          visible: !!modelData.batteryAvailable
          label: Devices.deviceLabel(modelData) || "Device"
          value: modelData.batteryAvailable ? Math.round(modelData.battery * 100) + "%" : ""
        }
      }
    }

    rightContent: SubWheel {
      id: wheel
      anchors.fill: parent
      tint: root.tint
      rows: root.wheelRows
      selectedIndex: root.selected
      focused: root.section === "wheel"
      emptyText: !root.adapter ? "No Bluetooth adapter" : !root.adapter.enabled ? "Bluetooth is off" : "Scanning for devices…"
      onSelectRequested: i => { root.section = "wheel"; root.selected = i }
      onActivated: i => { root.section = "wheel"; root.selected = i; root.activate() }
      onSecondary: i => {
        root.selected = i
        const d = root.selectedDevice()
        if (!d) return
        if (d.connected) root.disconnectDevice(d)
        else if (d.paired || d.bonded || d.trusted) root.forgetDevice(d)
      }
    }
  }
}
