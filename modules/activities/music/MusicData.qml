import QtQuick 6.11
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import "../../../core/brain/util"
import "../../../Island"

// What is playing (MPRIS players) and how loud: four levels from cava.
ActivityData {
  id: root
  activityId: "music"
  viewKey: "music"
  activityView: Qt.resolvedUrl("MusicActivity.qml")
  cardView: Qt.resolvedUrl("MusicCard.qml")
  shutCardOnEnd: false
  property bool barsOnScreen: false     // the strip's bars are drawn

  readonly property var players: Mpris.players.values
  readonly property bool playing: root.players.some(p => p.playbackState === MprisPlaybackState.Playing)
  property bool fake: false             // test: activity.music fake (the music activity without audio)
  readonly property bool active: root.playing || root.fake

  // the strip: what plays now, else one with album art, else any
  readonly property var stripPlayer: root.players.length === 0 ? null
    : root.players.find(p => p.playbackState === MprisPlaybackState.Playing)
      || root.players.find(p => p.trackArtUrl && p.trackArtUrl.length > 0) || root.players[0]
  // music from the phone (KDE Connect's player): no laptop audio to measure
  readonly property bool fromPhone: !!root.stripPlayer && (root.stripPlayer.dbusName || "").indexOf("kdeconnect") >= 0

  // the card sticks to the last player that played, so pausing in the card
  // doesn't jump to another paused player (a browser tab, say)
  readonly property var playingNow: root.players.find(p => p.playbackState === MprisPlaybackState.Playing) || null
  property var lastPlayed: null
  onPlayingNowChanged: if (root.playingNow) root.lastPlayed = root.playingNow
  Component.onCompleted: if (root.playingNow) root.lastPlayed = root.playingNow
  readonly property var cardPlayer: {
    if (root.players.length === 0) return null
    if (root.playingNow) return root.playingNow
    if (root.lastPlayed && root.players.includes(root.lastPlayed)) return root.lastPlayed
    const withTrack = root.players.filter(p => p.trackTitle && p.trackTitle.length > 0)
    const pool = withTrack.length > 0 ? withTrack : root.players
    return pool.find(p => p.playbackState === MprisPlaybackState.Paused) || pool[0]
  }

  // ---- levels, 0 to 100: only while someone can see the bars ----
  readonly property int barCount: 4
  property var levels: [0, 0, 0, 0]
  Process {
    command: ["cava", "-p", Util.localPath(Qt.resolvedUrl("cava.conf"))]
    running: (root.barsOnScreen || root.cardOpen) && root.playing && !root.fromPhone
    stdout: SplitParser {
      onRead: line => {
        const values = line.split(";").filter(s => s.length > 0).map(Number)
        if (values.length >= root.barCount) root.levels = values.slice(0, root.barCount)
      }
    }
  }

  function fakes() { return root.fake ? ["music"] : [] }
  Command {
    target: "activity.music"
    enabled: !!root.panel && root.panel.isCardHost
    function fake(): void { root.fake = !root.fake }
  }
}
