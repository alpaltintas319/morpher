import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../Island"
import "../../../core/brain/util"
import "IndicatorsHub.js" as Hub

// State icons: ScreenRecording, Reminder, NightLight, Dnd, StayAwake
// (settings.items picks which). On = full, off = dimmed when alwaysShow,
// else hidden. `morpher-shell core.indicators refresh` re-reads recording
// and reminders.
Item {
  id: root

  property var bar: null
  property string moduleName: "morpher.indicators"
  property var settings: ({})

  readonly property var items: settings.items && settings.items.length ? settings.items
    : ["ScreenRecording", "Reminder", "NightLight", "Dnd", "StayAwake"]
  readonly property bool alwaysShow: settings.alwaysShow === true
  readonly property var shell: bar ? bar.shell : null

  // live state
  readonly property var notifications: shell ? shell.firstPartyServiceFor("core.notifications") : null
  readonly property var nightlight: shell ? shell.firstPartyServiceFor("core.nightlight") : null
  readonly property var idle: shell ? shell.firstPartyServiceFor("core.idle") : null
  property bool recording: false
  property int reminderCount: 0
  property string reminderTip: ""
  property bool lead: false
  // take the command only after the old lead's handler is gone (a module
  // reload destroys it in the same tick the new lead is chosen)
  property bool ipcLead: false
  onLeadChanged: Qt.callLater(() => { root.ipcLead = root.lead })

  readonly property var kinds: ({
    ScreenRecording: { glyph: "󰻂", on: () => root.recording, tip: on => on ? "Stop recording" : "Screen recording",
      press: () => root.run(root.recording ? "morpher-capture-screenrecording --stop-recording" : "morpher-menu toggle capture.screenrecord") },
    Reminder: { glyph: "󰢌", on: () => root.reminderCount > 0, tip: on => root.reminderTip,
      press: () => Quickshell.execDetached(root.reminderCount > 0 ? ["morpher-reminder", "show"] : ["morpher-reminder", "-i"]) },
    NightLight: { glyph: "󰔎", on: () => !!(root.nightlight && root.nightlight.enabled), tip: on => on ? "Day light" : "Night light",
      press: () => { if (root.nightlight) root.nightlight.setNightlight(!root.nightlight.enabled) } },
    Dnd: { glyph: "󰂛", on: () => !!(root.notifications && root.notifications.doNotDisturb), tip: on => on ? "Allow notifications" : "Silence notifications",
      press: () => { if (root.notifications) root.notifications.setDoNotDisturb(!root.notifications.doNotDisturb) } },
    StayAwake: { glyph: "", on: () => !!(root.idle && root.idle.stayAwake), tip: on => on ? "Allow idle lock" : "Stay awake",
      press: () => { if (root.idle) root.idle.setIdleEnabled(root.idle.stayAwake) } }
  })

  function run(command) {
    if (bar && typeof bar.run === "function") bar.run(command)
    else Util.execDetached(command)
  }

  function refresh() {
    if (items.indexOf("ScreenRecording") !== -1 && !recProc.running) recProc.running = true
    if (items.indexOf("Reminder") !== -1 && !reminderProc.running) reminderProc.running = true
  }

  Component.onCompleted: { Hub.add(root); refresh() }
  Component.onDestruction: Hub.remove(root)

  Process {
    id: recProc
    command: ["morpher-capture-screenrecording", "--status"]
    onExited: code => root.recording = code === 0
  }

  Process {
    id: reminderProc
    command: ["morpher-reminder", "show", "--json"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        // the last line is a JSON record {count, tooltip}
        const lines = String(text || "").trim().split("\n")
        let data = {}
        try { data = JSON.parse(lines[lines.length - 1] || "{}") } catch (e) { data = {} }
        root.reminderCount = Number(data.count || 0)
        root.reminderTip = String(data.tooltip || "")
      }
    }
    onExited: code => { if (code !== 0) { root.reminderCount = 0; root.reminderTip = "" } }
  }

  Command {
    enabled: root.ipcLead
    target: "core.indicators"
    function refresh(): void { Hub.refreshAll() }
  }

  implicitWidth: row.implicitWidth
  implicitHeight: Math.max(row.implicitHeight, IslandStyle.barSize("size-horizontal", 26))

  Row {
    id: row
    anchors.verticalCenter: parent.verticalCenter
    Repeater {
      model: root.items
      delegate: IconButton {
        required property string modelData
        readonly property var kind: root.kinds[modelData] || null
        readonly property bool on: kind ? kind.on() : false
        bar: root.bar
        text: kind ? kind.glyph : ""
        tooltipText: kind ? kind.tip(on) : ""
        useActiveColor: false
        slotSize: IslandStyle.barSize("status-slot", 21)
        visible: kind !== null && (on || root.alwaysShow)
        opacity: on ? 1 : (root.alwaysShow ? 0.45 : 0)
        onPressed: if (kind) kind.press()
      }
    }
  }
}
