import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import "../../../core/brain/util"

// Low-battery warning (once per discharge below 10%) and the power profile
// that follows the power source (morpher-powerprofiles-set battery|ac).
Item {
  id: root

  property var shell: null

  readonly property int warnAt: 10
  property string activePowerProfile: ""
  property string pendingSource: ""
  property bool rereadPending: false
  property int profileSignals: 0   // profile changes seen; a busctl read that raced one is dropped
  property int signalsAtRead: 0

  PersistentProperties {
    id: persisted
    reloadableId: "morpher-battery"
    property bool warned: false
  }

  function level() {
    const d = UPower.displayDevice
    return d && d.isPresent ? Math.round(Number(d.percentage || 0) * 100) : -1
  }

  function checkBattery() {
    const d = UPower.displayDevice
    const pct = level()
    const low = pct >= 0 && UPower.onBattery && d.state === UPowerDeviceState.Discharging && pct <= warnAt
    if (low && !persisted.warned && !warnProc.running) {
      warnProc.command = [Util.localPath(Qt.resolvedUrl("morpher-battery-low")), String(pct)]
      warnProc.running = true
    }
    persisted.warned = low
  }

  function applyPowerProfile() {
    pendingSource = UPower.onBattery ? "battery" : "ac"
    if (!setProc.running) runSet()
  }

  function runSet() {
    setProc.command = ["morpher-powerprofiles-set", pendingSource]
    pendingSource = ""
    setProc.running = true
  }

  function refreshPowerProfile() {
    if (readProc.running) { rereadPending = true; return }
    rereadPending = false
    signalsAtRead = profileSignals
    readProc.running = true
  }

  Process { id: warnProc }

  Process {
    id: setProc
    onExited: {
      if (root.pendingSource !== "") root.runSet()
      root.refreshPowerProfile()
    }
  }

  Process {
    id: readProc
    command: ["busctl", "--json=short", "get-property", "net.hadess.PowerProfiles", "/net/hadess/PowerProfiles", "net.hadess.PowerProfiles", "ActiveProfile"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (root.signalsAtRead !== root.profileSignals) return
        try { root.activePowerProfile = String(JSON.parse(text).data || "").trim() } catch (e) { root.activePowerProfile = "" }
      }
    }
    onExited: if (root.rereadPending) Qt.callLater(root.refreshPowerProfile)
  }

  Connections {
    target: PowerProfiles
    function onProfileChanged() {
      root.profileSignals++
      root.activePowerProfile = PowerProfiles.profile === PowerProfile.PowerSaver ? "power-saver"
        : PowerProfiles.profile === PowerProfile.Performance ? "performance" : "balanced"
    }
  }

  Connections {
    target: UPower
    function onOnBatteryChanged() {
      root.checkBattery()
      root.applyPowerProfile()
      root.refreshPowerProfile()
    }
  }

  Timer { interval: 30000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.checkBattery() }

  Command {
    target: "battery"
    function refreshPowerProfile(): void { root.refreshPowerProfile() }
  }

  Component.onCompleted: refreshPowerProfile()
}
