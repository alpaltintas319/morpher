import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import "../../../core/brain/util"
import "Net.js" as Net
import "../../../Island"

// Network panel inside the notch (Wi-Fi teal).
// LEFT: connection icon (teal + glow while connected), name, a rotating
// phrase; icons [Wi-Fi on/off, speed test, Wi-Fi QR]; ping, loss, rates,
// totals, IP and gateway (click copies); DNS providers (teal = in use).
// RIGHT: a wheel of networks, saved ones first; the connected one teal.
// Keys start on the Wi-Fi icon:
//   icons / DNS: Left/Right, Right past the end -> wheel, Up/Down between them
//   wheel: Up/Down turn it, Left -> icons
//   Enter: the icon, the DNS provider, or connect / disconnect the network
//   (a protected unknown network asks for its passphrase below the row)
//   Delete: forget the selected saved network
Panel {
  id: root
  moduleName: "core.network"
  ipcTarget: "core.network"
  manageIpc: false

  // ---- devices and networks (Quickshell.Networking = NetworkManager) ----
  readonly property bool nmReady: Networking.backend === NetworkBackendType.NetworkManager
  readonly property var devices: Networking.devices ? Networking.devices.values : []
  function device(type) {
    let spare = null
    for (const d of root.devices) {
      if (!d || d.type !== type) continue
      if (d.connected) return d
      if (!spare) spare = d
    }
    return spare
  }
  readonly property var wifiDevice: root.device(DeviceType.Wifi)
  readonly property var wiredDevice: root.device(DeviceType.Wired)
  readonly property var networkObjects: root.wifiDevice && root.wifiDevice.networks ? root.wifiDevice.networks.values : []
  readonly property var connectedNetwork: root.networkObjects.find(n => n && n.connected) || null
  function networkNamed(ssid) { return root.networkObjects.find(n => n && n.name === ssid) || null }
  readonly property string kind: root.wiredDevice && root.wiredDevice.connected ? "ethernet"
                                 : (root.connectedNetwork ? "wifi" : "disconnected")
  readonly property int signalPct: root.connectedNetwork ? Math.round((root.connectedNetwork.signalStrength || 0) * 100) : -1
  readonly property string icon: Net.connectionIcon(root.kind, root.signalPct)
  function isProtected(security) { return security !== WifiSecurityType.Open }
  function isEnterprise(security) { return security === WifiSecurityType.Wpa2Eap || security === WifiSecurityType.WpaEap }
  function shareable(net) { return !!net && net.connected && !root.isEnterprise(net.security) }

  property var wifiNetworks: []          // Net.rows(): plain values
  property bool scanning: false
  property bool hasWifi: false
  function syncNetworks() {
    // A copy first: the list can be swapped while NetworkManager drops a
    // network, and reading the old one then throws "Type error". The next
    // change syncs again.
    let nets
    try { nets = Array.from(root.networkObjects) } catch (e) { return }
    for (const n of nets) root.checkDone(n)
    root.wifiNetworks = Net.rows(nets)
    root.hasWifi = !!root.wifiDevice
    root.scanning = false
  }
  onWifiDeviceChanged: { root.setScanner(true); root.syncNetworks() }
  onNetworkObjectsChanged: root.syncNetworks()
  // keep the wheel's selection on a real row as scans change the list
  onWifiNetworksChanged: {
    const n = root.wifiNetworks.length
    if (n === 0) root.selectedIndex = -1
    else if (root.selectedIndex >= n) root.selectedIndex = n - 1
    else if (root.selectedIndex < 0 && root.focusSection === "wifi") root.selectedIndex = root.connectedIndex()
  }

  // scanning runs only while the panel is open; opening restarts it once
  property var scannerDevice: null
  function setScanner(on) {
    const next = root.opened ? root.wifiDevice : null
    if (root.scannerDevice && root.scannerDevice !== next) root.scannerDevice.scannerEnabled = false
    root.scannerDevice = next
    if (next) next.scannerEnabled = on
  }
  Component.onDestruction: if (root.scannerDevice) root.scannerDevice.scannerEnabled = false
  Timer { id: rescan; interval: 100; onTriggered: if (root.opened && root.wifiDevice) { root.setScanner(true); scanSettle.start() } }
  Timer { id: scanSettle; interval: 1500; onTriggered: root.syncNetworks() }

  function refresh(scan) {
    if (!statusProc.running) statusProc.running = true
    if (!dnsProc.running) dnsProc.running = true
    if (root.opened && root.wifiDevice) {
      if (scan) { root.scanning = true; root.setScanner(false); rescan.start() }
      else root.setScanner(true)
    }
    root.syncNetworks()
  }
  Component.onCompleted: root.refresh(false)

  onOpenedChanged: {
    if (root.opened) { root.refresh(true); root.resetCursor(); return }
    rescan.stop()
    root.lastTime = 0
    root.rxRate = 0
    root.txRate = 0
    root.pingIface = ""
    root.pings = []
    root.setScanner(false)
  }

  // ---- connection details: morpher-network-status every 1.5 s while open ----
  property var info: ({})
  property string lastIface: ""
  property real lastRx: 0
  property real lastTx: 0
  property real lastTime: 0
  property real rxRate: 0
  property real txRate: 0
  property string pingIface: ""
  property var pings: []                 // internet ping ms, null = lost; last 24
  readonly property bool hasPings: root.pings.length > 0
  readonly property bool hasBytes: root.info.rx_bytes !== undefined
  function useStatus(raw) {
    const s = Net.parseStatus(raw)
    root.info = s
    // rates from the byte counters (start over on a new interface)
    const now = Date.now() / 1000
    const iface = s.iface || ""
    const rx = parseFloat(s.rx_bytes || "0"), tx = parseFloat(s.tx_bytes || "0")
    if (iface !== root.lastIface || root.lastTime === 0) { root.rxRate = 0; root.txRate = 0 }
    else if (now > root.lastTime) {
      root.rxRate = Math.max(0, (rx - root.lastRx) / (now - root.lastTime))
      root.txRate = Math.max(0, (tx - root.lastTx) / (now - root.lastTime))
    }
    root.lastIface = iface; root.lastRx = rx; root.lastTx = tx; root.lastTime = now
    // pings
    const fresh = iface === "" || iface !== root.pingIface
    root.pingIface = iface
    if (s.internet_ping_ms === undefined) { root.pings = []; return }
    const v = parseFloat(s.internet_ping_ms)
    root.pings = (fresh ? [] : root.pings).concat([isFinite(v) && v >= 0 ? v : null]).slice(-24)
  }
  readonly property real ping: Net.pingAverage(root.pings, 5)
  readonly property int loss: Net.pingLoss(root.pings)
  Process {
    id: statusProc
    command: ["morpher-network-status", "--verbose"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.useStatus(text) }
  }
  Timer { interval: 1500; repeat: true; running: root.opened; onTriggered: if (!statusProc.running) statusProc.running = true }
  function copy(value) {
    if (value && root.bar) Quickshell.execDetached(["sh", "-c", 'printf %s "$1" | wl-copy', "sh", value])
  }

  // ---- DNS (morpher-dns) ----
  readonly property var dnsProviders: ["DHCP", "Cloudflare", "Google", "Custom"]
  property string dnsProvider: ""
  property string pendingDns: ""
  Process {
    id: dnsProc
    command: ["morpher-dns"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.dnsProvider = String(text || "").trim() || "DHCP" }
  }
  // "Custom" asks for the address in a terminal
  function setDns(p) {
    if (!root.bar || !p || dnsSetProc.running) return
    if (p === "Custom") {
      root.bar.run("morpher-launch-floating-terminal-with-presentation " + Util.shellQuote("morpher-dns " + Util.shellQuote(p)))
      root.close()
      return
    }
    root.pendingDns = p
    dnsSetProc.command = ["morpher-dns", p]
    dnsSetProc.running = true
    root.close()
  }
  Process {
    id: dnsSetProc
    onExited: code => {
      if (code === 0) root.dnsProvider = root.pendingDns
      root.pendingDns = ""
    }
  }

  // ---- Wi-Fi on/off, speed test, QR (the last two take the island; Esc comes back) ----
  readonly property bool qrAvailable: root.shareable(root.connectedNetwork)
  function toggleWifi() {
    if (!root.nmReady) return
    Networking.wifiEnabled = !Networking.wifiEnabled
    Qt.callLater(() => root.refresh(true))
  }
  function summonSpeedTest() {
    root.controller.hide()
    root.closePassword()
    const p = { returnTo: "core.network" }
    const c = root.info.type === "wifi" ? root.info.ssid || "Wi-Fi" : (root.info.type === "ethernet" ? "Ethernet" : "")
    if (c) p.connection = c
    root.bar.shell.summon("morpher.speedtest", JSON.stringify(p))
  }
  // detect = let the QR card find the Wi-Fi itself (Ethernet is the main link)
  function summonQr(detect) {
    root.controller.hide()
    root.closePassword()
    const p = { returnTo: "core.network" }
    if (!detect && root.info.type === "wifi" && root.info.iface) {
      p.iface = root.info.iface
      if (root.info.ssid) p.ssid = root.info.ssid
    }
    root.bar.shell.summon("morpher.wifiqr", JSON.stringify(p))
  }
  Command {
    enabled: root.ipcOwner
    target: "core.network"
    function open() { root.open() }
    function close() { root.close() }
    function show() { root.open() }
    function hide() { root.close() }
    function toggle() { root.toggle() }
    function toggleNetwork() { root.toggleWifi() }
    function showQr() { root.summonQr(true) }
    function speedTest() { root.summonSpeedTest() }
  }
  function close() {
    root.controller.hide()
    root.closePassword()
  }

  // ---- connect / disconnect / forget ----
  // One at a time. It ends when the network reports the new state, fails
  // with NetworkManager's reason, or times out after 30 s.
  property string actionSsid: ""
  property string actionKind: ""         // connect | disconnect | forget
  property string failedSsid: ""
  property string failure: ""
  readonly property bool busy: root.actionKind !== ""
  function act(kind, net, run) {
    if (root.busy || !net) return
    root.actionSsid = net.name || ""
    root.actionKind = kind
    root.failedSsid = ""
    root.failure = ""
    run(net)
    actionTimeout.restart()
  }
  function endAction(failure) {
    actionTimeout.stop()
    if (failure === "" && root.actionKind === "connect") root.passwordSsid = ""
    root.failedSsid = failure === "" ? "" : root.actionSsid
    root.failure = failure
    root.actionSsid = ""
    root.actionKind = ""
    root.refresh(false)
  }
  function checkDone(net) {
    if (!net || !root.busy || root.actionSsid !== (net.name || "")) return
    if ((root.actionKind === "connect" && net.connected)
        || (root.actionKind === "disconnect" && !net.connected && !net.stateChanging)
        || (root.actionKind === "forget" && !net.known && !net.stateChanging)) root.endAction("")
  }
  function failed(net, reason) {
    if (!net || !root.busy || root.actionSsid !== (net.name || "")) return
    root.endAction(reason === ConnectionFailReason.NoSecrets ? "Passphrase required"
                 : reason === ConnectionFailReason.WifiAuthTimeout ? "Wrong password"
                 : reason === ConnectionFailReason.WifiNetworkLost ? "Network lost"
                 : reason === ConnectionFailReason.WifiClientDisconnected ? "Disconnected"
                 : reason === ConnectionFailReason.WifiClientFailed ? "Connection failed" : "Failed to connect")
  }
  // a missing secret, or a wrong saved passphrase (auth timeout), asks again
  function asksAgain(reason, prot) {
    return reason === ConnectionFailReason.NoSecrets || (prot && reason === ConnectionFailReason.WifiAuthTimeout)
  }
  Timer {
    id: actionTimeout
    interval: 30000
    onTriggered: if (root.busy) root.endAction(root.actionKind === "connect" ? "Timed out connecting"
                                               : root.actionKind === "disconnect" ? "Timed out disconnecting" : "Timed out forgetting")
  }

  function connectSaved(ssid) { root.act("connect", root.networkNamed(ssid), n => n.connect()) }
  function connectWithPassphrase(ssid, pw) { root.act("connect", root.networkNamed(ssid), n => n.connectWithPsk(pw)) }
  function connectEnterprise(ssid, identity, pw) {
    root.act("connect", root.networkNamed(ssid), n => {
      eap.secret = pw
      eap.command = ["bash", "-c", Net.enterpriseScript, "nmcli-eap", ssid, identity]
      eap.running = true
    })
  }
  Process {
    id: eap
    property string secret: ""
    stdinEnabled: true
    onStarted: { write(eap.secret + "\n"); eap.secret = "" }
  }
  function activateNetwork(row) {
    if (!row || root.busy) return
    if (row.connected) { const n = root.networkNamed(row.ssid); if (n) root.act("disconnect", n, x => x.disconnect()) }
    else if (root.isProtected(row.security) && !row.known) root.askPassword(row.ssid)
    else root.connectSaved(row.ssid)
  }
  function forgetSelected() {
    if (root.focusSection !== "wifi") return
    const row = root.wifiNetworks[root.selectedIndex]
    if (row && row.known && root.isProtected(row.security) && !row.connected)
      root.act("forget", root.networkNamed(row.ssid), n => n.forget())
  }

  // passphrase prompt, under the selected row
  property string passwordSsid: ""
  property string passwordText: ""
  property string identityText: ""
  function askPassword(ssid) {
    if (root.passwordSsid !== ssid) { root.passwordText = ""; root.identityText = "" }
    root.passwordSsid = ssid
  }
  onPasswordSsidChanged: if (root.passwordSsid === "" && root.opened) root.passwordText = ""
  function closePassword() {
    root.passwordSsid = ""
    root.passwordText = ""
    root.identityText = ""
  }

  // ---- keys ----
  property bool cursorActive: false
  property string focusSection: "header"  // header | dns | wifi
  property int headerIndex: 0
  property int dnsIndex: 0
  property int selectedIndex: -1
  // Wi-Fi on/off, speed test, QR (QR always: it can share the Wi-Fi also
  // while Ethernet is the main link; dim when no Wi-Fi is connected)
  readonly property var headerActions: {
    const a = []
    if (root.nmReady && root.hasWifi) a.push("toggle")
    if (root.info.iface) a.push("speed")
    a.push("qr")
    return a
  }
  function connectedIndex() {
    const i = root.wifiNetworks.findIndex(n => n.connected)
    return i >= 0 ? i : (root.wifiNetworks.length > 0 ? 0 : -1)
  }
  function resetCursor() {
    root.cursorActive = true
    root.headerIndex = 0
    root.dnsIndex = Math.max(0, root.dnsProviders.indexOf(root.dnsProvider))
    root.focusSection = root.headerActions.length > 0 ? "header" : "wifi"
    root.selectedIndex = root.connectedIndex()
  }
  function upDown(d) {
    root.cursorActive = true
    if (root.focusSection === "wifi") {
      const n = root.wifiNetworks.length
      if (n > 0) root.selectedIndex = Math.max(0, Math.min(n - 1, root.selectedIndex + d))
    }
    else if (root.focusSection === "header" && d > 0) root.focusSection = "dns"
    else if (root.focusSection === "dns" && d < 0 && root.headerActions.length > 0) root.focusSection = "header"
  }
  function leftRight(d) {
    root.cursorActive = true
    if (root.focusSection === "wifi") {
      if (d < 0) root.focusSection = root.headerActions.length > 0 ? "header" : "dns"
      return
    }
    const onHeader = root.focusSection === "header"
    const next = (onHeader ? root.headerIndex : root.dnsIndex) + d
    if (next >= (onHeader ? root.headerActions.length : root.dnsProviders.length)) {
      if (root.hasWifi && root.wifiNetworks.length > 0) {
        root.focusSection = "wifi"
        if (root.selectedIndex < 0) root.selectedIndex = root.connectedIndex()
      }
    }
    else if (onHeader) root.headerIndex = Math.max(0, next)
    else root.dnsIndex = Math.max(0, next)
  }
  function press() {
    if (root.focusSection === "header") {
      const a = root.headerActions[root.headerIndex]
      if (a === "qr") { if (root.qrAvailable) root.summonQr(root.info.type !== "wifi") }
      else if (a === "speed") root.summonSpeedTest()
      else if (a === "toggle") root.toggleWifi()
    }
    else if (root.focusSection === "dns") root.setDns(root.dnsProviders[root.dnsIndex])
    else root.activateNetwork(root.wifiNetworks[root.selectedIndex])
  }
  // (while a passphrase field has focus it takes the keys itself)
  function handleKey(event) {
    switch (event.key) {
      case Qt.Key_Down: root.upDown(1); return true
      case Qt.Key_Up: root.upDown(-1); return true
      case Qt.Key_Left: root.leftRight(-1); return true
      case Qt.Key_Right: root.leftRight(1); return true
      case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space: root.press(); return true
      case Qt.Key_Delete: root.forgetSelected(); return true
      default: return false
    }
  }

  // ---- the look ----
  // teal = state (radio on, connected network, DNS in use); full white =
  // where the keys are; everything else dim white
  readonly property real notchWidth: 620
  readonly property color teal: IslandStyle.wifi
  readonly property color tealHi: Qt.lighter(IslandStyle.wifi, 1.15)
  readonly property color textHi: IslandStyle.text
  readonly property color textMid: IslandStyle.textDetail
  readonly property color textLow: IslandStyle.textFaint
  readonly property color failRed: "#ff6b6b"
  visible: root.opened
  implicitWidth: layout.width
  implicitHeight: layout.height

  // the line under the name: a playful phrase while connected
  readonly property var phrases: ["Wiring bits", "Handling packets", "Sorting frames", "Hauling bytes",
                                  "Routing crumbs", "Counting collisions", "Bending light"]
  property int phrase: 0
  readonly property bool online: root.info.type === "ethernet" || (root.info.type === "wifi" && !!root.connectedNetwork)
  Timer { interval: 2800; repeat: true; running: root.opened && root.online; onTriggered: phraseSwap.restart() }
  SequentialAnimation {
    id: phraseSwap
    PropertyAnimation { target: subtitle; property: "opacity"; to: 0.0; duration: 180; easing.type: Easing.OutQuad }
    ScriptAction { script: root.phrase = (root.phrase + 1) % root.phrases.length }
    PropertyAnimation { target: subtitle; property: "opacity"; to: 1.0; duration: 260; easing.type: Easing.InQuad }
  }
  onInfoChanged: if (!root.online) { phraseSwap.stop(); subtitle.opacity = 1.0 }

  Item {
    id: layout
    width: root.notchWidth - 32
    height: Math.max(leftCol.implicitHeight, 320)
    readonly property real half: Math.round(layout.width / 2)

    Column {
      id: leftCol
      x: 22
      width: layout.half - 44
      spacing: 12

      Column {
        width: parent.width
        spacing: 3
        Item {
          readonly property bool lit: root.nmReady && root.kind !== "disconnected"
          width: parent.width
          height: bigIcon.implicitHeight
          Loader {
            anchors.fill: bigIcon
            active: parent.lit
            sourceComponent: Glow { target: bigIcon; color: root.teal; strength: 0.8 }
          }
          Text {
            id: bigIcon
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: root.icon
            color: parent.lit ? root.tealHi : root.textHi
            opacity: root.nmReady ? 1.0 : 0.5
            font { family: IslandStyle.iconFont; pixelSize: IslandStyle.sizeHuge }
          }
        }
        Text {
          readonly property string name: root.info.type === "wifi" ? root.info.ssid || "Wi-Fi"
                                          : root.info.type === "ethernet" ? "Ethernet"
                                          : root.info.iface || (root.kind === "disconnected" ? "Disconnected" : "No connection")
          readonly property string speed: Net.linkSpeed(root.info)
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: speed !== "" ? name + " (" + speed + ")" : name
          color: root.textHi
          font { family: IslandStyle.font; pixelSize: IslandStyle.sizeTitle; weight: Font.DemiBold }
        }
        Text {
          id: subtitle
          visible: text !== ""
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: root.online ? root.phrases[root.phrase % root.phrases.length].toUpperCase()
                : (root.kind === "disconnected" ? "NOT CONNECTED" : "")
          color: root.textLow
          font { family: IslandStyle.font; pixelSize: 9; bold: true; letterSpacing: 1 }
        }
      }

      // icons; the one under the keys grows (a spring slides the growth along)
      Row {
        id: icons
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 24
        property real focusPos: root.headerIndex
        property real focusAmt: root.cursorActive && root.focusSection === "header" ? 1 : 0
        Behavior on focusPos { IslandSpring { epsilon: 0.002 } }
        Behavior on focusAmt { IslandSpring { epsilon: 0.002 } }
        Repeater {
          model: root.headerActions
          delegate: Item {
            id: action
            required property string modelData
            required property int index
            readonly property bool radioOn: Networking.wifiEnabled
            width: glyph.width
            height: glyph.height
            Text {
              id: glyph
              scale: 1 + 0.42 * Math.max(0, 1 - Math.abs(action.index - icons.focusPos)) * icons.focusAmt
              textFormat: Text.PlainText
              text: action.modelData === "qr" ? "\u{f0432}" : action.modelData === "speed" ? "\u{f04c5}"
                    : (action.radioOn ? "\u{f05a9}" : "\u{f05aa}")
              // radio: white on, dim off; QR dim without a Wi-Fi to share
              color: action.modelData === "toggle" ? (action.radioOn ? root.textHi : root.textLow)
                     : (action.modelData === "qr" && !root.qrAvailable ? root.textLow : root.textHi)
              font { family: IslandStyle.iconFont; pixelSize: 19 }
            }
            MouseArea {
              anchors { fill: parent; margins: -4 }
              cursorShape: Qt.PointingHandCursor
              onClicked: { root.focusSection = "header"; root.headerIndex = action.index; root.press() }
            }
          }
        }
      }

      Column {
        visible: !!root.info.iface
        width: parent.width
        spacing: 3
        Stat { label: "Ping"; value: Net.pingText(root.ping, root.hasPings); bad: root.loss > 0 }
        Stat { label: "Packet loss"; value: Net.lossText(root.loss, root.hasPings); bad: root.loss > 0 }
        Stat { label: "Receiving"; value: root.hasBytes ? Net.bytes(root.rxRate) + "/s" : "--" }
        Stat { label: "Sending"; value: root.hasBytes ? Net.bytes(root.txRate) + "/s" : "--" }
        Stat { label: "Downloaded"; value: root.hasBytes ? Net.bytes(parseFloat(root.info.rx_bytes || "0")) : "--" }
        Stat { label: "Uploaded"; value: root.hasBytes ? Net.bytes(parseFloat(root.info.tx_bytes || "0")) : "--" }
        Stat { label: "IP address"; value: root.info.ip || "--"; copyable: !!root.info.ip }
        Stat { label: "Gateway"; value: root.info.gateway || "--"; copyable: !!root.info.gateway }
      }

      Column {
        width: parent.width
        spacing: 6
        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: "DNS"
          color: root.textLow
          font { family: IslandStyle.font; pixelSize: 9; bold: true; letterSpacing: 1 }
        }
        Row {
          id: dnsRow
          width: parent.width
          Repeater {
            model: root.dnsProviders
            delegate: Item {
              id: provider
              required property string modelData
              required property int index
              readonly property bool inUse: root.dnsProvider === provider.modelData
              readonly property bool onKeys: root.cursorActive && root.focusSection === "dns" && root.dnsIndex === provider.index
              width: dnsRow.width / root.dnsProviders.length
              height: 22
              Text {
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: provider.modelData
                color: provider.inUse ? root.tealHi : (provider.onKeys ? root.textHi : root.textLow)
                font { family: IslandStyle.font; pixelSize: 11; weight: provider.inUse ? Font.DemiBold : Font.Medium }
              }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: { root.focusSection = "dns"; root.dnsIndex = provider.index; root.setDns(provider.modelData) }
              }
            }
          }
        }
      }
    }

    Rectangle {
      x: layout.half
      width: 1
      height: layout.height - 40
      anchors.verticalCenter: parent.verticalCenter
      color: "white"
      opacity: 0.1
    }

    // ---- the wheel ----
    Item {
      id: wheel
      x: layout.half + 12
      width: layout.width - layout.half - 12
      height: layout.height
      clip: true
      readonly property real rowH: 40
      readonly property int count: root.wifiNetworks.length
      readonly property int selPos: Math.max(0, Math.min(root.selectedIndex, wheel.count - 1))
      property bool anim: false
      property real pos: 0
      Behavior on pos { enabled: wheel.anim; WheelSpring {} }
      onSelPosChanged: wheel.pos = wheel.selPos
      Connections {
        target: root
        function onOpenedChanged() { if (root.opened) { wheel.anim = false; wheel.pos = wheel.selPos; wheel.anim = true } }
      }
      Component.onCompleted: { wheel.pos = wheel.selPos; wheel.anim = true }
      // rows step 46 px from the center, then 38 px each
      function yOf(d) { return Math.sign(d) * (46 * Math.min(Math.abs(d), 1) + 38 * Math.max(0, Math.abs(d) - 1)) }
      // "OTHER NETWORKS" needs 22 px above its first row; the gap slides away
      // as the wheel passes it, so the centered row stays centered
      readonly property int firstOther: root.wifiNetworks.findIndex(n => !n.known)
      function gapShift(i) {
        if (wheel.firstOther <= 0) return 0
        const t = Math.max(0, Math.min(1, wheel.pos - (wheel.firstOther - 1)))
        return (i >= wheel.firstOther ? 22 : 0) - t * 22
      }

      Repeater {
        model: root.wifiNetworks
        delegate: NetworkRow {}
      }

      Text {
        visible: wheel.count === 0
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: !Networking.wifiEnabled ? "Wi-Fi is off" : (root.scanning ? "Scanning…" : "No networks")
        color: root.textMid
        font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail }
      }

      Rectangle {
        z: 100; width: parent.width; height: 48; anchors.top: parent.top
        gradient: Gradient { GradientStop { position: 0.0; color: "#000000" } GradientStop { position: 1.0; color: "transparent" } }
      }
      Rectangle {
        z: 100; width: parent.width; height: 48; anchors.bottom: parent.bottom
        gradient: Gradient { GradientStop { position: 0.0; color: "transparent" } GradientStop { position: 1.0; color: "#000000" } }
      }
      WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        property real acc: 0
        onWheel: ev => {
          acc += ev.angleDelta.y
          if (Math.abs(acc) >= 120) { root.focusSection = "wifi"; root.upDown(acc > 0 ? -1 : 1); acc = 0 }
        }
      }

      // passphrase (and identity, for WPA-Enterprise) under the centered row
      Item {
        id: prompt
        z: 101
        readonly property var row: root.wifiNetworks[wheel.selPos]
        readonly property bool open: root.passwordSsid !== "" && !!prompt.row && root.passwordSsid === prompt.row.ssid
        readonly property bool enterprise: !!prompt.row && root.isEnterprise(prompt.row.security)
        visible: prompt.open
        x: 12
        y: wheel.height / 2 + wheel.rowH / 2 + 4
        width: parent.width - 24
        height: fields.implicitHeight + 12
        Rectangle { anchors.fill: parent; color: "#000000"; radius: IslandStyle.radiusButton; border { width: 1; color: Qt.rgba(1, 1, 1, 0.25) } }
        function submit() {
          if (!prompt.row || root.busy || root.passwordText.length === 0) return
          if (!prompt.enterprise) root.connectWithPassphrase(prompt.row.ssid, root.passwordText)
          else if (root.identityText.length > 0) root.connectEnterprise(prompt.row.ssid, root.identityText, root.passwordText)
        }
        onOpenChanged: if (prompt.open) Qt.callLater(() => (prompt.enterprise ? identity : passphrase).forceActiveFocus())
        Column {
          id: fields
          x: 10; y: 6
          width: parent.width - 20
          spacing: 6
          TextInput {
            id: identity
            visible: prompt.enterprise
            width: parent.width
            clip: true
            color: root.textHi
            font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail }
            text: prompt.open ? root.identityText : ""
            onTextChanged: if (prompt.open && text !== root.identityText) root.identityText = text
            Keys.onReturnPressed: passphrase.forceActiveFocus()
            Keys.onEscapePressed: root.closePassword()
            Text { visible: identity.text === ""; text: "Identity (user@domain)"; color: root.textLow; font: identity.font }
          }
          TextInput {
            id: passphrase
            width: parent.width
            clip: true
            echoMode: TextInput.Password
            color: root.textHi
            font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail }
            text: prompt.open ? root.passwordText : ""
            onTextChanged: if (prompt.open && text !== root.passwordText) root.passwordText = text
            Keys.onReturnPressed: prompt.submit()
            Keys.onEscapePressed: root.closePassword()
            Text {
              visible: passphrase.text === ""
              text: root.busy ? "Connecting…" : (root.failedSsid !== "" ? root.failure || "Wrong password" : "Passphrase — Enter to connect")
              color: root.failedSsid !== "" ? root.failRed : root.textLow
              font: passphrase.font
            }
          }
        }
      }
    }
  }

  // one line of the stats; IP and gateway copy on click
  component Stat: Item {
    id: stat
    property string label: ""
    property string value: ""
    property bool bad: false
    property bool copyable: false
    width: parent.width
    height: 15
    Text {
      anchors { left: parent.left; verticalCenter: parent.verticalCenter }
      textFormat: Text.PlainText
      text: stat.label
      color: root.textMid
      font { family: IslandStyle.font; pixelSize: IslandStyle.sizeSmall }
    }
    Text {
      id: statValue
      anchors { right: parent.right; verticalCenter: parent.verticalCenter }
      textFormat: Text.PlainText
      text: stat.value
      color: stat.bad ? root.failRed : root.textHi
      font { family: IslandStyle.font; pixelSize: IslandStyle.sizeSmall }
      MouseArea {
        anchors { fill: parent; margins: -4 }
        enabled: stat.copyable
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.copy(statValue.text)
      }
    }
  }

  // one row of the wheel
  component NetworkRow: Item {
    id: row
    required property var modelData
    required property int index
    readonly property var net: row.modelData
    readonly property bool connected: row.net.connected
    readonly property bool prot: root.isProtected(row.net.security)
    readonly property bool working: root.busy && root.actionSsid === row.net.ssid
    readonly property bool failedHere: root.failure !== "" && root.failedSsid === row.net.ssid
    readonly property real d: row.index - wheel.pos
    readonly property real ad: Math.abs(row.d)
    readonly property bool onKeys: row.ad < 0.5 && root.focusSection === "wifi"
    readonly property string section: Net.sectionTitle(root.wifiNetworks, row.index)
    readonly property string status: row.working ? (root.actionKind === "connect" ? "Connecting…" : root.actionKind === "disconnect" ? "Disconnecting…" : "Forgetting…")
                                     : row.failedHere ? root.failure || "Failed"
                                     : row.connected ? "Connected" : row.net.known ? "Saved" : (row.prot ? "" : "Open")

    // the live network: its failures and state changes end the running action
    Connections {
      target: root.networkNamed(row.net.ssid)
      function onConnectionFailed(reason) {
        const ours = root.actionKind === "connect" && root.actionSsid === row.net.ssid
        root.failed(root.networkNamed(row.net.ssid), reason)
        if (ours && root.asksAgain(reason, row.prot)) root.askPassword(row.net.ssid)
      }
      function onConnectedChanged() { root.checkDone(root.networkNamed(row.net.ssid)) }
      function onKnownChanged() { root.checkDone(root.networkNamed(row.net.ssid)) }
      function onStateChangingChanged() { root.checkDone(root.networkNamed(row.net.ssid)) }
    }

    visible: row.ad < 3.4
    width: wheel.width
    height: wheel.rowH
    y: wheel.height / 2 - wheel.rowH / 2 + wheel.yOf(row.d) + wheel.gapShift(row.index)
    scale: 1 - 0.12 * Math.min(row.ad, 1) - 0.08 * Math.max(0, Math.min(row.ad - 1, 1.6))
    opacity: 1 - 0.25 * Math.min(row.ad, 2.6)

    Text {
      visible: row.section !== ""
      anchors { bottom: parent.top; bottomMargin: 1; horizontalCenter: parent.horizontalCenter }
      textFormat: Text.PlainText
      text: row.section
      color: root.textLow
      font { family: IslandStyle.font; pixelSize: 9; bold: true; letterSpacing: 1 }
    }
    // These two glows anchor to items inside `body`, which Qt refuses
    // ("Cannot anchor to an item that isn't a parent or sibling"), so they
    // sit at the row's corner. Kept on purpose: this is the intended look.
    Loader {
      anchors.fill: sig
      active: row.connected
      sourceComponent: Glow { target: sig; color: root.teal; strength: 1 }
    }
    Loader {
      anchors.fill: names
      active: row.onKeys
      sourceComponent: Glow { target: names; color: "white"; strength: 0.35 }
    }
    Item {
      id: body
      anchors.fill: parent
      Text {
        id: sig
        anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
        width: 28
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: Net.wifiIcon(row.net.signal)
        color: row.connected ? root.tealHi : root.textLow
        font { family: IslandStyle.iconFont; pixelSize: IslandStyle.sizeTitle }
      }
      Column {
        id: names
        anchors { left: sig.right; leftMargin: 8; right: lock.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
        spacing: 1
        Text {
          width: parent.width
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: row.net.ssid || "Hidden"
          color: row.connected || row.onKeys ? root.textHi : root.textMid
          font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; weight: row.connected || row.onKeys ? Font.DemiBold : Font.Medium }
        }
        Text {
          visible: text !== ""
          width: parent.width
          textFormat: Text.PlainText
          elide: Text.ElideRight
          text: row.status
          color: row.failedHere ? root.failRed : root.textLow
          font { family: IslandStyle.font; pixelSize: 9 }
        }
      }
      Text {
        id: lock
        visible: row.prot
        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        width: 16
        textFormat: Text.PlainText
        text: "\u{f033e}"
        color: root.textLow
        font { family: IslandStyle.iconFont; pixelSize: IslandStyle.sizeDetail }
      }
    }
    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        root.focusSection = "wifi"
        if (row.ad < 0.5) root.activateNetwork(row.net)
        else root.selectedIndex = row.index
      }
    }
  }
}
