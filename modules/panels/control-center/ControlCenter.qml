import QtQuick 6.11
import QtQuick.Effects
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Services.Pipewire
import Quickshell.Services.SystemTray
import Quickshell.Io
import Quickshell.Widgets
import "../../../Island"

// Control center: same language as the Morpher menu, no boxes, the selected
// thing glows. Three rows, top to bottom:
//   0  Wi-Fi · Battery · Bluetooth · Volume: name + value line.
//      Enter/click = on/off toggle (battery: nothing yet). Right-click = the
//      detail page (drill-in).
//   1  every other icon (weather, agents, indicators, display, menu, tray) on
//      ONE line, a horizontal circular wheel like the wallpaper picker.
//   2  notifications as a vertical wheel like the menu's. Enter = open
//      (default action), Delete/Backspace or right-click = dismiss.
// No volume/brightness sliders: the OSD covers them.
Item {
  id: root
  required property var panel        // the NotchWindow
  required property var notchData    // shared NotchData instance
  required property var registry     // barWidgetRegistry

  visible: root.panel.expanded
  opacity: root.panel.expanded ? 1 : 0
  Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

  width: parent ? parent.width : 448
  // no notifications = no notification row at all
  implicitHeight: topRow.height + root.rowGap + iconWheel.height + (root.notifCount > 0 ? root.rowGap + notifWheel.height : 0)

  // ---- tunables ----
  readonly property real rowGap: 10
  readonly property color accent: ThemeColors.notchAccent
  readonly property color accentHi: Qt.lighter(ThemeColors.notchAccent, 1.25)
  // No theme accent in the control center. Top row = each submenu's own
  // color; middle + bottom rows = plain white, no glow.
  readonly property var topTints: [IslandStyle.wifi, IslandStyle.good, IslandStyle.bluetooth, IslandStyle.audio]   // Wi-Fi, Battery, BT, Volume
  readonly property color textHi: "white"
  readonly property color textMid: IslandStyle.textDetail
  readonly property color textLow: IslandStyle.textFaint

  // ---- external summon bridge (Notch.qml bar.* contract) ----
  function drillIdFor(id) {
    switch (String(id)) {
      case "core.audio": case "morpher.audio": return "morpher.audio"
      case "core.network": case "morpher.network": return "morpher.network"
      case "core.bluetooth": case "morpher.bluetooth": return "morpher.bluetooth"
      case "core.power": case "morpher.power": return "morpher.power"
      case "core.monitor": case "morpher.monitor": return "morpher.monitor"
      case "core.weather": case "morpher.weather": return "morpher.weather"
      case "core.agents": case "morpher.agents": return "morpher.agents"
      default: return ""
    }
  }
  function openWidget(id) { const d = root.drillIdFor(id); if (!d) return false; root.panel.openDrillIn(d); return true }
  function closeWidget(id) { if (root.drillIdFor(id)) root.panel.closeDrillIn() }
  function isWidgetOpen(id) { const d = root.drillIdFor(id); return d !== "" && root.panel.drillInWidgetId === d }

  // ---- focus: one row at a time, each row keeps its own selection ----
  property int focusRow: 0
  property int topIndex: 0
  property int iconSel: 0     // index into shownIcons
  property int notifSel: 0
  function resetCursor() { root.focusRow = 0; root.topIndex = 0; root.notifSel = 0 }
  onVisibleChanged: { if (!root.visible) root.resetCursor(); else root.readRadios() }

  // ======================= row 0: the four main items =======================
  readonly property real maxVolume: 2.0
  function toggleTop(i) {
    switch (i) {
      case 0: root.setWifi(root.wifiBlocked); break
      case 1: break // battery: nothing yet
      case 2: root.setBluetooth(!root.btOn); break
      case 3: if (Pipewire.defaultAudioSink) Pipewire.defaultAudioSink.audio.muted = !Pipewire.defaultAudioSink.audio.muted; break
    }
  }
  readonly property var topItems: [
    { name: "Wi-Fi", glyph: root.notchData.wifi.text, drill: "morpher.network",
      value: root.wifiBlocked ? "Off" : (root.notchData.wifi.ssid || (root.wifiSettling ? "Connecting…" : "On")),
      on: !root.wifiBlocked },
    { name: "Battery", glyph: root.notchData.battery.text, drill: "morpher.power",
      value: Math.round(root.notchData.battery.pct) + "%" + (root.notchData.battery.charging ? " · charging" : ""), on: true },
    { name: "Bluetooth", glyph: root.notchData.bluetooth.text, drill: "morpher.bluetooth",
      value: (function() {
        const dev = (Bluetooth.defaultAdapter?.devices?.values ?? []).find(d => d.connected)
        return root.btOn ? (dev ? dev.name : "On") : (root.btSettling ? "Turning on…" : "Off")
      })(), on: root.btOn },
    { name: "Volume", glyph: root.notchData.audio.text, drill: "morpher.audio",
      value: root.notchData.audio.muted ? "Muted" : Math.round(root.notchData.audio.volumeLevel * 100) + "%", on: !root.notchData.audio.muted }
  ]

  // ---- radios: real on/off state comes from rfkill.
  // Wi-Fi: explicit block/unblock (not "toggle"), then re-poll the SSID for a
  // while: NetworkManager needs a few seconds to reconnect and NotchData only
  // polls every 15 s. Bluetooth: if rfkill soft-blocks it, BlueZ refuses to
  // power the adapter ("blocked by rfkill"), so unblock first, then enable.
  property bool wifiBlocked: false
  property bool btBlocked: false
  property bool wifiSettling: false
  property bool btSettling: false
  readonly property bool btOn: !root.btBlocked && !!Bluetooth.defaultAdapter && Bluetooth.defaultAdapter.enabled
  function readRadios() { radioProc.running = true }
  Component.onCompleted: root.readRadios()
  Process {
    id: radioProc
    command: ["rfkill", "-n", "-o", "TYPE,SOFT"]
    running: false
    stdout: SplitParser {
      onRead: data => {
        const f = data.trim().split(/\s+/)
        if (f.length < 2) return
        if (f[0] === "wlan") root.wifiBlocked = f[1] === "blocked"
        else if (f[0] === "bluetooth") root.btBlocked = f[1] === "blocked"
      }
    }
  }
  Process { id: radioCmd; running: false; onExited: { root.readRadios(); root.radioDone() } }
  property var radioDone: function() {}
  function setWifi(on) {
    root.wifiBlocked = !on                      // optimistic, corrected by readRadios
    root.notchData.wifi.ssid = ""
    root.notchData.wifi.signalStrength = 0
    root.wifiSettling = on
    root.radioDone = function() { wifiPoll.tries = 0; wifiPoll.restart() }
    radioCmd.command = ["rfkill", on ? "unblock" : "block", "wifi"]
    radioCmd.running = true
  }
  Timer {
    id: wifiPoll
    property int tries: 0
    interval: 1500; repeat: true
    onTriggered: {
      wifiPoll.tries++
      root.notchData.wifi.recheck()
      if (wifiPoll.tries >= 10 || (wifiPoll.tries >= 2 && root.notchData.wifi.ssid !== "")) { wifiPoll.stop(); root.wifiSettling = false }
    }
  }
  function setBluetooth(on) {
    if (!on) {
      if (Bluetooth.defaultAdapter) Bluetooth.defaultAdapter.enabled = false
      return
    }
    if (root.btBlocked) {
      root.btSettling = true
      root.radioDone = function() { btEnable.restart() }
      radioCmd.command = ["rfkill", "unblock", "bluetooth"]
      radioCmd.running = true
    } else if (Bluetooth.defaultAdapter) {
      Bluetooth.defaultAdapter.enabled = true
    }
  }
  // the adapter needs a moment after the unblock before it accepts power-on
  Timer {
    id: btEnable
    property int tries: 0
    interval: 600; repeat: true
    onRunningChanged: if (running) btEnable.tries = 0
    onTriggered: {
      btEnable.tries++
      if (Bluetooth.defaultAdapter && !root.btBlocked) Bluetooth.defaultAdapter.enabled = true
      if (root.btOn || btEnable.tries >= 8) { btEnable.stop(); root.btSettling = false }
    }
  }

  Row {
    id: topRow
    width: root.width
    height: 52
    // selection = workspace-pill motion: spring focus
    // position, the item under it grows, growth flows to the next one.
    property real focusPos: root.topIndex
    property real focusAmt: root.focusRow === 0 ? 1 : 0
    Behavior on focusPos { IslandSpring { epsilon: 0.002 } }
    Behavior on focusAmt { IslandSpring { epsilon: 0.002 } }
    function weight(i) { return Math.max(0, 1 - Math.abs(i - topRow.focusPos)) * topRow.focusAmt }
    Repeater {
      model: root.topItems
      delegate: Item {
        id: topCell
        required property var modelData
        required property int index
        readonly property bool selected: root.topIndex === topCell.index
        readonly property color tint: root.topTints[topCell.index] || root.accent
        readonly property color tintHi: Qt.lighter(topCell.tint, 1.2)
        // glow = STATE (on / open), not selection; off / muted = no glow
        readonly property bool isOn: !!topCell.modelData.on
        scale: 1 + 0.16 * topRow.weight(topCell.index)   // glow scales with it (no ghost)
        width: root.width / 4
        height: topRow.height
        opacity: topCell.modelData.on ? 1 : 0.42
        Behavior on opacity { NumberAnimation { duration: 160 } }

        Loader {
          anchors.fill: topBody
          active: topCell.isOn
          sourceComponent: Glow { target: topBody; color: topCell.tint; strength: 0.7 }
        }
        Item {
          id: topBody
          anchors.fill: parent
          Column {
            anchors.centerIn: parent
            spacing: 3
            Row {
              anchors.horizontalCenter: parent.horizontalCenter
              spacing: 6
              Text {
                textFormat: Text.PlainText
                text: topCell.modelData.glyph
                color: topCell.tint
                font.family: IslandStyle.iconFont
                font.pixelSize: 15
                anchors.verticalCenter: parent.verticalCenter
              }
              Text {
                textFormat: Text.PlainText
                text: topCell.modelData.name
                color: topCell.tint
                font.family: IslandStyle.font
                font.pixelSize: 14
                font.weight: Font.DemiBold
                anchors.verticalCenter: parent.verticalCenter
              }
            }
            Text {
              anchors.horizontalCenter: parent.horizontalCenter
              width: topCell.width - 12
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: topCell.modelData.value
              color: root.textMid
              font.family: IslandStyle.font
              font.pixelSize: IslandStyle.sizeSmall
              elide: Text.ElideRight
            }
          }
        }
        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          cursorShape: Qt.PointingHandCursor
          // click = open the submenu, right-click = quick on/off
          onClicked: (ev) => {
            root.focusRow = 0; root.topIndex = topCell.index
            if (ev.button === Qt.RightButton) root.toggleTop(topCell.index)
            else root.panel.openDrillIn(topCell.modelData.drill)
          }
        }
      }
    }
  }

  // ===================== row 1: horizontal icon wheel =======================
  // Every icon is a WheelSlot holding its real widget (StatusRow = the native
  // bar widget, tray icon, menu button). Slots with nothing to show right now
  // (keyboard layout with one layout, no pending update) drop out of the
  // wheel. The slot is tinted to the accent (MultiEffect colorization) and
  // glows; distance from the center shrinks + fades it.
  component WheelSlot: Item {
    id: ws
    property string label: ""
    property bool on: true            // dims "off" toggles a bit
    property var activateFn: null
    property bool hasContent: true
    default property alias content: inner.data
    function activate() { if (typeof ws.activateFn === "function") ws.activateFn() }

    readonly property int pos: root.shownIcons.indexOf(ws)
    readonly property real d: ws.pos < 0 ? 99 : iconWheel.offsetOf(ws.pos)
    readonly property real ad: Math.abs(ws.d)
    readonly property real focusT: Math.max(0, 1 - ws.ad * 1.4) * (root.focusRow === 1 ? 1 : 0.35)
    visible: true                      // must stay visible: NativeWidgetHost's Loader needs it
    opacity: ws.pos < 0 || ws.ad > iconWheel.visibleReach ? 0 : (1 - 0.3 * Math.min(ws.ad, 2.6)) * (ws.on ? 1 : 0.5)
    enabled: ws.pos >= 0 && ws.ad < iconWheel.visibleReach
    width: 56; height: 48
    x: iconWheel.width / 2 - width / 2 + iconWheel.xOf(ws.d)
    y: iconWheel.iconCenterY - height / 2
    scale: iconWheel.scaleOf(ws.d)

    Item {
      id: tinted
      anchors.fill: parent
      layer.enabled: true
      layer.effect: MultiEffect {
        colorization: 1.0
        colorizationColor: "white"
        brightness: 0.15
      }
      Item {
        id: inner
        anchors.centerIn: parent
        width: 32; height: 32
        scale: 1.75
      }
    }
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton
      cursorShape: Qt.PointingHandCursor
      onClicked: {
        root.focusRow = 1
        if (ws.ad < 0.5) ws.activate()
        else root.iconSel = ws.pos
      }
    }
  }

  // which slots are in the wheel right now (order = this list's order)
  readonly property var fixedSlots: [slotWeather, slotAgents, slotKeyboard, slotUpdate, slotRec, slotReminder,
    slotNight, slotDnd, slotAwake, slotDisplay, slotMenu]
  readonly property var shownIcons: {
    const out = []
    for (let i = 0; i < root.fixedSlots.length; i++) if (root.fixedSlots[i].hasContent) out.push(root.fixedSlots[i])
    for (let j = 0; j < trayRepeater.count; j++) { const t = trayRepeater.itemAt(j); if (t) out.push(t) }
    return out
  }
  onShownIconsChanged: if (root.iconSel >= root.shownIcons.length) root.iconSel = Math.max(0, root.shownIcons.length - 1)

  Item {
    id: iconWheel
    anchors.top: topRow.bottom
    anchors.topMargin: root.rowGap
    width: root.width
    height: 78
    clip: true

    readonly property real iconCenterY: 28
    readonly property real step1: 66
    readonly property real step2: 54
    readonly property real visibleReach: 3.6
    readonly property int count: root.shownIcons.length
    readonly property bool circular: iconWheel.count >= 6
    property bool anim: false
    property real target: 0
    property real pos: 0
    Behavior on pos { enabled: iconWheel.anim; WheelSpring {} }
    function snap() { iconWheel.anim = false; iconWheel.target = root.iconSel; iconWheel.pos = root.iconSel; iconWheel.anim = true }
    function follow() {
      const n = iconWheel.count
      if (n === 0) return
      if (!iconWheel.circular) { iconWheel.target = root.iconSel; iconWheel.pos = iconWheel.target; return }
      const cur = ((Math.round(iconWheel.target) % n) + n) % n
      let dd = root.iconSel - cur
      if (dd > n / 2) dd -= n
      if (dd < -n / 2) dd += n
      iconWheel.target += dd
      iconWheel.pos = iconWheel.target
    }
    Connections { target: root; function onIconSelChanged() { root.visible ? iconWheel.follow() : iconWheel.snap() } }
    Connections { target: root; function onVisibleChanged() { if (root.visible) iconWheel.snap() } }
    function offsetOf(i) {
      const raw = i - iconWheel.pos
      if (!iconWheel.circular) return raw
      const n = iconWheel.count
      return raw - n * Math.round(raw / n)
    }
    function xOf(d) {
      const a = Math.abs(d)
      return Math.sign(d) * (iconWheel.step1 * Math.min(a, 1) + iconWheel.step2 * Math.max(0, a - 1))
    }
    function scaleOf(d) {
      const a = Math.abs(d)
      return 1.0 - 0.3 * Math.min(a, 1) - 0.12 * Math.max(0, Math.min(a - 1, 2))
    }

    WheelSlot {
      id: slotWeather; label: "Weather"; hasContent: rowWeather.hasContent; activateFn: () => root.panel.openDrillIn("morpher.weather")
      StatusRow { id: rowWeather; anchors.centerIn: parent; gap: 0; slotWidth: 32; slotHeight: 20; registry: root.registry; widgetId: "morpher.weather"; barBridge: root.panel }
    }
    WheelSlot {
      id: slotAgents; label: "Agents"; hasContent: rowAgents.hasContent; activateFn: () => root.panel.openDrillIn("morpher.agents")
      StatusRow { id: rowAgents; anchors.centerIn: parent; gap: 0; slotWidth: 32; slotHeight: 20; registry: root.registry; widgetId: "morpher.agents"; barBridge: root.panel }
    }
    WheelSlot {
      id: slotKeyboard; label: "Keyboard layout"; hasContent: rowKeyboard.hasContent; activateFn: () => rowKeyboard.activate()
      StatusRow { id: rowKeyboard; anchors.centerIn: parent; gap: 0; slotWidth: 32; registry: root.registry; widgetId: "morpher.keyboard-layout"; barBridge: root.panel }
    }
    WheelSlot {
      id: slotUpdate; label: "System update"; hasContent: rowUpdate.hasContent; activateFn: () => rowUpdate.activate()
      StatusRow { id: rowUpdate; anchors.centerIn: parent; gap: 0; registry: root.registry; widgetId: "morpher.system-update"; barBridge: root.panel }
    }
    WheelSlot {
      id: slotRec; label: "Screen recording"; hasContent: rowRec.hasContent; activateFn: () => rowRec.activate()
      StatusRow { id: rowRec; anchors.centerIn: parent; gap: 0; registry: root.registry; widgetId: "morpher.indicators"; barBridge: root.panel; settings: ({ items: ["ScreenRecording"], alwaysShow: true }) }
    }
    WheelSlot {
      id: slotReminder; label: "Reminders"; hasContent: rowReminder.hasContent; activateFn: () => rowReminder.activate()
      StatusRow { id: rowReminder; anchors.centerIn: parent; gap: 0; registry: root.registry; widgetId: "morpher.indicators"; barBridge: root.panel; settings: ({ items: ["Reminder"], alwaysShow: true }) }
    }
    WheelSlot {
      id: slotNight; label: "Night light"; hasContent: rowNight.hasContent; activateFn: () => rowNight.activate()
      StatusRow { id: rowNight; anchors.centerIn: parent; gap: 0; registry: root.registry; widgetId: "morpher.indicators"; barBridge: root.panel; settings: ({ items: ["NightLight"], alwaysShow: true }) }
    }
    WheelSlot {
      id: slotDnd
      readonly property bool dndOn: !!(root.panel.notifService && root.panel.notifService.doNotDisturb)
      label: "Do not disturb · " + (dndOn ? "On" : "Off"); on: dndOn; hasContent: rowDnd.hasContent
      // Dnd.qml looks up the disabled "core.notifications" — use our clone's
      // service directly (see StatusRow visualOverride notes)
      activateFn: function() {
        if (!root.panel.notifService) return
        const wasOn = root.panel.notifService.doNotDisturb
        root.panel.notifService.setDoNotDisturb(!wasOn)
        root.panel.showConfirmation("Do Not Disturb: " + (!wasOn ? "On" : "Off"))
      }
      StatusRow {
        id: rowDnd; anchors.centerIn: parent; gap: 0; registry: root.registry; widgetId: "morpher.indicators"; barBridge: root.panel
        settings: ({ items: ["Dnd"], alwaysShow: true })
        visualOverride: ({ glyph: "󰂛", active: true })
      }
    }
    WheelSlot {
      id: slotAwake
      readonly property var idleService: root.panel.shell ? root.panel.shell.firstPartyServiceFor("core.idle") : null
      readonly property bool awakeOn: !!(slotAwake.idleService && slotAwake.idleService.stayAwake)
      label: "Stay awake · " + (awakeOn ? "On" : "Off"); on: awakeOn; hasContent: rowAwake.hasContent
      activateFn: function() {
        const svc = slotAwake.idleService
        if (!svc) return
        const wasAwake = svc.stayAwake
        svc.setIdleEnabled(wasAwake)   // setIdleEnabled(true) = allow idle = stay-awake OFF
        root.panel.showConfirmation("Stay Awake: " + (!wasAwake ? "On" : "Off"))
      }
      StatusRow { id: rowAwake; anchors.centerIn: parent; gap: 0; registry: root.registry; widgetId: "morpher.indicators"; barBridge: root.panel; settings: ({ items: ["StayAwake"], alwaysShow: true }) }
    }
    WheelSlot {
      id: slotDisplay; label: "Display"; hasContent: rowDisplay.hasContent; activateFn: () => root.panel.openDrillIn("morpher.monitor")
      StatusRow { id: rowDisplay; anchors.centerIn: parent; gap: 0; registry: root.registry; widgetId: "morpher.monitor"; barBridge: root.panel }
    }
    // Morpher main menu (same as SUPER+SPACE): a mouse way in when Hyprland
    // keybinds are dead. Collapse first, open after it settles.
    WheelSlot {
      // hidden: the menu opens from the clock click and SUPER+SPACE.
      // Set hasContent: true to bring it back.
      id: slotMenu; label: "Morpher menu"; hasContent: false
      activateFn: function() { if (root.panel.expanded) root.panel.toggleExpanded(); menuDelay.restart() }
      Timer { id: menuDelay; interval: 200; onTriggered: menuProc.running = true }
      Process { id: menuProc; command: ["morpher-menu", "summon", "root"] }
      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: ""
        color: "white"
        font.family: IslandStyle.iconFont
        font.pixelSize: 14
      }
    }
    Repeater {
      id: trayRepeater
      model: SystemTray.items
      delegate: WheelSlot {
        id: traySlot
        required property var modelData
        label: traySlot.modelData.title || traySlot.modelData.id || "Tray"
        activateFn: function() {
          if (traySlot.modelData.hasMenu) root.panel.openTrayMenu(traySlot.modelData)
          else traySlot.modelData.activate()
        }
        IconImage {
          anchors.centerIn: parent
          width: 16; height: 16
          source: traySlot.modelData.icon
          asynchronous: true
        }
      }
    }

    // name of the centered icon
    Text {
      id: iconLabel
      anchors.horizontalCenter: parent.horizontalCenter
      y: iconWheel.iconCenterY + 28
      width: parent.width - 40
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      readonly property var cur: root.shownIcons[root.iconSel]
      text: cur ? cur.label : ""
      color: root.focusRow === 1 ? root.textHi : root.textMid
      font.family: IslandStyle.font
      font.pixelSize: 11
      font.weight: Font.Medium
      elide: Text.ElideRight
    }

    // soft side fades (panel is pure black)
    Rectangle {
      z: 100; width: 56; height: parent.height; anchors.left: parent.left
      gradient: Gradient { orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "#000000" } GradientStop { position: 1.0; color: "transparent" } }
    }
    Rectangle {
      z: 100; width: 56; height: parent.height; anchors.right: parent.right
      gradient: Gradient { orientation: Gradient.Horizontal
        GradientStop { position: 0.0; color: "transparent" } GradientStop { position: 1.0; color: "#000000" } }
    }
    WheelHandler {
      acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
      property real acc: 0
      onWheel: (ev) => {
        acc += ev.angleDelta.y + ev.angleDelta.x
        if (Math.abs(acc) >= 120) { root.focusRow = 1; root.moveIcon(acc > 0 ? -1 : 1); acc = 0 }
      }
    }
  }
  function moveIcon(delta) {
    const n = root.shownIcons.length
    if (n === 0) return
    let next = root.iconSel + delta
    if (iconWheel.circular) next = ((next % n) + n) % n
    else next = Math.max(0, Math.min(n - 1, next))
    root.iconSel = next
  }

  // ==================== row 2: notification wheel ===========================
  readonly property var notifService: root.panel ? root.panel.notifService : null
  readonly property var notifModel: root.notifService ? root.notifService.popupModel : null
  readonly property int notifCount: root.notifModel ? root.notifModel.count : 0
  onNotifCountChanged: {
    if (root.notifSel >= root.notifCount) root.notifSel = Math.max(0, root.notifCount - 1)
    if (root.notifCount === 0 && root.focusRow === 2) root.focusRow = 1
  }
  function iconSource(n) {
    if (!n) return ""
    if (n.image) return n.image
    if (n.appIcon) return Quickshell.iconPath(n.appIcon, "")
    return ""
  }
  function openNotif(i) {
    if (!root.notifModel || i < 0 || i >= root.notifCount) return
    const r = root.notifModel.get(i)
    const entry = { originalId: r.originalId, timestamp: r.timestamp, execArgv: r.execArgv }
    const acts = root.panel.preview.actionsOf(entry)
    if (acts.length > 0 && acts[0].identifier === "default") {
      root.panel.preview.invoke(entry, "default")
      if (root.panel.expanded) root.panel.toggleExpanded()
    } else {
      root.panel.showConfirmation("Nothing to open")
    }
  }
  function dismissNotif(i) {
    if (!root.notifService || i < 0 || i >= root.notifCount) return
    root.notifService.dismissPopup(i)
  }

  Item {
    id: notifWheel
    visible: root.notifCount > 0
    anchors.top: iconWheel.bottom
    anchors.topMargin: root.rowGap
    width: root.width
    height: 150
    clip: true

    readonly property real rowH: 44
    readonly property real step1: 48
    readonly property real step2: 40
    readonly property real visibleReach: 2.2
    property bool anim: false
    property real pos: 0
    Behavior on pos { enabled: notifWheel.anim; WheelSpring {} }
    Connections { target: root; function onNotifSelChanged() { notifWheel.pos = root.notifSel } }
    Connections { target: root; function onVisibleChanged() { if (root.visible) { notifWheel.anim = false; notifWheel.pos = root.notifSel; notifWheel.anim = true } } }
    function yOf(d) {
      const a = Math.abs(d)
      return Math.sign(d) * (notifWheel.step1 * Math.min(a, 1) + notifWheel.step2 * Math.max(0, a - 1))
    }

    Repeater {
      model: root.notifModel
      delegate: Item {
        id: nrow
        required property int index
        required property string app
        required property string appIcon
        required property string summary
        required property string body
        required property string image
        readonly property real d: nrow.index - notifWheel.pos
        readonly property real ad: Math.abs(nrow.d)
        readonly property real focusT: Math.max(0, 1 - nrow.ad * 1.4) * (root.focusRow === 2 ? 1 : 0.35)
        readonly property string iconSrc: root.iconSource(nrow)
        visible: nrow.ad < notifWheel.visibleReach
        width: notifWheel.width - 40
        x: 20
        height: notifWheel.rowH
        y: notifWheel.height / 2 - notifWheel.rowH / 2 + notifWheel.yOf(nrow.d)
        scale: 1 - 0.12 * Math.min(nrow.ad, 1) - 0.08 * Math.max(0, Math.min(nrow.ad - 1, 1.2))
        opacity: 1 - 0.38 * Math.min(nrow.ad, 2.2)

        Item {
          id: nbody
          anchors.fill: parent
          Item {
            id: nicon
            width: 22; height: 22
            anchors.left: parent.left
            anchors.leftMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            visible: nrow.iconSrc !== ""
            IconImage { id: nimg; anchors.fill: parent; source: nrow.iconSrc; asynchronous: true; visible: false }
            MultiEffect { anchors.fill: nimg; source: nimg; colorization: 1.0; colorizationColor: "white"; brightness: 0.15 }
          }
          Column {
            anchors.left: parent.left
            anchors.leftMargin: 36
            anchors.right: parent.right
            anchors.rightMargin: 36
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            Text {
              width: parent.width
              horizontalAlignment: Text.AlignHCenter
              textFormat: Text.PlainText
              text: (nrow.app || "Notification") + (nrow.summary ? " · " + nrow.summary : "")
              color: nrow.ad < 0.5 ? root.textHi : root.textMid
              font.family: IslandStyle.font
              font.pixelSize: IslandStyle.sizeNormal
              font.weight: nrow.ad < 0.5 ? Font.DemiBold : Font.Medium
              elide: Text.ElideRight
            }
            Text {
              visible: text.length > 0
              width: parent.width
              textFormat: Text.PlainText
              horizontalAlignment: Text.AlignHCenter
              text: String(nrow.body || "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ")
              color: root.textLow
              font.family: IslandStyle.font
              font.pixelSize: IslandStyle.sizeSmall
              elide: Text.ElideRight
            }
          }
        }
        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          cursorShape: Qt.PointingHandCursor
          onClicked: (ev) => {
            root.focusRow = 2
            if (ev.button === Qt.RightButton) { root.notifSel = nrow.index; root.dismissNotif(nrow.index); return }
            if (nrow.ad < 0.5) root.openNotif(nrow.index)
            else root.notifSel = nrow.index
          }
        }
      }
    }

    Text {
      visible: root.notifCount === 0
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: "No notifications"
      color: root.textLow
      font.family: IslandStyle.font
      font.pixelSize: IslandStyle.sizeDetail
    }

    Rectangle {
      z: 100; width: parent.width; height: 34; anchors.top: parent.top
      gradient: Gradient { GradientStop { position: 0.0; color: "#000000" } GradientStop { position: 1.0; color: "transparent" } }
    }
    Rectangle {
      z: 100; width: parent.width; height: 34; anchors.bottom: parent.bottom
      gradient: Gradient { GradientStop { position: 0.0; color: "transparent" } GradientStop { position: 1.0; color: "#000000" } }
    }
    WheelHandler {
      acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
      property real acc: 0
      onWheel: (ev) => {
        acc += ev.angleDelta.y
        if (Math.abs(acc) >= 120 && root.notifCount > 0) {
          root.focusRow = 2
          root.notifSel = Math.max(0, Math.min(root.notifCount - 1, root.notifSel + (acc > 0 ? -1 : 1)))
          acc = 0
        }
      }
    }
  }

  // ============================== keys =====================================
  function handleKey(event) {
    switch (event.key) {
      case Qt.Key_Up:
        if (root.focusRow === 2 && root.notifSel > 0) root.notifSel--
        else root.focusRow = Math.max(0, root.focusRow - 1)
        return true
      case Qt.Key_Down:
        if (root.focusRow === 2) { if (root.notifSel < root.notifCount - 1) root.notifSel++ }
        else if (root.focusRow === 1) { if (root.notifCount > 0) root.focusRow = 2 }
        else root.focusRow = 1
        return true
      case Qt.Key_Left:
        if (root.focusRow === 0) root.topIndex = Math.max(0, root.topIndex - 1)
        else if (root.focusRow === 1) root.moveIcon(-1)
        return true
      case Qt.Key_Right:
        if (root.focusRow === 0) root.topIndex = Math.min(3, root.topIndex + 1)
        else if (root.focusRow === 1) root.moveIcon(1)
        return true
      case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Space:
        // top row: Enter = submenu, Space = quick on/off
        if (root.focusRow === 0) {
          if (event.key === Qt.Key_Space) root.toggleTop(root.topIndex)
          else root.panel.openDrillIn(root.topItems[root.topIndex].drill)
        }
        else if (root.focusRow === 1) { const s = root.shownIcons[root.iconSel]; if (s) s.activate() }
        else root.openNotif(root.notifSel)
        return true
      case Qt.Key_Delete: case Qt.Key_Backspace:
        if (root.focusRow === 2) { root.dismissNotif(root.notifSel); return true }
        return false
      default:
        return false
    }
  }
}
