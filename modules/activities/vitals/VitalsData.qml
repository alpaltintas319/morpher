import QtQuick 6.11
import Quickshell.Io
import Quickshell.Services.UPower
import "../../../Island"
import "../../../core/brain/util"

// CPU heartbeat, GPU, RAM, network and battery: the numbers and the traces.
//
// What it costs:
//  - always: one read of the CPU temperature every 5 s (to show up when hot)
//  - everything else only while the strip view or the card is on screen
//  - files are read in the shell itself, no polling scripts
//  - the NVIDIA GPU sleeps most of the time and nvidia-smi WAKES it: it is
//    only asked while the kernel says it's awake anyway, and after 3 idle
//    answers only every 30 s, so a watched card still lets it fall asleep
ActivityData {
  id: root
  activityId: "vitals"
  viewKey: "vitals"
  activityView: Qt.resolvedUrl("VitalsActivity.qml")
  cardView: Qt.resolvedUrl("VitalsCard.qml")
  systemCard: true
  shutCardOnEnd: false
  property bool activityVisible: false   // set by VitalsActivity
  readonly property bool watching: root.activityVisible || root.cardOpen

  // ---- on in the strip: switched on by the user, or by itself while hot ----
  property bool pinned: false
  readonly property bool active: root.pinned || root.hot

  // ---- numbers ----
  property real realCpu: 0               // %
  property real realTemp: 0              // °C
  property real fakeTemp: -1             // test: activity.vitals fake <temp> <load>, -1 = real
  property real fakeLoad: -1
  readonly property real cpu: root.fakeLoad >= 0 ? root.fakeLoad : root.realCpu
  readonly property real temp: root.fakeTemp >= 0 ? root.fakeTemp : root.realTemp
  property bool gpuAwake: false
  property bool gpuKnown: false          // nvidia-smi answered since it woke up
  property real gpu: 0                   // %
  property real gpuTemp: 0               // °C
  property real ramUsed: 0               // GiB
  property real ramTotal: 0
  property real netDown: 0               // bytes/s
  readonly property var battery: UPower.displayDevice
  readonly property bool hasBattery: !!root.battery && root.battery.isLaptopBattery
  readonly property real batteryWatts: root.hasBattery ? Math.abs(root.battery.changeRate) : 0
  readonly property bool onBattery: UPower.onBattery

  // ---- how hot: above 80° orange, above 90° red ----
  readonly property string level: root.temp > 90 ? "crit" : root.temp > 80 ? "warn" : "ok"
  readonly property color okColor: IslandStyle.good        // also every row but the CPU
  readonly property color color: root.level === "crit" ? IslandStyle.alert : root.level === "warn" ? IslandStyle.warning : root.okColor

  // hot for 10 s: on by itself; below 75° for 30 s: off again. Short spikes
  // past 80° are normal on this CPU and don't count.
  property bool hot: false
  property real hotSince: 0
  property real coolSince: 0
  function judge() {
    const now = Date.now()
    if (root.temp > 80) {
      root.coolSince = 0
      if (root.hotSince === 0) root.hotSince = now
      if (now - root.hotSince >= 10000) root.hot = true
      return
    }
    root.hotSince = 0
    if (root.temp >= 75) { root.coolSince = 0; return }
    if (root.coolSince === 0) root.coolSince = now
    if (now - root.coolSince >= 30000) root.hot = false
  }

  // ---- where the files are (hwmon numbers change between boots) ----
  property string tempPath: ""
  property string gpuPath: ""
  Process {
    running: true
    command: ["bash", "-c", `
      for h in /sys/class/hwmon/hwmon*; do case $(cat $h/name) in coretemp|k10temp|zenpower) echo "temp $h/temp1_input"; break;; esac; done
      for d in /sys/bus/pci/devices/*; do [[ $(cat $d/vendor) == 0x10de && $(cat $d/class) == 0x03* ]] && { echo "gpu $d/power/runtime_status"; break; }; done`]
    stdout: SplitParser {
      onRead: line => {
        const space = line.indexOf(" ")
        if (line.substring(0, space) === "temp") root.tempPath = line.substring(space + 1)
        else root.gpuPath = line.substring(space + 1)
      }
    }
  }

  // ---- readers ----
  FileView {
    id: tempFile
    path: root.tempPath
    printErrors: false
    onLoaded: {
      const milli = parseInt(text())
      if (milli > 0) root.realTemp = milli / 1000
      root.judge()
    }
  }
  Timer { interval: root.watching ? 1000 : 5000; repeat: true; running: root.tempPath !== ""; onTriggered: tempFile.reload() }

  property var lastCpu: null
  FileView {
    id: statFile
    path: "/proc/stat"
    printErrors: false
    onLoaded: {
      const times = text().split("\n")[0].trim().split(/\s+/).slice(1, 9).map(Number)   // user .. steal
      const total = times.reduce((a, b) => a + b, 0), idle = times[3] + times[4]
      if (root.lastCpu && total > root.lastCpu.total)
        root.realCpu = 100 * (1 - (idle - root.lastCpu.idle) / (total - root.lastCpu.total))
      root.lastCpu = { total: total, idle: idle }
    }
  }
  FileView {
    id: memFile
    path: "/proc/meminfo"
    printErrors: false
    onLoaded: {
      const info = text(), total = /MemTotal:\s+(\d+)/.exec(info), free = /MemAvailable:\s+(\d+)/.exec(info)
      if (!total || !free) return
      root.ramTotal = total[1] / 1048576
      root.ramUsed = (total[1] - free[1]) / 1048576
    }
  }
  property var lastNet: null
  FileView {
    id: netFile
    path: "/proc/net/dev"
    printErrors: false
    onLoaded: {
      let received = 0
      for (const line of text().split("\n")) {      // real cards only (no lo, docker, VPN doubles)
        const card = /^\s*((?:en|wl|eth|ww)\w*):\s*(\d+)/.exec(line)
        if (card) received += Number(card[2])
      }
      const now = Date.now()
      if (root.lastNet && now > root.lastNet.at)
        root.netDown = Math.max(0, (received - root.lastNet.received) * 1000 / (now - root.lastNet.at))
      root.lastNet = { received: received, at: now }
    }
  }
  property int gpuIdleAnswers: 0
  property real gpuAskedAt: 0
  FileView {
    id: gpuFile
    path: root.gpuPath
    printErrors: false
    onLoaded: {
      root.gpuAwake = text().trim() === "active"
      if (!root.gpuAwake) { root.gpuIdleAnswers = 0; root.gpuKnown = false; return }
      const wait = root.gpuIdleAnswers >= 3 ? 30000 : 1900
      if (!gpuAsk.running && Date.now() - root.gpuAskedAt >= wait) { root.gpuAskedAt = Date.now(); gpuAsk.running = true }
    }
  }
  Process {
    id: gpuAsk
    command: ["nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu", "--format=csv,noheader,nounits"]
    stdout: StdioCollector {
      onStreamFinished: {
        const [use, temp] = this.text.split(",").map(x => parseInt(x))
        if (temp === undefined || isNaN(use)) return
        root.gpu = use
        root.gpuTemp = temp || 0
        root.gpuKnown = true
        root.gpuIdleAnswers = use <= 1 ? root.gpuIdleAnswers + 1 : 0
      }
    }
  }
  onWatchingChanged: if (!root.watching) { root.lastCpu = null; root.lastNet = null; root.netDown = 0 }
  Timer {
    interval: 1000
    repeat: true
    triggeredOnStart: true
    running: root.watching
    onTriggered: {
      statFile.reload()
      if (!root.cardOpen) return                 // the strip only needs the CPU
      memFile.reload()
      netFile.reload()
      if (root.gpuPath !== "") gpuFile.reload()
    }
  }

  // ---- traces ----
  // CPU is a heartbeat: the load sets the rate, the temperature the height.
  // The other rows move with their real value: GPU and battery waves as high
  // as the use / watts, RAM breathes as deep as it is full, NET is the real
  // download speed.
  readonly property int beatLength: 480          // 8 s at 60 samples a second
  property var traces: ({ cpu: new Array(480).fill(0), gpu: new Array(120).fill(0), ram: new Array(120).fill(0),
    net: new Array(120).fill(0), bat: new Array(120).fill(0) })
  signal sampled()                       // the heartbeat moved (30 a second)
  signal slowSampled()                   // the other rows moved (15 a second: half the drawing)
  property bool slowTurn: false
  property real phase: 0
  property real clock: 0
  property real netShown: 0
  // one beat, p from 0 to 1: P wave, Q, R, S, T wave
  function beat(p) {
    const bump = (center, width, height) => height * Math.exp(-Math.pow((p - center) / width, 2))
    return bump(.12, .035, .12) + bump(.295, .014, -.18) + bump(.33, .018, 1) + bump(.365, .014, -.38) + bump(.56, .06, .26)
  }
  Timer {
    interval: 33
    repeat: true
    running: root.watching
    onTriggered: {
      const t = root.traces, bpm = 58 + root.cpu * 1.05
      const height = Math.min(1.15, .6 + Math.max(0, root.temp - 40) / 60 * .55)
      for (let i = 0; i < 2; i++) {
        root.phase = (root.phase + bpm / 60 / 60) % 1
        t.cpu.push(root.beat(root.phase) * height + (Math.random() - .5) * .03)
        t.cpu.shift()
      }
      root.slowTurn = !root.slowTurn
      if (root.cardOpen && root.slowTurn) {
        root.clock += 1 / 15
        const c = root.clock, noise = Math.random() - .5
        const gpu = root.gpuAwake ? .06 + .94 * Math.min(1, root.gpu / 100) : 0
        t.gpu.push(gpu * (Math.sin(c * 5.2) * .55 + Math.sin(c * 13) * .25 + noise * .2)); t.gpu.shift()
        t.ram.push(Math.sin(c * Math.PI * 2 / 5) * .9 * (root.ramTotal > 0 ? root.ramUsed / root.ramTotal : 0)); t.ram.shift()
        // log scale: 1 KB/s just shows, about 50 MB/s is full height
        const net = Math.max(0, Math.min(1, Math.log(1 + root.netDown / 1000) / Math.log(50000)))
        root.netShown += (net - root.netShown) * .35
        t.net.push(root.netShown); t.net.shift()
        t.bat.push(Math.min(1, root.batteryWatts / 60) * (Math.sin(c * .8) * .6 + Math.sin(c * 3.1) * .2) + noise * .04); t.bat.shift()
        root.slowSampled()
      }
      root.sampled()
    }
  }

  // ---- the top process of one row (a click in the card) ----
  property string topKey: ""
  property string topText: ""
  function duration(sec) {
    const h = Math.floor(sec / 3600), m = Math.round((sec % 3600) / 60)
    return (h > 0 ? h + " h " : "") + m + " min"
  }
  function askTop(key) {
    root.topKey = key
    if (key === "bat") {                          // there are no watts per process: time left instead
      const b = root.battery
      root.topText = !root.hasBattery ? "No battery"
        : root.onBattery ? (b.timeToEmpty > 0 ? root.duration(b.timeToEmpty) + " left" : "Time left not known yet")
        : (b.timeToFull > 0 ? "Full in " + root.duration(b.timeToFull) : "Plugged in")
      return
    }
    if (key === "gpu" && !root.gpuAwake) { root.topText = "GPU is asleep"; return }
    root.topText = "Looking…"
    topAsk.running = false
    topAsk.key = key
    topAsk.command = ["/usr/bin/python3", "-I", Util.localPath(Qt.resolvedUrl("vitals-top.py")), key]
    topAsk.running = true
  }
  Process {
    id: topAsk
    property string key: ""
    stdout: StdioCollector {
      onStreamFinished: {
        const answer = this.text.trim()
        if (answer !== "" && topAsk.key === root.topKey) root.topText = "Top: " + answer
      }
    }
    onExited: code => { if (code !== 0 && root.topText === "Looking…") root.topText = "Couldn't read that" }
  }
  onCardOpenChanged: { root.topKey = ""; root.topText = "" }

  // switched on from the menu (or back into view when it's on but hidden)
  function toggle() {
    if (root.active && root.panel.strip.isHidden(root.activityId)) { root.pinned = true; root.unhide() }
    else root.pinned = !root.pinned
  }
  // right click while pinned on (not hot): unpin instead of hiding
  function stripRightClick() { if (!root.pinned || root.hot) return false; root.pinned = false; return true }
  function fakes() { return root.fakeTemp >= 0 ? ["vitals-hot"] : [] }
  Command {
    target: "activity.vitals"
    enabled: !!root.panel && root.panel.isCardHost
    function toggle(): void { root.toggle() }
    function on(): bool { return root.pinned }
    function card(): void { root.panel.toggleCard(root.activityId) }
    function fake(temp: real, load: real): void { root.fakeTemp = temp; root.fakeLoad = load; if (temp < 0) root.hot = false }
  }
}
