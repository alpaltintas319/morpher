import QtQuick 6.11
import Quickshell.Services.UPower
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Io
import "../../../Island"

// Headless data providers for a screen's notch window (one per screen, see
// the NOTE in Notch.qml): wifi/bluetooth/audio/battery status for the
// control center.
// No notification daemon here: the notifications module owns
// org.freedesktop.Notifications, and the bus allows only one owner.
Item {
  id: root

  property alias wifi: wifiIcon
  property alias bluetooth: bluetoothIcon
  property alias audio: audioIcon
  property alias battery: batteryIcon
  property alias brightness: brightnessData

  Text {
    textFormat: Text.PlainText
    id: wifiIcon
    visible: false
    font.family: IslandStyle.iconFont
    property int signalStrength: 0
    property string ssid: ""
    property var icons: ["󰤯", "󰤟", "󰤢", "󰤥", "󰤨"]
    text: icons[Math.min(4, Math.floor(signalStrength / 20))]

    // nmcli, not `iw dev wlan0 link` — wlan0 doesn't exist on every machine
    // (this one's real interface is wlo1; modern predictable-naming means
    // the actual device name varies by hardware/udev rules). nmcli's own
    // "dev wifi" list is interface-agnostic — NetworkManager resolves
    // whichever device is actually active, so there's no interface name to
    // get wrong. Signal comes back as a 0-100 percent directly, no dBm
    // conversion needed either.
    function recheck() {
      wifiIcon.ssid = ""
      wifiIcon.signalStrength = 0
      wifiProc.running = true
    }

    Process {
      id: wifiProc
      command: ["nmcli", "-t", "-f", "active,ssid,signal", "dev", "wifi"]
      running: false
      stdout: SplitParser {
        onRead: data => {
          if (!data.startsWith("yes:")) return
          const rest = data.slice(4)
          const lastColon = rest.lastIndexOf(":")
          if (lastColon === -1) return
          wifiIcon.ssid = rest.slice(0, lastColon).replace(/\\(.)/g, "$1")   // nmcli -t escapes ":" and "\\"
          const signal = parseInt(rest.slice(lastColon + 1))
          wifiIcon.signalStrength = isFinite(signal) ? Math.max(0, Math.min(100, signal)) : 0
        }
      }
    }
    Timer { interval: 15000; running: true; repeat: true; triggeredOnStart: true; onTriggered: wifiProc.running = true }
  }

  Text {
    textFormat: Text.PlainText
    id: bluetoothIcon
    visible: false
    font.family: IslandStyle.iconFont
    property bool enabled: Bluetooth.defaultAdapter?.enabled ?? false
    property bool connected: (Bluetooth.defaultAdapter?.devices?.values ?? []).some(d => d.connected)
    text: !enabled ? "󰂲" : (connected ? "󰂱" : "󰂯")
  }

  Text {
    textFormat: Text.PlainText
    id: audioIcon
    visible: false
    font.family: IslandStyle.iconFont
    property real volumeLevel: Pipewire.defaultAudioSink?.audio?.volume ?? 0
    property bool muted: Pipewire.defaultAudioSink?.audio?.muted ?? false
    text: muted ? "󰝟" : (volumeLevel > 0.66 ? "󰕾" : (volumeLevel > 0.33 ? "󰖀" : "󰕿"))
  }

  Text {
    textFormat: Text.PlainText
    id: batteryIcon
    visible: false
    font.family: IslandStyle.iconFont
    property var icons: ["󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"]
    property var chargingIcons: ["󰢜", "󰂆", "󰂇", "󰂈", "󰢝", "󰂉", "󰢞", "󰂊", "󰂋", "󰂅"]
    property bool available: UPower.displayDevice !== null && UPower.displayDevice !== undefined
    property real pct: available ? UPower.displayDevice.percentage * 100 : 0
    property bool charging: available && UPower.displayDevice.state === UPowerDeviceState.Charging
    text: charging ? chargingIcons[Math.min(9, Math.floor(pct / 10))] : icons[Math.min(9, Math.floor(pct / 10))]
  }

  // Requires PwObjectTracker (set up by each NotchWindow) to track
  // defaultAudioSink/defaultAudioSource for these bindings to stay live: it
  // must track every Pipewire node you want reactive properties from.

  // Screen brightness. Device name resolved once via `morpher-hw-display`
  // (the same heuristic Morpher's own brightness scripts use — gmux/amdgpu/
  // intel/acpi_video, in priority order) rather than hardcoded, since a
  // hardcoded backlight device name is exactly the kind of machine-specific
  // guess that already broke wifi once this session (wlan0 vs. wlo1).
  // Reading is a reactive sysfs FileView (no polling); writing goes through
  // `morpher-brightness-display`, which itself shells out to `brightnessctl`
  // with the correct permissions handling — not something to reimplement.
  Item {
    id: brightnessData
    property string device: ""
    property int max: 1
    property int raw: 0
    readonly property real pct: max > 0 ? raw / max : 0

    function setPct(p) {
      const clamped = Math.max(0, Math.min(1, p))
      setProc.command = ["morpher-brightness-display", "--no-osd", Math.round(clamped * 100) + "%"]
      setProc.running = true
    }

    Process {
      id: deviceProc
      command: ["morpher-hw-display"]
      running: true
      stdout: StdioCollector {
        waitForEnd: true
        onStreamFinished: brightnessData.device = String(text || "").trim()
      }
    }
    Process { id: setProc; running: false }

    FileView {
      path: brightnessData.device ? "/sys/class/backlight/" + brightnessData.device + "/max_brightness" : ""
      printErrors: false
      onLoaded: brightnessData.max = parseInt(text()) || 1
    }
    FileView {
      path: brightnessData.device ? "/sys/class/backlight/" + brightnessData.device + "/brightness" : ""
      watchChanges: true
      printErrors: false
      onLoaded: brightnessData.raw = parseInt(text()) || 0
      onFileChanged: reload()
    }
  }
}
