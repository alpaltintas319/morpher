import QtQuick 6.11
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "util"
import "../../Island"
import "../compositor"

// Covers while the desktop changes under it:
// - login: black over everything until the wallpaper and bar are up (and the
//   boot intro video, if any, has started), then a fade;
// - theme switch with an intro video: the old wallpaper stays as a still
//   over the bottom layer until the video plays, then fades;
// - shell restart: a still of the wallpaper bridges the handoff, nothing else.
// The theme-switch side is driven by scripts/morpher-theme-set over IPC.
Item {
  id: intro

  property var host: null

  // this login already had its intro: the marker holds its session id
  readonly property string sessionId: Quickshell.env("MORPHER_SESSION_ID") || Compositor.sessionId
  readonly property bool loginDone: String(sessionMarker.text() || "").trim() === sessionId
  readonly property string loginBackground: Quickshell.env("MORPHER_STARTUP_BACKGROUND")

  // the wallpaper service (modules/system/wallpaper)
  readonly property var wallpaper: host && host.services ? host.firstPartyServiceFor("core.background") : null
  readonly property bool wallpaperUp: !!wallpaper && !wallpaper.suspended
  readonly property bool wallpaperPainted: wallpaperUp && wallpaper.ready !== false
  readonly property bool desktopUp: !host || (!host.pluginReloading && !(host.pluginRegistry && host.pluginRegistry.scanning) && !!host.bar)

  // cover = the bottom-layer cover is needed (theme color until the wallpaper paints)
  property bool cover: true
  // login: the black overlay is up
  property bool loginCover: !loginDone
  property real loginOpacity: loginCover ? 1 : 0
  property bool introScriptDone: loginDone
  property bool loginMediaReady: false
  property bool started: false

  // theme switch: token of the switch in progress ("" = none); still = the old picture
  property string themeToken: ""
  property string lastToken: ""
  property string still: loginDone && !Util.isVideoPath(loginBackground) ? loginBackground : ""
  property var stillSize: null
  property real stillOpacity: 1
  property string pendingColors: ""
  property string pendingShell: ""

  function restoreCursor() {
    Compositor.restoreStartupCursor()
  }

  // ---------------------------------------------------------- login

  // The cover lifts once the boot intro script is done and the wallpaper
  // painted (or the wallpaper module is switched off).
  function wallpaperSettled() {
    if (!cover || !introScriptDone) return
    var registry = host ? host.pluginRegistry : null
    var id = registry ? registry.resolveEnabledId("core.background") : ""
    var off = !!registry && !!registry.installedPlugins[id] && !registry.isEnabled(id)
    if (!wallpaperPainted && !off) return
    cover = false
    if (!themeToken) still = ""
    loginMediaReady = true
    fadeLoginWhenReady()
  }

  // Fade the black only when every screen drew it twice: no flash.
  function fadeLoginWhenReady() {
    if (!loginCover || loginFade.running || !loginMediaReady || !desktopUp) return
    var panels = loginCovers.instances
    if (panels.length === 0 || panels.some(p => p.frames < 2)) return
    loginFade.start()
  }

  onDesktopUpChanged: fadeLoginWhenReady()
  onWallpaperPaintedChanged: wallpaperSettled()
  Connections {
    target: intro.host && intro.host.pluginRegistry ? intro.host.pluginRegistry : null
    function onPluginsChanged() { intro.wallpaperSettled() }
  }

  NumberAnimation {
    id: loginFade
    target: intro
    property: "loginOpacity"
    to: 0
    duration: IslandStyle.duration(420)
    easing.type: Easing.OutCubic
    onStarted: intro.restoreCursor()
    onFinished: intro.loginCover = false
  }

  // never leave the screen black: 10 s and it goes regardless
  Timer {
    interval: 10000
    running: intro.loginCover
    onTriggered: {
      intro.cover = false
      if (!intro.themeToken) intro.still = ""
      intro.loginMediaReady = true
      loginFade.start()
    }
  }

  Process {
    id: introScript
    command: ["morpher-theme-bg-boot-intro"]
    onExited: {
      intro.introScriptDone = true
      intro.wallpaperSettled()
    }
  }

  // ---------------------------------------------------------- theme switch

  function prepareTheme(fromPath, token, colors, shell) {
    videoPoll.stop()
    stillFade.stop()
    themeToken = token
    lastToken = token
    if (still !== fromPath)
      stillSize = wallpaper && wallpaper.nativeSizes ? wallpaper.nativeSizes[wallpaper.displayedBackground] : null
    still = fromPath
    pendingColors = colors
    pendingShell = shell
    stillOpacity = 1
    themeDeadline.restart()
  }

  // The video plays (or the deadline passed): new colors, lift the still.
  function revealTheme() {
    if (!themeToken && !cover) return
    videoPoll.stop()
    themeDeadline.stop()
    if (themeToken) ThemeColors.load(Util.decodeBase64(pendingColors), Util.decodeBase64(pendingShell))
    cover = false
    themeToken = ""
    pendingColors = ""
    pendingShell = ""
    if (loginCover) {
      // at login the fade starts on moving video; its still never shows
      still = ""
      loginMediaReady = true
      fadeLoginWhenReady()
    } else {
      stillFade.restart()
    }
  }

  function finishTheme(token) {
    if (token === themeToken) revealTheme()
  }

  function themeStatus(token) {
    return token === lastToken && (themeToken || stillFade.running || loginFade.running) ? "pending" : "ready"
  }

  // the script waits for "ready" before changing anything under the cover
  function themeCoverStatus(token) {
    if (token !== themeToken) return "superseded"
    if (!still) return "ready"
    var panels = stillCovers.instances
    if (panels.some(p => p.failed)) return "error"
    if (panels.some(p => !p.shown)) return "loading"
    return panels.length > 0 ? "ready" : "loading"
  }

  function cancelTheme() {
    videoPoll.stop()
    themeDeadline.stop()
    stillFade.stop()
    themeToken = ""
    lastToken = ""
    still = ""
    pendingColors = ""
    pendingShell = ""
  }

  NumberAnimation {
    id: stillFade
    target: intro
    property: "stillOpacity"
    to: 0
    duration: IslandStyle.duration(420)
    easing.type: Easing.OutCubic
    onFinished: intro.still = ""
  }

  Timer { id: themeDeadline; interval: 10000; onTriggered: intro.revealTheme() }

  // While the wallpaper module is gone (reload), ask OWE every frame whether
  // the video plays: a renderer left from an earlier intro may first fade from
  // its still, which must stay covered. Stops once nothing is covered.
  onWallpaperUpChanged: {
    if (!wallpaperUp && started && (cover || themeToken)) {
      videoPoll.start()
      if (!videoState.running) videoState.running = true
    }
  }

  Timer {
    id: videoPoll
    interval: 16
    repeat: true
    onTriggered: {
      if (!intro.cover && !intro.themeToken) stop()
      else if (!videoState.running) videoState.running = true
    }
  }

  Process {
    id: videoState
    property string askedFor: ""
    command: ["owe", "render-status"]
    onStarted: askedFor = intro.themeToken
    stdout: StdioCollector { id: videoStateOut }
    onExited: function(code) {
      if (code !== 0 || askedFor !== intro.themeToken || (!askedFor && !intro.cover)) return
      try {
        var s = JSON.parse(videoStateOut.text)
        if (s.kind === "video" && s.ready && !s.has_transition && s.time_pos > 0) intro.revealTheme()
      } catch (e) { }
    }
  }

  // ---------------------------------------------------------- start

  FileView {
    id: sessionMarker
    path: Quickshell.env("HOME") + "/.local/state/morpher/background-intro.session-id"
    blockLoading: true
    printErrors: false
  }

  // a shell restart (not a login) bridges with a still of the current wallpaper
  Process {
    id: currentWallpaper
    command: ["readlink", "-f", Quickshell.env("HOME") + "/.local/state/morpher/current/background"]
    stdout: StdioCollector { id: currentWallpaperOut }
    onExited: function(code) {
      var path = String(currentWallpaperOut.text || "").trim()
      if (code === 0 && intro.cover && !intro.loginCover && !intro.themeToken && !Util.isVideoPath(path))
        intro.still = path
    }
  }

  Component.onCompleted: {
    started = true
    if (loginDone) restoreCursor()
    if (!loginBackground && !loginCover) currentWallpaper.running = true
    introScript.running = true
  }

  Component.onDestruction: if (loginCover) restoreCursor()

  // ---------------------------------------------------------- windows

  // Login only: black over everything, the bar included. Input passes through.
  Variants {
    id: loginCovers
    model: Quickshell.screens

    PanelWindow {
      id: blackWindow
      required property var modelData
      property int frames: 0
      screen: modelData
      visible: intro.loginCover
      color: "transparent"
      mask: Region { }
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Overlay
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "morpher-background"

      Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: intro.loginOpacity
      }

      FrameAnimation {
        running: intro.loginCover && intro.desktopUp && blackWindow.frames < 2
        onTriggered: {
          blackWindow.frames += 1
          if (blackWindow.frames === 2) intro.fadeLoginWhenReady()
        }
      }
    }
  }

  // Bottom layer: the theme color, then the old wallpaper still. The window
  // stays transparent the whole time (changing its format would flash black).
  Variants {
    id: stillCovers
    model: Quickshell.screens

    PanelWindow {
      id: coverWindow
      required property var modelData
      property int frames: 0
      // decoded and handed to the compositor (2 frames) before OWE drops
      // the shell's wallpaper underneath
      readonly property bool shown: picture.status === Image.Ready && frames >= 2
      readonly property bool failed: picture.status === Image.Error
      screen: modelData
      visible: (!intro.loginCover && intro.cover) || intro.still !== ""
      color: "transparent"
      mask: Region { }
      anchors { top: true; bottom: true; left: true; right: true }
      exclusionMode: ExclusionMode.Ignore
      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
      WlrLayershell.namespace: "morpher-background"

      Rectangle {
        anchors.fill: parent
        visible: intro.cover
        color: ThemeColors.background
      }

      Image {
        id: picture
        anchors.fill: parent
        source: intro.still ? Util.fileUrl(intro.still) : ""
        // screen size, or the picture's own when smaller
        sourceSize: {
          var w = Math.ceil((parent.width || coverWindow.modelData.width) * coverWindow.modelData.devicePixelRatio)
          var h = Math.ceil((parent.height || coverWindow.modelData.height) * coverWindow.modelData.devicePixelRatio)
          var own = intro.stillSize
          return own && (own.width < w || own.height < h) ? Qt.size(own.width, own.height) : Qt.size(w, h)
        }
        fillMode: Image.PreserveAspectCrop
        opacity: intro.stillOpacity
        // decodes while the theme templates render
        asynchronous: true
        onStatusChanged: coverWindow.frames = 0
      }

      FrameAnimation {
        running: picture.status === Image.Ready && coverWindow.frames < 2
        onTriggered: coverWindow.frames += 1
      }
    }
  }
}
