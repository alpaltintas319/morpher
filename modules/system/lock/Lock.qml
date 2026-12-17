import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import Quickshell.Wayland
import "../../../Island"
import "../../../core/brain/util"

// The session lock: ext-session-lock surfaces on every screen, a password
// checked through the morpher-lock-password PAM stack, the screen blanked 5 s
// after the last activity, and a preview window (IPC lock.preview) that shows
// the same view without locking.
Item {
  id: root
  property var shell: null
  property string morpherPath: ""

  readonly property string home: Quickshell.env("HOME")
  readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME")
  readonly property string backgroundLink: home + "/.local/state/morpher/current/background"
  readonly property string pamConfig: "morpher-lock-password"

  property bool lockRequested: false
  property bool pendingSessionLock: false
  property bool authenticating: false
  property bool pamConfigured: false
  property int knownScreens: 0
  property bool previewVisible: false

  property string enteredPassword: ""
  property string pendingPassword: ""
  property string failureMessage: ""
  property int failedAttempts: 0

  property string backgroundPath: ""
  property string videoPosterPath: ""
  // bumped when the wallpaper changes, even when overwritten in place (mtime:size)
  property int backgroundVersion: 0
  property string backgroundSignature: ""
  readonly property bool videoBackground: Util.isVideoPath(backgroundPath)

  property string lastEvent: "init"
  property string lastEventAt: ""

  // a lock left behind by a previous shell (Hyprland keeps it after its client dies)
  property bool strandedLock: false
  property bool strandedLockResolved: false

  readonly property bool locked: lockRequested || sessionLock.locked || sessionLock.secure
  // decisions read the state afresh: a binding that once missed a change
  // reported "locked" after an unlock, and a pre-suspend lock then never happened
  function isLocked() { return lockRequested || sessionLock.locked || sessionLock.secure }

  function logEvent(event) {
    lastEvent = event
    lastEventAt = new Date().toISOString()
    console.log("morpher lock " + lastEventAt + " " + event)
  }

  function realScreens() {
    let n = 0
    for (const s of Quickshell.screens || [])
      if (s && s.name && s.width > 0 && s.height > 0) n++
    return n
  }

  // Lock once the outputs have settled for 500 ms (a dock or wake can
  // shuffle them), and only with a real screen to put the surface on.
  function queueSessionLock() {
    pendingSessionLock = true
    if (!settleTimer.running) logEvent("lock-pending: screen-stabilizing")
    settleTimer.restart()
    if (!pendingTimer.running) pendingTimer.start()
  }

  function requestSessionLock() {
    if (!lockRequested || sessionLock.locked || sessionLock.secure || settleTimer.running) return
    if (realScreens() === 0) {
      if (!pendingSessionLock || lastEvent !== "lock-pending: no-real-screen") logEvent("lock-pending: no-real-screen")
      pendingSessionLock = true
      if (!pendingTimer.running) pendingTimer.start()
      return
    }
    stopPending()
    sessionLock.locked = true
  }

  function stopPending() {
    pendingSessionLock = false
    settleTimer.stop()
    pendingTimer.stop()
  }

  // ext-session-lock outlives its client: a session locked when this shell
  // starts may be an orphan behind Hyprland's failsafe screen. The helper
  // answers 2 (undetermined) while another locker runs or outputs are
  // missing, so it is asked again until it knows.
  function checkStrandedLock() {
    if (strandedLockResolved || strandedCheck.running) return
    if (isLocked()) { strandedLockResolved = true; return }
    strandedCheck.running = true
  }

  function recoverStrandedLock() {
    if (!strandedLock || isLocked() || !pamConfigured) return
    strandedLock = false
    logEvent("lock-stranded: recovering")
    beginLock()
  }

  function refreshBackground() {
    if (!readlinkProc.running) readlinkProc.running = true
  }

  function refreshPoster() {
    if (!videoBackground) { videoPosterPath = ""; return }
    if (posterProc.running) return
    posterProc.sourcePath = backgroundPath
    posterProc.running = true
  }

  function resetAuth() {
    enteredPassword = ""
    pendingPassword = ""
    failureMessage = ""
    failedAttempts = 0
    authenticating = false
    if (pam.active) pam.abort()
  }

  function beginLock() {
    if (!pamConfigured) { logEvent("lock-denied: missing-pam"); return false }
    resetAuth()
    lockRequested = true
    armBlank()
    logEvent("lock-requested")
    queueSessionLock()
    Qt.callLater(refreshBackground)
    return true
  }

  function finishUnlock() {
    if (!isLocked()) return
    lockRequested = false
    stopPending()
    resetAuth()
    blankTimer.stop()
    sessionLock.locked = false
    logEvent("unlocked")
    wake()
  }

  function armBlank(delayMs) {
    blankTimer.interval = delayMs || blankTimer.idleMs
    blankTimer.armedAt = Date.now()
    blankTimer.restart()
  }

  function wake() {
    if (!wakeProc.running) wakeProc.running = true
    if (lockRequested) armBlank()
  }

  function submitPassword(value) {
    const password = String(value || "")
    if (!lockRequested || authenticating || password.length === 0) return
    wake()
    pendingPassword = password
    failureMessage = ""
    authenticating = true
    if (!pam.start()) { passwordFailed(); return }
    Qt.callLater(answerPrompt)
  }

  function answerPrompt() {
    if (authenticating && pam.active && pam.responseRequired) pam.respond(pendingPassword)
  }

  function passwordFailed() {
    if (!lockRequested) return
    authenticating = false
    enteredPassword = ""
    pendingPassword = ""
    failedAttempts += 1
    failureMessage = "Authentication failed (" + failedAttempts + ")"
    wake()
  }

  onAuthenticatingChanged: {
    if (!lockRequested) return
    if (authenticating) blankTimer.stop()
    else armBlank()
  }

  WlSessionLock {
    id: sessionLock
    locked: false

    onSecureStateChanged: {
      root.logEvent("secure=" + secure)
      if (secure) root.stopPending()
    }

    onLockStateChanged: {
      root.logEvent("session-locked=" + locked)
      if (locked) root.stopPending()
      // the compositor dropped the lock under us: give up our side too
      if (!locked && root.lockRequested) {
        root.lockRequested = false
        root.stopPending()
        root.resetAuth()
        root.wake()
      }
    }

    WlSessionLockSurface {
      id: lockSurface
      Binding { target: lockSurface.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }
      color: ThemeColors.background

      LockView {
        anchors.fill: parent
        backgroundPath: root.backgroundPath
        videoPosterPath: root.videoPosterPath
        backgroundVersion: root.backgroundVersion
        authenticatingPassword: root.authenticating
        failureMessage: root.failureMessage
        failedAttempts: root.failedAttempts
        inputEnabled: root.lockRequested
        loadBackground: root.locked
        passwordText: root.enteredPassword
        onPasswordTextEdited: password => root.enteredPassword = password
        onSubmitPassword: password => root.submitPassword(password)
        onClearFailureRequested: root.failureMessage = ""
        onWakeRequested: root.wake()
      }
    }
  }

  PanelWindow {
    id: previewWindow
    Binding { target: previewWindow.contentItem; property: "LayoutMirroring.childrenInherit"; value: true }
    visible: root.previewVisible
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "morpher-lock-preview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    LockView {
      anchors.fill: parent
      backgroundPath: root.backgroundPath
      videoPosterPath: root.videoPosterPath
      backgroundVersion: root.backgroundVersion
      authenticatingPassword: false
      failureMessage: ""
      failedAttempts: 0
      inputEnabled: false
      loadBackground: root.previewVisible
      passwordText: ""
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: root.previewVisible = false
    }
  }

  PamContext {
    id: pam
    config: root.pamConfig
    user: root.userName
    onResponseRequiredChanged: root.answerPrompt()
    onPamMessage: root.answerPrompt()
    onCompleted: function(result) {
      root.authenticating = false
      root.pendingPassword = ""
      if (!root.lockRequested) return
      if (result === PamResult.Success) root.finishUnlock()
      else root.passwordFailed()
    }
    onError: function(error) { root.passwordFailed() }
  }

  // Decode each screen's lock wallpaper ahead of time (same URL and size the
  // view asks for): a suspend right after locking can freeze that decode, and
  // the wake would show the field on a bare background first.
  readonly property string lockWallpaperPath: videoBackground ? videoPosterPath : backgroundPath
  readonly property string lockWallpaperUrl: lockWallpaperPath && !Util.isVideoPath(lockWallpaperPath)
    ? Util.fileUrl(lockWallpaperPath) + (backgroundVersion ? "?v=" + backgroundVersion : "")
    : ""
  Variants {
    model: Quickshell.screens
    Image {
      required property var modelData
      visible: false
      source: root.lockWallpaperUrl
      sourceSize.width: modelData.width
      sourceSize.height: modelData.height
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      cache: true
    }
  }

  Process {
    id: readlinkProc
    command: ["bash", "-c", "path=$(readlink -f -- \"$1\") && printf '%s\\n%s\\n' \"$path\" \"$(stat -Lc %Y:%s -- \"$path\" 2>/dev/null)\"", "_", root.backgroundLink]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const lines = String(text || "").split("\n")
        const next = String(lines[0] || "").trim()
        const signature = String(lines[1] || "").trim()
        if (next !== root.backgroundPath) {
          root.videoPosterPath = ""
          root.backgroundPath = next
          root.backgroundSignature = signature
          root.backgroundVersion += 1
        } else if (signature !== root.backgroundSignature) {
          root.backgroundSignature = signature
          root.backgroundVersion += 1
        }
        root.refreshPoster()
      }
    }
  }

  // a still frame for a video wallpaper
  Process {
    id: posterProc
    property string sourcePath: ""
    command: ["bash", Quickshell.env("MORPHER_SHELL_ROOT") + "/modules/system/lock/poster.sh", sourcePath]
    stdout: StdioCollector { id: posterOutput; waitForEnd: true }
    onExited: function(exitCode) {
      if (sourcePath !== root.backgroundPath) root.refreshPoster()
      else root.videoPosterPath = exitCode === 0 ? String(posterOutput.text || "").trim() : ""
    }
  }

  Process {
    id: strandedCheck
    command: ["bash", "-c", Util.shellQuote(Util.localPath(Qt.resolvedUrl("morpher-hyprland-session-lock-stranded"))) + " \"$PPID\""]
    onExited: function(exitCode) {
      if (exitCode === 2) return
      root.strandedLockResolved = true
      root.strandedLock = exitCode === 0 && !root.isLocked()
      root.recoverStrandedLock()
    }
  }

  Process { id: wakeProc; command: ["bash", "-c", "morpher-system-wake"] }
  Process { id: blankProc; command: ["bash", "-c", "morpher-brightness-keyboard off; morpher-brightness-display off"] }

  // Blank the screen 5 s after the last activity. Timers stand still through
  // a suspend, so a tick that arrives late was a resume: wait 15 s then.
  Timer {
    id: blankTimer
    readonly property int idleMs: 5000
    readonly property int resumeMs: 15000
    property double armedAt: 0
    interval: idleMs
    onTriggered: {
      if (Date.now() - armedAt > interval + 2000) { root.armBlank(resumeMs); return }
      if (root.lockRequested && !root.authenticating && !blankProc.running) blankProc.running = true
    }
  }

  Timer { id: settleTimer; interval: 500; onTriggered: root.requestSessionLock() }
  Timer { id: pendingTimer; interval: 100; repeat: true; onTriggered: root.requestSessionLock() }

  Timer {
    id: strandedRetry
    readonly property int budget: 20
    property int remaining: 20
    interval: 500
    repeat: true
    running: !root.strandedLockResolved && remaining > 0
    function rearm() { if (!root.strandedLockResolved) remaining = budget }
    onTriggered: { remaining -= 1; root.checkStrandedLock() }
  }

  Connections {
    target: Quickshell
    function onScreensChanged() {
      const screens = root.realScreens()
      // a display arriving is a wake
      if (screens > root.knownScreens && root.lockRequested) root.armBlank()
      root.knownScreens = screens
      root.requestSessionLock()
      strandedRetry.rearm()
      root.checkStrandedLock()
    }
  }

  FileView {
    path: "/etc/pam.d/" + root.pamConfig
    watchChanges: true
    printErrors: false
    onLoaded: root.pamConfigured = true
    onLoadFailed: root.pamConfigured = false
    onFileChanged: reload()
  }

  onPamConfiguredChanged: {
    if (!pamConfigured) return
    strandedLock = false
    strandedLockResolved = false
    strandedRetry.rearm()
    checkStrandedLock()
  }

  Component.onCompleted: {
    knownScreens = realScreens()
    refreshBackground()
    checkStrandedLock()
  }

  Command {
    target: "lock"
    function lock(): string {
      if (!root.pamConfigured) return "missing-pam"
      if (!root.isLocked() && !root.beginLock()) return "failed"
      return "ok"
    }
    function isLocked(): string { return root.isLocked() ? "true" : "false" }
    function status(): string {
      return JSON.stringify({
        locked: root.isLocked(),
        requested: root.lockRequested,
        pending: root.pendingSessionLock,
        sessionLocked: sessionLock.locked,
        secure: sessionLock.secure,
        realScreens: root.realScreens(),
        passwordPam: root.pamConfigured,
        authenticating: root.authenticating,
        lastEvent: root.lastEvent,
        lastEventAt: root.lastEventAt
      })
    }
    function preview(): string {
      root.refreshBackground()
      root.previewVisible = true
      return "ok"
    }
    function hidePreview(): string {
      root.previewVisible = false
      return "ok"
    }
  }
}
