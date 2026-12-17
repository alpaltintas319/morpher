import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import "../../../core/brain/util"

// Media and volume keys. Which player a key drives:
//   1. the one picked with the source switch, while it plays
//   2. the player that has been playing longest (one with a live audio
//      stream first, playerctld's proxy last)
//   3. otherwise the most useful idle one.
// Shows the OSD for every key.
Item {
  id: media

  property var shell: null

  readonly property var players: Mpris.players ? Mpris.players.values : []
  readonly property var streams: (Pipewire.nodes ? Pipewire.nodes.values : []).filter(isOutputStream)
  readonly property var sink: Pipewire.defaultAudioSink
  // volume keys act here only on a real sound card; Bluetooth etc. go to the script
  readonly property var keySink: sink && String(sink.name).indexOf("alsa_output.") === 0 ? sink : null

  // the player picked with the source switch (its key)
  property string picked: ""
  // key -> order it started playing in; only playing players are listed
  property var startOrder: ({})
  property int startCount: 0
  property double lastMute: 0

  // ---------------------------------------------------------- players

  function keyOf(p) { return p ? String(p.dbusName || p.desktopEntry || p.identity || "") : "" }
  function byKey(key) { return key ? players.find(p => keyOf(p) === key) || null : null }
  function nameOf(p) { return p ? p.trackTitle || p.identity || p.desktopEntry || "" : "" }
  function isProxy(p) { return /playerctld/i.test(String(p.dbusName || "")) || String(p.desktopEntry || "").toLowerCase() === "playerctld" }
  function known(p) { return !!(p && (p.trackTitle || p.trackArtist || p.identity || p.desktopEntry)) }
  function hasTrack(p) { return !!(p.trackTitle || p.trackArtist) }
  function track(p) { return p ? [p.trackTitle, p.trackArtist, p.trackAlbum, p.trackArtUrl].join("\u001f") : "" }

  function isOutputStream(node) {
    if (!node || !node.isStream || !node.audio) return false
    return node.isSink === true || /Output/.test(String(node.type || ""))
  }

  // Compare by squashed app name: "Spotify" player <-> "spotify" stream.
  function squash(text) {
    return String(text || "").toLowerCase().replace(/^(pipewire alsa|alsa playback) \[|\]$/g, "").replace(/[^a-z0-9]/g, "")
  }

  function hasStream(p) {
    var app = squash(p.desktopEntry || p.identity || String(p.dbusName || "").replace(/^org\.mpris\.MediaPlayer2\.|\.instance\d+$/g, ""))
    if (!app) return false
    return streams.some(function(node) {
      var props = node.ready && node.properties ? node.properties : {}
      var name = squash(props["application.name"] || node.description || props["media.name"] || props["node.name"] || node.name)
      return name && (name.indexOf(app) !== -1 || app.indexOf(name) !== -1)
    })
  }

  function noteStarts() {
    var next = ({})
    var alive = ({})
    for (var i = 0; i < players.length; i++) {
      var key = keyOf(players[i])
      if (!key) continue
      alive[key] = true
      if (players[i].isPlaying) next[key] = startOrder[key] !== undefined ? startOrder[key] : ++startCount
    }
    startOrder = next
    if (picked && !alive[picked]) picked = ""
  }

  // The player playing longest; with stream = only ones with live audio.
  function longestPlaying(stream) {
    var best = null
    for (var i = 0; i < players.length; i++) {
      var p = players[i]
      if (!p.isPlaying || (stream && !hasStream(p))) continue
      if (!best || isProxy(best) && !isProxy(p)
          || isProxy(best) === isProxy(p) && (startOrder[keyOf(p)] || 1e9) < (startOrder[keyOf(best)] || 1e9))
        best = p
    }
    return best
  }

  // Idle: live audio first, then the picked one, then by what it shows.
  function idleRank(p, chosen) {
    var rank = hasStream(p) ? 40 : p === chosen ? 30
      : (p.trackTitle || p.trackArtist || p.trackAlbum || p.trackArtUrl) ? 20
      : (p.canTogglePlaying || p.canPlay || p.canPause || p.canGoNext || p.canGoPrevious) ? 10 : 0
    return rank + (hasTrack(p) || p === chosen ? 5 : 0) + (isProxy(p) ? 0 : 2)
  }

  function current() {
    var chosen = byKey(picked)
    if (chosen && !known(chosen)) chosen = null
    if (chosen && chosen.isPlaying) return chosen
    var playing = longestPlaying(true) || longestPlaying(false)
    if (playing) return playing
    var best = null
    for (var i = 0; i < players.length; i++)
      if (known(players[i]) && (!best || idleRank(players[i], chosen) > idleRank(best, chosen))) best = players[i]
    return best
  }

  function can(p, action) {
    if (!p) return false
    if (action === "next") return p.canGoNext
    if (action === "previous") return p.canGoPrevious
    return p.canTogglePlaying || p.canPlay || p.canPause
  }

  // Play/pause goes to what is playing; next/previous to the current player,
  // or failing that any player that can.
  function target(action) {
    if (action === "playPause") {
      var playing = longestPlaying(true) || longestPlaying(false)
      if (playing) return playing
    }
    var p = current()
    if (can(p, action)) return p
    return players.find(p => known(p) && can(p, action)) || p
  }

  // ---------------------------------------------------------- the OSD

  function osd(payload) {
    if (shell) shell.summon("morpher.osd", JSON.stringify(payload))
  }

  function trackOsd(p, label, icon) {
    var name = nameOf(p)
    osd({ icon: icon, message: name && p.trackArtist ? name + " - " + p.trackArtist : name || label })
  }

  // After next/previous, wait for the new track (up to ~1.2 s) so the OSD names it.
  property var waiting: null
  Timer {
    id: trackWait
    interval: 120
    repeat: true
    onTriggered: {
      var w = media.waiting
      var p = media.byKey(w.key) || w.player
      if (media.track(p) !== w.before || ++w.tries >= 10) {
        stop()
        media.waiting = null
        media.trackOsd(p, w.label, w.icon)
      }
    }
  }

  // ---------------------------------------------------------- actions

  function press(action) {
    var p = target(action)
    if (!p) {
      osd({ icon: "media", message: ({ next: "Next", previous: "Previous" })[action] || "Play/pause" })
      return false
    }
    var before = track(p)
    var done = true
    var label, icon
    if (action === "next" || action === "previous") {
      label = action === "next" ? "Next" : "Previous"
      icon = "media-" + action
      if (!can(p, action)) done = false
      else if (action === "next") p.next()
      else p.previous()
    } else {
      label = p.isPlaying ? "Pause" : "Play"
      icon = p.isPlaying ? "media-pause" : "media-play"
      if (p.isPlaying && p.canPause) p.pause()
      else if (!p.isPlaying && p.canPlay) p.play()
      else if (p.canTogglePlaying) p.togglePlaying()
      else done = false
    }
    if (done) picked = keyOf(p)
    if (done && (action === "next" || action === "previous")) {
      waiting = { key: keyOf(p), player: p, before: before, label: label, icon: icon, tries: 0 }
      trackWait.restart()
    } else {
      Qt.callLater(trackOsd, p, label, icon)
    }
    return done
  }

  // Step through the players; playback moves along when it was playing.
  function switchSource(step) {
    var list = players.filter(p => known(p) && (p.isPlaying || p.canPlay)).sort(function(a, b) {
      return isProxy(a) !== isProxy(b) ? (isProxy(a) ? 1 : -1) : nameOf(a).localeCompare(nameOf(b))
    })
    if (list.length === 0) return false
    var from = current()
    var at = Math.max(0, list.findIndex(p => keyOf(p) === keyOf(from)))
    var to = list[(at + step + list.length) % list.length]
    picked = keyOf(to)
    if (from && from.isPlaying && to !== from && (to.isPlaying || to.canPlay)) {
      if (!to.isPlaying) to.play()
      if (from.canPause) from.pause()
      else if (from.canTogglePlaying) from.togglePlaying()
    }
    Qt.callLater(trackOsd, to, "Source", "media-source")
    return true
  }

  // Volume keys: 5 % steps; mute ignores a second press within 250 ms.
  function handleVolumeKey(action) {
    var audio = keySink && keySink.audio
    if (!audio) return false
    var level = Math.round(audio.volume * 100)
    if (action === "mute-toggle") {
      if (Date.now() - lastMute < 250) return true
      lastMute = Date.now()
      audio.muted = !audio.muted
    } else if (action === "raise" || action === "lower") {
      level = Math.max(0, Math.min(100, level + (action === "raise" ? 5 : -5)))
      audio.muted = false
      audio.volume = level / 100
    } else {
      return false
    }
    osd({ icon: audio.muted || level === 0 ? "volume-muted" : "volume-high", message: "",
          value: String(level), progressText: level + "%", max: "100", duration: "" })
    return true
  }

  // "media.next" etc. from settings/shortcuts, without an IPC round trip.
  function runShortcut(method) {
    if (typeof ipc[method] !== "function") return false
    ipc[method]()
    return true
  }

  Component.onCompleted: noteStarts()
  onPlayersChanged: noteStarts()

  Instantiator {
    model: media.players
    delegate: Connections {
      required property var modelData
      target: modelData
      function onIsPlayingChanged() { media.noteStarts() }
    }
  }

  PwObjectTracker { objects: media.streams }
  PwObjectTracker { objects: media.sink ? [media.sink] : [] }

  Command {
    id: ipc
    target: "media"
    function playPause(): string { return media.press("playPause") ? "ok" : "unhandled" }
    function next(): string { return media.press("next") ? "ok" : "unhandled" }
    function previous(): string { return media.press("previous") ? "ok" : "unhandled" }
    function sourceSwitch(): string { return media.switchSource(1) ? "ok" : "unhandled" }
    function sourceSwitchPrevious(): string { return media.switchSource(-1) ? "ok" : "unhandled" }
    function ping(): string { return "ok" }
  }
}
