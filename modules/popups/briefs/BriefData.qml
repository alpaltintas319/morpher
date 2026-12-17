import QtQuick 6.11
import Quickshell.Bluetooth
import Quickshell.Networking

// Short morphs of the island for one-off events: charger plugged in,
// Bluetooth device on / off, a new Wi-Fi network, a finished update.
// Each shows for 2 s. Nothing fires for the first 3 s after start (UPower
// and BlueZ settle then).
Item {
  id: root
  visible: false
  required property var panel
  readonly property var battery: root.panel.activity("battery")
  readonly property var updates: root.panel.activity("update")

  property string kind: ""        // "" | "charge" | "bt" | "btoff" | "wifi" | "updated"
  property var dev: null          // the Bluetooth device
  property var wifi: ({ ssid: "", signal: 0 })
  signal shown()

  readonly property real wantedWidth: (root.kind === "btoff" || root.kind === "wifi") ? 320 : 280
  readonly property real wantedHeight: 36

  property bool armed: false
  Timer { interval: 3000; running: true; onTriggered: root.armed = true }

  function show(kind) { root.kind = kind; root.shown(); timer.restart() }
  function end() { timer.stop(); root.kind = "" }
  Timer { id: timer; interval: 2000; onTriggered: root.kind = "" }

  Connections {
    target: root.battery
    function onPluggedInChanged() {
      if (!root.battery) return
      if (root.battery.pluggedIn) { if (root.armed) root.show("charge") }
      else if (root.kind === "charge") root.end()     // unplugged during it
    }
  }
  Connections {
    target: root.updates
    function onSucceeded() { root.show("updated") }
  }

  // ---- Bluetooth ----
  function btEvent(dev, on) {
    if (!root.armed) return
    root.dev = dev
    root.show(on ? "bt" : "btoff")
  }
  Instantiator {
    model: Bluetooth.defaultAdapter ? Bluetooth.defaultAdapter.devices : null
    delegate: Connections {
      required property var modelData
      target: modelData
      function onConnectedChanged() { root.btEvent(modelData, modelData.connected) }
    }
  }
  function btGlyph(icon) {
    const i = icon || ""
    if (i.indexOf("headset") >= 0 || i.indexOf("headphone") >= 0) return "\u{f02cb}"
    if (i.indexOf("audio") >= 0 || i.indexOf("speaker") >= 0) return "\u{f04c3}"
    if (i.indexOf("keyboard") >= 0) return "\u{f030c}"
    if (i.indexOf("mouse") >= 0) return "\u{f037d}"
    if (i.indexOf("gaming") >= 0 || i.indexOf("joystick") >= 0) return "\u{f02b4}"
    if (i.indexOf("phone") >= 0) return "\u{f011c}"
    if (i.indexOf("watch") >= 0) return "\u{f05a9}"
    return "\u{f00af}"
  }

  // ---- Wi-Fi: a new network name (no brief on disconnect) ----
  readonly property var wifiDev: {
    const ds = Networking.devices ? Networking.devices.values : []
    for (let i = 0; i < ds.length; i++) if (ds[i].type === DeviceType.Wifi) return ds[i]
    return null
  }
  readonly property var wifiNet: {
    const ns = root.wifiDev && root.wifiDev.networks ? root.wifiDev.networks.values : []
    for (let i = 0; i < ns.length; i++) if (ns[i].connected) return ns[i]
    return null
  }
  readonly property string ssid: root.wifiNet ? (root.wifiNet.name || "") : ""
  property string lastSsid: ""
  onSsidChanged: {
    const s = root.ssid
    const isNew = s !== "" && s !== root.lastSsid
    root.lastSsid = s
    console.log("[morpher.notch] wifi ssid: " + (s || "(none)"))
    if (!isNew) return
    root.wifi = { ssid: s, signal: Math.round((root.wifiNet.signalStrength || 0) * 100) }
    if (root.armed) root.show("wifi")
  }

  // ---- test fakes (IPC btflash / btoff / wififlash) ----
  function fakeBt(name, icon, pct, off) {
    root.btEvent({ name: name, deviceName: name, icon: icon, batteryAvailable: pct >= 0, battery: pct / 100 }, !off)
  }
  function fakeWifi(ssid, signal) { root.wifi = { ssid: ssid, signal: signal }; root.show("wifi") }
}
