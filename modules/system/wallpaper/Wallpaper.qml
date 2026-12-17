import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick 6.11
import QtQuick.Effects
import QtQuick.Shapes
import "../../../Island"
import "../../../core/brain/util"

// The still wallpaper on every screen (videos are OWE's). A new picture comes
// in as a slanted band widening from the middle; on a theme switch the colors
// change the moment the band starts. Double-click the desktop: left = pick a
// wallpaper, right = pick a theme.
Item {
  id: wall

  property var shell: null
  readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/morpher/current"
  readonly property string link: stateDir + "/background"

  property string target: ""        // where we are going (current)
  property string shown: ""         // on the base layer
  property string incoming: ""      // the picture in the band
  property string outgoing: ""      // what the band covers
  property string prepared: ""      // decoded ahead while the picker hovers it
  property string lastRequested: ""
  property real progress: 1         // the band, 0 → 1
  property bool settling: false     // band done, waiting for the base layer to show the new one
  property int serial: 0            // +1 per change of target
  property int freshDecode: 0       // +1 forces the base layer to decode again
  property int bandSerial: -1       // the change whose band is running

  // picture pixel sizes, so nothing is decoded bigger than the picture itself
  property var nativeSizes: ({})
  property var toMeasure: []

  // theme colors waiting for the band
  property bool themeWaiting: false
  property string themeColors: ""
  property string themeShell: ""

  // the read-only names the boot intro uses
  readonly property string displayedBackground: shown
  // OWE (the wallpaper daemon) draws videos and intros itself: it suspends
  // our layer meanwhile and hands back with `background setSuspended false`
  property bool suspended: false

  // every screen has painted (the boot intro waits for it)
  readonly property bool ready: {
    if (Util.isVideoPath(shown)) return true
    if (screens.instances.length === 0) return false
    return screens.instances.every(s => s.painted)
  }

  // ---------------------------------------------------------- changes

  function set(path, instant) {
    if (instant) freshDecode++
    change("", path, path, instant, instant)
  }

  // Shows `path` (a snapshot, maybe) with a band over `from`, then settles on
  // `final`. Already there and not forced: nothing to do.
  function change(from, path, final, instant, force) {
    path = String(path || "").trim()
    final = String(final || path).trim()
    from = String(from || "").trim()
    if (!path || (!force && final === target)) return
    if (path !== prepared) prepared = ""
    preparedExpiry.stop()
    lastRequested = path
    measure(path)
    measure(from || shown)
    measure(final)
    target = final
    serial++
    bandSerial = -1
    recovery.failed = ""

    // still -> video: the still stays until OWE's video covers it
    if (!instant && !wall.suspended && shown && Util.isVideoPath(path) && !Util.isVideoPath(shown)) return

    band.stop()
    settling = false
    if (instant || !shown || Util.isVideoPath(path) || Util.isVideoPath(shown)) {
      incoming = ""
      outgoing = ""
      prepared = ""
      shown = final
      progress = 1
      return
    }
    outgoing = from || shown
    incoming = path
    progress = 0
  }

  function prepare(path) {
    path = String(path || "").trim()
    if (!path || Util.isVideoPath(path) || path === lastRequested || path === shown) return
    measure(path)
    prepared = path
    preparedExpiry.restart()
  }

  // A screen has the new picture decoded: start the band (once per change).
  function startBand(screen) {
    if (!incoming) return
    screen.bandReady = true
    if (bandSerial === serial) return
    bandSerial = serial
    applyTheme()
    band.restart()
  }

  NumberAnimation {
    id: band
    target: wall
    property: "progress"
    from: 0
    to: 1
    duration: IslandStyle.duration(840)
    easing.type: Easing.OutCubic
    onFinished: {
      if (wall.incoming) {
        wall.shown = wall.target && !Util.isVideoPath(wall.target) ? wall.target : wall.incoming
        wall.settling = true
      }
      wall.progress = 1
    }
  }

  // the base layer shows the new picture: drop the band's layers
  function settled() {
    if (!settling) return
    settling = false
    incoming = ""
    outgoing = ""
    prepared = ""
    var keep = ({})
    for (var p of [shown, incoming, outgoing, prepared])
      if (p && nativeSizes[p] !== undefined) keep[p] = nativeSizes[p]
    nativeSizes = keep
  }

  Timer { id: preparedExpiry; interval: 5000; onTriggered: wall.prepared = "" }

  // ---------------------------------------------------------- theme colors

  function setPendingTheme(colorsB64, shellB64) {
    themeColors = Util.decodeBase64(colorsB64)
    themeShell = Util.decodeBase64(shellB64)
    themeWaiting = true
    themeDeadline.restart()
  }

  function applyPendingTheme() { applyTheme() }

  function applyTheme() {
    if (!themeWaiting) return
    themeDeadline.stop()
    ThemeColors.load(themeColors, themeShell)
    themeWaiting = false
    themeColors = ""
    themeShell = ""
  }

  // no band within 300 ms: switch the colors anyway
  Timer { id: themeDeadline; interval: 300; onTriggered: wall.applyTheme() }

  function themeChange(from, path, final, colorsB64, shellB64) {
    change(from, path, final, false, true)
    setPendingTheme(colorsB64, shellB64)
    if (!incoming || progress >= 1) applyTheme()
  }

  // ---------------------------------------------------------- reading the link

  function reread() { if (!linkReader.running) linkReader.running = true }

  Process {
    id: linkReader
    command: ["readlink", "-f", wall.link]
    stdout: StdioCollector { onStreamFinished: wall.set(String(text || "").trim(), false) }
  }

  // A picture that fails to load: use the link's target, or else the theme's
  // first picture. If the wallpaper changed meanwhile, check the new one.
  QtObject {
    id: recovery
    property string failed: ""
    property int atSerial: -1
  }

  function recover(path) {
    if (!path || path !== shown) return
    recovery.failed = path
    if (finder.running) return
    recovery.atSerial = serial
    finder.running = true
  }

  function recovered(found) {
    found = String(found || "").trim()
    var failed = recovery.failed
    recovery.failed = ""
    if (recovery.atSerial !== serial) recover(failed)
    else if (found && found !== failed) set(found, true)
  }

  Process {
    id: finder
    command: ["bash", "-c",
      'to=$(readlink -f "$1"); if [[ -e $to ]]; then echo "$to"; else '
      + 'find "$(morpher-theme-wallpapers "$(cat "$2" 2>/dev/null)")" -maxdepth 1 -type f \\( -iname "*.jpg" -o -iname "*.jpeg" -o -iname "*.png" -o -iname "*.webp" \\) | sort | head -n 1; fi',
      "find-wallpaper", wall.link, wall.stateDir + "/theme.name"]
    stdout: StdioCollector { onStreamFinished: wall.recovered(text) }
  }

  // ---------------------------------------------------------- picture sizes

  function measure(path) {
    if (!path || Util.isVideoPath(path) || nativeSizes[path] !== undefined || toMeasure.indexOf(path) !== -1) return
    toMeasure = toMeasure.concat([path])
    measureNext()
  }

  function measureNext() {
    if (sizer.running || toMeasure.length === 0) return
    sizer.path = toMeasure[0]
    sizer.running = true
  }

  Process {
    id: sizer
    property string path: ""
    command: ["magick", "identify", "-ping", "-format", "%w %h", path]
    stdout: StdioCollector { id: sizerOut }
    onExited: code => {
      var wh = String(sizerOut.text || "").trim().split(/\s+/).map(n => parseInt(n, 10))
      var ok = code === 0 && wh[0] > 0 && wh[1] > 0
      var sizes = Object.assign({}, wall.nativeSizes)
      sizes[path] = ok ? { width: wh[0], height: wh[1] } : { width: 0, height: 0 }
      wall.nativeSizes = sizes
      wall.toMeasure = wall.toMeasure.filter(p => p !== path)
      wall.measureNext()
    }
  }

  // ---------------------------------------------------------- pickers

  Process {
    id: picker
    command: ["bash", "-c", "background=$(morpher-theme-bg-switcher); [[ -n $background ]] && morpher-theme-bg-set \"$background\""]
    onExited: wall.reread()
  }

  function pickTheme() {
    var payload = JSON.stringify({ source: "themes" })
    if (!shell || !shell.summon("morpher.image-picker", payload))
      Util.execArgv(["morpher-shell", "shell", "summon", "morpher.image-picker", payload])
  }

  // ---------------------------------------------------------- IPC (scripts/morpher-theme-*)

  Command {
    target: "background"
    function set(path: string): void { wall.set(path, false) }
    function setInstant(path: string): void { wall.set(path, true) }
    function setSuspended(value: string): void { wall.suspended = value === "true" }
    function themeTransition(fromPath: string, path: string, finalPath: string, colorsB64: string, shellB64: string): void {
      wall.themeChange(fromPath, path, finalPath, colorsB64, shellB64)
    }
    function prepare(path: string): void { wall.prepare(path) }
  }

  Component.onCompleted: reread()

  // a still layer of one screen, decoded to that screen
  component Still: Image {
    required property var owner
    required property string file
    readonly property size decode: owner.decodeSize(file)
    anchors.fill: parent
    source: decode.width > 0 ? Util.fileUrl(file) : ""
    sourceSize.width: decode.width
    sourceSize.height: decode.height
    fillMode: Image.PreserveAspectCrop
    asynchronous: true
    cache: false
    smooth: true
    mipmap: true
    onStatusChanged: owner.tryBand()
  }

  // ---------------------------------------------------------- per screen

  Variants {
    id: screens
    model: Quickshell.screens

    PanelWindow {
      id: screenWall
      required property var modelData

      screen: modelData
      anchors { top: true; bottom: true; left: true; right: true }
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.namespace: "morpher-background"
      WlrLayershell.layer: WlrLayer.Background
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      // A monitor that moves hides for a moment, so it never paints in the old spot.
      property bool moving: false
      visible: !moving && !wall.suspended
      Timer { id: moved; interval: 200; onTriggered: screenWall.moving = true }
      Timer { interval: 50; running: screenWall.moving; onTriggered: screenWall.moving = false }
      Connections {
        target: screenWall.screen
        function onXChanged() { moved.restart() }
        function onYChanged() { moved.restart() }
      }

      // painted = the base picture is ready and two frames went out
      property int frames: 0
      readonly property bool painted: base.ready && frames >= 2
      FrameAnimation {
        running: base.ready && screenWall.frames < 2
        onTriggered: screenWall.frames++
      }

      property bool bandReady: false

      // decode at screen size, or the picture's own size when it is smaller;
      // 0×0 (no load) until its size is known
      function decodeSize(path) {
        if (!path || width <= 0 || height <= 0) return Qt.size(0, 0)
        var own = wall.nativeSizes[path]
        if (own === undefined) return Qt.size(0, 0)
        var w = Math.ceil(width * screen.devicePixelRatio)
        var h = Math.ceil(height * screen.devicePixelRatio)
        return own.width > 0 && (own.width < w || own.height < h) ? Qt.size(own.width, own.height) : Qt.size(w, h)
      }

      function bandWaiting() {
        return wall.incoming && wall.progress === 0 && !bandReady && incomingImage.status === Image.Ready
      }
      function tryBand() {
        if (bandWaiting()) Qt.callLater(() => { if (screenWall.bandWaiting()) wall.startBand(screenWall) })
      }

      Connections {
        target: wall
        function onIncomingChanged() {
          screenWall.bandReady = false
          screenWall.tryBand()
        }
      }

      WallpaperImage {
        id: base
        anchors.fill: parent
        path: wall.shown
        version: wall.freshDecode
        cached: true
        constrainDecode: true
        decodeSize: screenWall.decodeSize(wall.shown)
        onFailedChanged: if (failed) wall.recover(path)
        onReadyChanged: {
          screenWall.frames = 0
          if (ready) wall.settled()
        }
      }

      Still {
        owner: screenWall
        file: wall.outgoing
        visible: wall.outgoing !== "" && wall.progress < 1
      }

      Item {
        anchors.fill: parent
        visible: wall.incoming !== "" && incomingImage.status === Image.Ready && (wall.progress >= 1 || screenWall.bandReady)
        layer.enabled: wall.incoming !== "" && wall.progress < 1
        layer.smooth: true
        layer.effect: MultiEffect {
          maskEnabled: true
          maskSource: bandShape
          maskThresholdMin: 0.5
          maskSpreadAtMin: 0.02
        }
        Still { id: incomingImage; owner: screenWall; file: wall.incoming || wall.prepared }
      }

      // The band: a parallelogram leaning 0.18 of the height, its middle line
      // through the screen center, widening to both sides with progress.
      Item {
        id: bandShape
        anchors.fill: parent
        visible: false
        layer.enabled: true

        readonly property real lean: -0.18 * height / 2
        readonly property real topX: width / 2 - lean
        readonly property real bottomX: width / 2 + lean
        readonly property real half: (width / 2 + Math.abs(lean) + 4) * wall.progress

        Shape {
          anchors.fill: parent
          antialiasing: true
          preferredRendererType: Shape.CurveRenderer
          ShapePath {
            fillColor: "white"
            strokeColor: "transparent"
            startX: bandShape.topX - bandShape.half; startY: 0
            PathLine { x: bandShape.topX + bandShape.half; y: 0 }
            PathLine { x: bandShape.bottomX + bandShape.half; y: bandShape.height }
            PathLine { x: bandShape.bottomX - bandShape.half; y: bandShape.height }
            PathLine { x: bandShape.topX - bandShape.half; y: 0 }
          }
        }
      }

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onDoubleClicked: mouse => {
          if (mouse.button === Qt.RightButton) wall.pickTheme()
          else if (!picker.running) picker.running = true
          mouse.accepted = true
        }
      }
    }
  }
}
