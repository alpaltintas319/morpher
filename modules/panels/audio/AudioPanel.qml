import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import "AudioNodes.js" as Nodes
import "../../../Island"
import "../../../core/brain/util"

// Audio panel inside the notch. Left: speaker and mic mute icons, output and
// input sliders (up to 200 %, the input one shows the mic level). Right: one
// wheel of outputs, the Bluetooth audio format (only for a Bluetooth output),
// inputs and app streams. Keys start on the speaker icon:
//   icons: Left/Right, Right past the last -> wheel, Down -> sliders
//   sliders: Up/Down pick one (Up from the first -> icons), Left/Right ±5 %
//   wheel: Up/Down turn it, Left -> icons
//   Enter: mute, make default, pick the format, or mute an app
Panel {
  id: root
  moduleName: "core.audio"
  ipcTarget: "core.audio"

  readonly property real maxVolume: 2.0          // also the volume keys' limit
  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource
  readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property var players: Mpris.players ? Mpris.players.values : []

  // ---- which nodes are outputs, inputs, app streams ----
  function all(list) {
    const out = []
    for (let i = 0; i < (list ? list.length : 0); i++) out.push(list[i])
    return out
  }
  readonly property var sinkNodes: root.all(root.nodes).filter(n => n && n.isSink && !n.isStream)
  readonly property var sourceNodes: root.all(root.nodes)
    .filter(n => n && !n.isSink && !n.isStream && Nodes.isAudioSource(n) && (n.name || "") !== "quickshell")
  readonly property var streamNodes: root.all(root.nodes)
    .filter(n => n && n.isStream && Nodes.isPlaybackStream(n) && String(n.name || "").indexOf("morpher_speaker_tuning") !== 0)
  // outputs without a plugged port are hidden (morpher-audio-sink-availability)
  property var sinkAvailability: ({})
  property bool availabilityKnown: false
  function sinkAvailable(node) {
    if (!node || !node.name || !root.availabilityKnown) return true
    return root.sinkAvailability[String(node.name)] !== false
  }
  readonly property var liveSinks: {
    const list = root.sinkNodes.filter(n => root.sinkAvailable(n))
    if (root.sink && list.indexOf(root.sink) < 0) list.unshift(root.sink)
    return list
  }
  readonly property var liveSources: {
    const list = root.sourceNodes.slice()
    if (root.source && list.indexOf(root.source) < 0) list.unshift(root.source)
    return list
  }
  // an empty moment (Pipewire restarting) keeps the last lists
  property var lastSinks: []
  property var lastSources: []
  onLiveSinksChanged: if (root.liveSinks.length > 0) root.lastSinks = root.liveSinks
  onLiveSourcesChanged: if (root.liveSources.length > 0) root.lastSources = root.liveSources
  readonly property var sinks: root.liveSinks.length > 0 ? root.liveSinks : root.lastSinks
  readonly property var sources: root.liveSources.length > 0 ? root.liveSources : root.lastSources
  readonly property var streams: root.streamNodes.filter(n => n.audio)

  // what the wheel shows: a copy taken when open, refreshed 75 ms after a change
  property var shownSinks: []
  property var shownSources: []
  property var shownStreams: []
  function takeLists() {
    if (!root.opened) return
    root.shownSinks = Nodes.listSnapshot(root.sinks)
    root.shownSources = Nodes.listSnapshot(root.sources)
    root.shownStreams = Nodes.listSnapshot(root.streams)
  }
  function takeListsSoon() { if (root.opened) listTimer.restart() }
  onSinksChanged: root.takeListsSoon()
  onSourcesChanged: root.takeListsSoon()
  onStreamsChanged: root.takeListsSoon()
  Timer { id: listTimer; interval: 75; onTriggered: root.takeLists() }
  onOpenedChanged: {
    if (root.opened) { root.takeLists(); root.resetCursor(); return }
    listTimer.stop()
    root.shownSinks = []
    root.shownSources = []
    root.shownStreams = []
  }

  // ---- volume goes to the sink the volume keys use (it may be a tuning
  // sink in front of the default one: morpher-audio-output-sink)
  property string volumeSinkName: ""
  readonly property var volumeSink: {
    if (root.volumeSinkName === "" || !root.sink || root.volumeSinkName === String(root.sink.name)) return root.sink
    return root.all(root.nodes).find(n => n && n.isSink && !n.isStream && String(n.name) === root.volumeSinkName && n.audio) || root.sink
  }
  readonly property bool hasOutput: !!(root.volumeSink && root.volumeSink.audio)
  readonly property bool hasInput: !!(root.source && root.source.audio)
  readonly property real outputVolume: root.hasOutput ? root.volumeSink.audio.volume : 0
  readonly property bool outputMuted: root.hasOutput ? root.volumeSink.audio.muted : false
  readonly property real inputVolume: root.hasInput ? root.source.audio.volume : 0
  readonly property bool inputMuted: root.hasInput ? root.source.audio.muted : false
  onSinkChanged: { root.findVolumeSink(); root.readBtFormats() }
  function findVolumeSink() { if (!volumeSinkReader.running) volumeSinkReader.running = true }

  function setOutputVolume(v) { if (root.hasOutput) root.volumeSink.audio.volume = Math.max(0, Math.min(root.maxVolume, v)) }
  function setInputVolume(v) { if (root.hasInput) root.source.audio.volume = Math.max(0, Math.min(root.maxVolume, v)) }
  function toggleOutputMute() { if (root.hasOutput) root.volumeSink.audio.muted = !root.volumeSink.audio.muted }
  function toggleInputMute() { if (root.hasInput) root.source.audio.muted = !root.source.audio.muted }
  function setDefaultSink(node) {
    if (!node) return
    Pipewire.preferredDefaultAudioSink = node
    if (node.id !== undefined && node.name) Quickshell.execDetached(["morpher-audio-output-set-default", String(node.id), String(node.name)])
  }
  function setDefaultSource(node) {
    if (!node) return
    Pipewire.preferredDefaultAudioSource = node
    if (node.id !== undefined && node.name) Quickshell.execDetached([Util.localPath(Qt.resolvedUrl("morpher-audio-input-set-default")), String(node.id), String(node.name)])
  }
  function outputIcon() {
    if (!root.sink || !root.sink.audio) return ""
    if (Nodes.isHeadphones(root.sink)) return "󰋋"
    if (root.outputMuted) return "󰝟"
    const v = root.outputVolume
    return v >= 0.67 ? "󰕾" : v >= 0.34 ? "󰖀" : v > 0 ? "󰕿" : "󰝟"
  }

  // ---- Bluetooth audio format (the card profile): "profile<TAB>label<TAB>
  // hint<TAB>active" lines, none unless the output is a Bluetooth device
  property var btFormats: []
  function readBtFormats() { if (!btFormatReader.running) btFormatReader.running = true }
  function setBtFormat(f) {
    if (!f || f.active) return
    Quickshell.execDetached(["morpher-audio-bt-profiles", "set", f.profile])
    btFormatLater.restart()
  }
  Component.onCompleted: root.readBtFormats()

  Process {
    id: btFormatReader
    command: ["morpher-audio-bt-profiles"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.btFormats = String(text || "").split("\n").map(l => l.split("\t")).filter(f => f.length >= 4)
        .map(f => ({ profile: f[0], label: f[1], hint: f[2], active: f[3] === "1" }))
    }
  }
  Timer { id: btFormatLater; interval: 1200; onTriggered: root.readBtFormats() }
  Timer { interval: 5000; running: root.opened; repeat: true; triggeredOnStart: true; onTriggered: root.readBtFormats() }
  Process {
    id: availabilityReader
    command: [Util.localPath(Qt.resolvedUrl("morpher-audio-sink-availability"))]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { root.sinkAvailability = Nodes.parseSinkAvailability(text); root.availabilityKnown = true }
    }
  }
  Timer { interval: 5000; running: root.opened; repeat: true; triggeredOnStart: true; onTriggered: if (!availabilityReader.running) availabilityReader.running = true }
  Process {
    id: volumeSinkReader
    command: ["morpher-audio-output-sink"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.volumeSinkName = String(text).trim() }
  }
  Timer { interval: 15000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.findVolumeSink() }

  PwObjectTracker { objects: root.sinkNodes }
  PwObjectTracker { objects: root.sourceNodes }
  PwObjectTracker { objects: root.streams }
  PwNodePeakMonitor { id: micLevel; node: root.source; enabled: root.opened && !!root.source }

  // ---- keys and the wheel ----
  property string section: "header"       // "header" (icons), "sliders", "wheel"
  property int icon: 0                    // 0 speaker, 1 mic
  property int slider: 0                  // 0 output, 1 input
  property int selected: 0
  readonly property var rows: root.shownSinks.map(n => ({ kind: "sink", node: n, section: "OUTPUT" }))
    .concat(root.btFormats.map(f => ({ kind: "format", format: f, section: "BLUETOOTH FORMAT" })))
    .concat(root.shownSources.map(n => ({ kind: "source", node: n, section: "INPUT" })))
    .concat(root.shownStreams.map(n => ({ kind: "stream", node: n, section: "APPS" })))
  readonly property var wheelRows: root.rows.map(r => {
    if (r.kind === "sink") {
      const on = !!(root.sink && r.node && root.sink.id === r.node.id)
      return { title: Nodes.nodeLabel(r.node), detail: on ? "Default output" : "", icon: Nodes.sinkGlyph(r.node), lit: on, section: r.section }
    }
    if (r.kind === "source") {
      const on = !!(root.source && r.node && root.source.id === r.node.id)
      return { title: Nodes.nodeLabel(r.node), detail: on ? "Default input" : "", icon: Nodes.sourceGlyph(r.node), lit: on, section: r.section }
    }
    if (r.kind === "format")
      return { title: r.format.label, detail: r.format.hint || "", icon: r.format.profile.indexOf("headset") === 0 ? "󰋎" : "󰎈", lit: !!r.format.active, section: r.section }
    const audio = r.node && r.node.audio
    const muted = audio ? audio.muted : false
    return { title: Nodes.streamLabel(r.node, root.players, root.shownStreams), detail: muted ? "Muted" : audio ? Math.round(audio.volume * 100) + "%" : "",
             icon: muted ? "󰝟" : "󰕾", lit: !muted, section: r.section }
  })
  onRowsChanged: if (root.selected >= root.rows.length) root.selected = Math.max(0, root.rows.length - 1)
  function resetCursor() {
    root.section = "header"
    root.icon = 0
    root.slider = 0
    root.selected = Math.max(0, root.rows.findIndex(r => r.kind === "sink" && root.sink && r.node && r.node.id === root.sink.id))
  }
  function activate(i) {
    const r = root.rows[i]
    if (!r) return
    if (r.kind === "sink") root.setDefaultSink(r.node)
    else if (r.kind === "source") root.setDefaultSource(r.node)
    else if (r.kind === "format") root.setBtFormat(r.format)
    else if (r.node && r.node.audio) r.node.audio.muted = !r.node.audio.muted
  }
  function handleKey(event) {
    const k = event.key
    const n = root.rows.length
    if (root.section === "wheel") {
      if (k === Qt.Key_Down) { if (n > 0) root.selected = Math.min(n - 1, root.selected + 1); return true }
      if (k === Qt.Key_Up) { root.selected = Math.max(0, root.selected - 1); return true }
      if (k === Qt.Key_Left) { root.section = "header"; return true }
      if (k === Qt.Key_Right) return true
    } else if (root.section === "header") {
      if (k === Qt.Key_Left) { root.icon = Math.max(0, root.icon - 1); return true }
      if (k === Qt.Key_Right) {
        if (root.icon < 1) root.icon += 1
        else if (n > 0) root.section = "wheel"
        return true
      }
      if (k === Qt.Key_Down) { root.section = "sliders"; root.slider = 0; return true }
      if (k === Qt.Key_Up) return true
    } else {
      if (k === Qt.Key_Left || k === Qt.Key_Right) {
        const step = k === Qt.Key_Left ? -0.05 : 0.05
        if (root.slider === 0) root.setOutputVolume(root.outputVolume + step)
        else root.setInputVolume(root.inputVolume + step)
        return true
      }
      if (k === Qt.Key_Down) { if (root.hasInput) root.slider = 1; return true }
      if (k === Qt.Key_Up) { if (root.slider > 0) root.slider = 0; else root.section = "header"; return true }
    }
    if (k === Qt.Key_Tab) {
      root.section = root.section === "wheel" ? "header" : n > 0 ? "wheel" : "header"
      return true
    }
    if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
      if (root.section === "wheel") root.activate(root.selected)
      else if (root.section === "header" ? root.icon === 0 : root.slider === 0) root.toggleOutputMute()
      else root.toggleInputMute()
      return true
    }
    return false
  }

  // ---- the look ----
  readonly property real notchWidth: layout.width + 32
  readonly property color tint: IslandStyle.audio
  visible: root.opened
  implicitWidth: layout.width
  implicitHeight: layout.height

  SubLayout {
    id: layout
    leftNeed: 200
    rightNeed: wheel.blockW

    SubHeader {
      width: parent.width
      tint: root.tint
      icon: root.outputIcon() || "󰕾"
      title: "Audio"
      phrase: Nodes.outputVolumeName(root.outputVolume, root.outputMuted)
      iconDim: root.outputMuted
      iconLit: root.hasOutput && !root.outputMuted
    }
    SubIconRow {
      id: iconRow
      anchors.horizontalCenter: parent.horizontalCenter
      focused: root.section === "header"
      current: root.icon
      SubIcon {
        grow: iconRow.weight(0)
        tint: root.tint
        glyph: root.outputMuted ? "󰝟" : "󰕾"
        lit: root.hasOutput && !root.outputMuted
        unavailable: !root.hasOutput
        selected: root.section === "header" && root.icon === 0
        onClicked: { root.section = "header"; root.icon = 0; root.toggleOutputMute() }
      }
      SubIcon {
        grow: iconRow.weight(1)
        tint: root.tint
        glyph: root.inputMuted ? "󰍭" : "󰍬"
        lit: root.hasInput && !root.inputMuted
        unavailable: !root.hasInput
        selected: root.section === "header" && root.icon === 1
        onClicked: { root.section = "header"; root.icon = 1; root.toggleInputMute() }
      }
    }
    Column {
      width: parent.width
      spacing: 10
      SubSlider {
        label: "Output"
        glyph: root.outputMuted ? "󰝟" : "󰕾"
        value: root.outputVolume
        maxValue: root.maxVolume
        muted: root.outputMuted
        selected: root.section === "sliders" && root.slider === 0
        onMoved: v => { root.section = "sliders"; root.slider = 0; root.setOutputVolume(v) }
        onToggled: root.toggleOutputMute()
      }
      SubSlider {
        visible: root.hasInput
        label: "Input"
        glyph: root.inputMuted ? "󰍭" : "󰍬"
        value: root.inputVolume
        maxValue: root.maxVolume
        muted: root.inputMuted
        level: micLevel.peak
        selected: root.section === "sliders" && root.slider === 1
        onMoved: v => { root.section = "sliders"; root.slider = 1; root.setInputVolume(v) }
        onToggled: root.toggleInputMute()
      }
    }

    rightContent: SubWheel {
      id: wheel
      anchors.fill: parent
      tint: root.tint
      rows: root.wheelRows
      selectedIndex: root.selected
      focused: root.section === "wheel"
      emptyText: "No audio devices"
      onSelectRequested: i => { root.section = "wheel"; root.selected = i }
      onActivated: i => { root.section = "wheel"; root.selected = i; root.activate(i) }
    }
  }
}
