import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import "Battery.js" as Battery
import "../../../Island"
import "../../../core/brain/util"

// Power panel inside the notch. Left: the battery (icon, level bar that
// breathes while charging, a rotating phrase, times, size, cycles, CPU,
// memory). Right: a wheel of power profiles; Up/Down turn it, Enter applies.
// Opens on the active profile. Only shown when there is a battery.
Panel {
  id: root
  moduleName: "core.power"
  ipcTarget: "core.power"
  manageIpc: false

  property var battery: ({})          // morpher-battery-status --shell: percentage, time, rate, size, cycles, threshold
  property var system: ({})           // morpher-system-stats: cpu, memory
  property var profiles: []
  property string activeProfile: ""
  property int cursor: 0
  property bool cursorMoved: false    // picked a row since opening

  readonly property var device: UPower.displayDevice
  readonly property bool hasBattery: !!(root.device && root.device.isPresent)
  readonly property var states: ({
    Charging: UPowerDeviceState.Charging,
    Discharging: UPowerDeviceState.Discharging,
    FullyCharged: UPowerDeviceState.FullyCharged,
    PendingCharge: UPowerDeviceState.PendingCharge
  })
  readonly property bool discharging: root.hasBattery && UPower.onBattery
  readonly property bool atLimit: Battery.chargeThresholdActive(root.device, root.discharging, root.states)
  readonly property real level: Battery.batteryFraction(root.device)
  readonly property bool fullyCharged: root.hasBattery && root.device.state === UPowerDeviceState.FullyCharged && !root.atLimit
  readonly property bool full: root.fullyCharged || (!root.discharging && root.level >= 1)
  readonly property bool idle: root.full || root.atLimit          // nothing flows in or out
  readonly property bool charging: root.hasBattery && !UPower.onBattery && !root.idle

  // ---- the rotating phrase ----
  readonly property var chargingPhrases: [
    "Pumping power", "Injecting electrons", "Pouring juice", "Amassing watts",
    "Hoarding joules", "Sucking volts", "Topping reserves", "Soaking amps",
    "Inhaling kilowatts"
  ]
  readonly property var dischargingPhrases: [
    "Slurping power", "Spending joules", "Draining watts", "Burning electrons",
    "Sipping juice", "Spending coulombs", "Bleeding amps", "Guzzling volts",
    "Munching reserves"
  ]
  property int phraseIndex: 0
  readonly property var phrases: root.fullyCharged ? [] : root.charging ? root.chargingPhrases
    : root.discharging ? root.dischargingPhrases : []
  readonly property string phrase: root.fullyCharged ? "Fully charged"
    : root.phrases.length > 0 ? root.phrases[root.phraseIndex % root.phrases.length]
    : Battery.modeLabel(root.device, root.discharging, root.states)

  Timer {
    interval: 2800
    running: root.opened && root.phrases.length > 0
    repeat: true
    onTriggered: phraseSwap.restart()
  }
  SequentialAnimation {
    id: phraseSwap
    PropertyAnimation { target: header.phraseItem; property: "opacity"; to: 0; duration: 180; easing.type: Easing.OutQuad }
    ScriptAction { script: if (root.phrases.length > 0) root.phraseIndex = (root.phraseIndex + 1) % root.phrases.length }
    PropertyAnimation { target: header.phraseItem; property: "opacity"; to: 1; duration: 260; easing.type: Easing.InQuad }
  }
  onPhrasesChanged: if (root.phrases.length === 0) {
    phraseSwap.stop()
    header.phraseItem.opacity = 1
  }

  // ---- reading the system ----
  function refresh() {
    if (!root.hasBattery) return
    if (!batteryReader.running) batteryReader.running = true
    if (!profileReader.running) profileReader.running = true
    if (!systemReader.running) systemReader.running = true
  }
  // "key<TAB>value" lines
  function keyValues(text) {
    const out = {}
    for (const line of String(text || "").split("\n")) {
      const tab = line.indexOf("\t")
      if (tab > 0) out[line.substring(0, tab)] = line.substring(tab + 1).trim()
    }
    return out
  }
  // "name<TAB>1" for the active profile
  function readProfiles(text) {
    const list = []
    let active = ""
    for (const raw of String(text || "").split("\n")) {
      const line = raw.trim()
      if (!line) continue
      const parts = line.split("\t")
      list.push(parts[0])
      if (parts[1] === "1") active = parts[0]
    }
    if (list.length === 0) return
    root.profiles = list
    root.activeProfile = active
    const at = list.indexOf(active)
    if (root.opened && at >= 0 && (!root.cursorMoved || root.cursor >= list.length)) root.cursor = at
  }
  function setProfile(profile) {
    if (!profile || setter.running) return
    setter.command = ["morpher-powerprofiles-set", root.discharging ? "battery" : "ac", profile]
    setter.running = true
  }

  Process {
    id: batteryReader
    command: ["morpher-battery-status", "--shell"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { const v = root.keyValues(text); if (Object.keys(v).length > 0) root.battery = v }
    }
  }
  Process {
    id: profileReader
    command: ["morpher-powerprofiles-list", "--active-state"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.readProfiles(text) }
  }
  Process {
    id: systemReader
    command: [Util.localPath(Qt.resolvedUrl("morpher-system-stats"))]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { const v = root.keyValues(text); if (Object.keys(v).length > 0) root.system = v }
    }
  }
  Process { id: setter; onExited: root.refresh() }
  Timer { interval: 5000; running: root.opened; repeat: true; onTriggered: root.refresh() }

  onOpenedChanged: if (root.opened) {
    if (!root.hasBattery) { root.close(); return }
    root.refresh()
    root.cursor = Math.max(0, root.profiles.indexOf(root.activeProfile))
    root.cursorMoved = false
  }
  onHasBatteryChanged: if (!root.hasBattery) root.close()

  Command {
    enabled: root.ipcOwner
    target: "core.power"
    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
  }

  // ---- keys (the notch passes them on) ----
  function handleKey(event) {
    if (root.profiles.length === 0) return false
    switch (event.key) {
      case Qt.Key_Up: root.cursorMoved = true; root.cursor = Math.max(0, root.cursor - 1); return true
      case Qt.Key_Down: root.cursorMoved = true; root.cursor = Math.min(root.profiles.length - 1, root.cursor + 1); return true
      case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: root.setProfile(root.profiles[root.cursor]); return true
      default: return false
    }
  }

  // ---- the look ----
  readonly property real notchWidth: layout.width + 32
  readonly property color tint: IslandStyle.good
  readonly property var profileInfo: ({
    "power-saver": "Longer battery, slower",
    "balanced": "Default",
    "performance": "Full speed, more heat"
  })
  readonly property var wheelRows: root.profiles.map(name => {
    const p = String(name)
    return {
      title: p.charAt(0).toUpperCase() + p.slice(1).replace("-", " "),
      detail: (p === root.activeProfile ? "Active · " : "") + (root.profileInfo[p] || ""),
      icon: Battery.profileIcon(p),
      lit: p === root.activeProfile,
      section: "POWER PROFILE"
    }
  })

  visible: root.hasBattery && root.opened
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
      icon: Battery.batteryIcon(root.device, root.discharging, root.states)
      iconLit: root.hasBattery
      title: "Battery · " + (root.battery.percentage || "—")
      phrase: root.phrase
    }

    Item {                                   // level bar, breathes while charging
      width: parent.width
      height: 6
      Rectangle { id: track; anchors.fill: parent; radius: IslandStyle.radiusBar; color: IslandStyle.fill }
      Rectangle {
        anchors.left: track.left
        width: Math.max(track.height, track.width * root.level)
        height: track.height
        radius: IslandStyle.radiusBar
        color: "white"
        Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        SequentialAnimation on opacity {
          running: root.charging && !root.fullyCharged && root.opened
          loops: Animation.Infinite
          alwaysRunToEnd: true
          NumberAnimation { from: 1.0; to: 0.55; duration: 950; easing.type: Easing.InOutSine }
          NumberAnimation { from: 0.55; to: 1.0; duration: 950; easing.type: Easing.InOutSine }
        }
      }
    }

    Column {
      width: parent.width
      spacing: 3
      visible: root.battery.percentage !== undefined
      SubDetail {
        label: root.atLimit ? "Charge limit" : root.discharging ? "Time left" : "Time to full"
        value: root.atLimit ? (root.battery.threshold || "-") : root.idle ? "-" : (root.battery.time || "—")
      }
      SubDetail {
        label: root.atLimit ? "Battery state" : root.discharging ? "Discharging" : "Charging"
        value: root.atLimit ? "Holding" : root.full ? "-" : (root.battery.rate || "")
      }
      SubDetail { label: "Battery size"; value: root.battery.size || "—" }
      SubDetail { label: "Charge cycles"; value: root.battery.cycles || "—" }
      SubDetail { label: "CPU"; value: root.system.cpu || "—" }
      SubDetail { label: "Memory"; value: root.system.memory || "—" }
    }

    rightContent: SubWheel {
      id: wheel
      anchors.fill: parent
      tint: root.tint
      rows: root.wheelRows
      selectedIndex: root.cursor
      focused: true
      emptyText: "No power profiles"
      onSelectRequested: i => { root.cursorMoved = true; root.cursor = i }
      onActivated: i => { root.cursor = i; root.setProfile(root.profiles[i]) }
    }
  }
}
