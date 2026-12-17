import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../Island"
import "../../../core/brain/util"

// Reminders from the morpher-reminder backend: the ones that fired and wait
// for Done, and the ones still to come.
ActivityData {
  id: root
  activityId: "timer"
  viewKey: "reminders"
  activityView: Qt.resolvedUrl("ReminderActivity.qml")
  cardView: Qt.resolvedUrl("ReminderCard.qml")
  inputView: Qt.resolvedUrl("ReminderInput.qml")
  shutCardOnEnd: false
  readonly property real now: root.panel ? root.panel.nowSec : 0   // seconds, ticks every second

  readonly property color tint: IslandStyle.reminder
  readonly property int nearSeconds: 1800   // the strip shows a reminder from 30 min before

  // ---- the list ----
  property var list: ({ reminders: [], due: [] })
  readonly property var fired: root.list.due || []
  readonly property var upcoming: root.list.reminders || []
  readonly property bool isDue: root.fired.length > 0
  overFullscreen: root.isDue              // Time's up is seen over a fullscreen video or game
  readonly property var next: {
    let soonest = null
    for (const r of root.upcoming) if (!soonest || r.at < soonest.at) soonest = r
    return soonest
  }
  // for the card: fired first (oldest first), then upcoming (soonest first)
  readonly property var rows: {
    const byTime = (a, b) => a.at - b.at
    const fired = root.fired.map(r => ({ unit: r.unit, message: r.message, at: r.at, total: 1, due: true })).sort(byTime)
    const upcoming = root.upcoming.map(r => ({ unit: r.unit, message: r.message, at: r.at, total: r.total, due: false })).sort(byTime)
    return fired.concat(upcoming)
  }

  // morpher-reminder calls `activity.reminders refresh` on every change; the poll is a fallback
  function refresh() { if (!reader.running) reader.running = true }
  Process {
    id: reader
    command: ["morpher-reminder", "show", "--json"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { root.list = JSON.parse(this.text) } catch (e) { console.log("[morpher.notch] reminder json: " + e) }
      }
    }
  }
  Timer { interval: 30000; repeat: true; running: true; triggeredOnStart: true; onTriggered: root.refresh() }
  // one just passed its time: the backend fires it within a second
  onNowChanged: if (root.next && root.next.at <= root.now - 2) root.refresh()

  // ---- in the strip or not ----
  readonly property bool wanted: root.isDue || (!!root.next && root.next.at - root.now <= root.nearSeconds)
  property bool shown: false
  readonly property bool active: root.shown
  // Time's up: a hidden reminder comes back as the newest one (right side),
  // so it can't end up waiting off-screen
  onIsDueChanged: if (root.isDue) root.comeBack()
  onLastOneEnded: root.shutCard()
  onEmptied: root.shutCard()
  // after Done / cancel on the last one: the ring drains to 0:00, then it leaves
  property bool ending: false
  // a firing reminder leaves the upcoming list a moment before it shows as fired:
  // wait before hiding, except when the user ended it
  property bool userEnded: false

  onWantedChanged: {
    if (root.wanted) {
      hideLater.stop(); endThenHide.stop(); endingOver.stop()
      root.ending = false
      root.shown = true
    }
    else if (endThenHide.running) {}                     // it hides when the drain is over
    else if (root.userEnded) { hideLater.stop(); root.shown = false }
    else hideLater.restart()
  }
  onShownChanged: if (!root.shown) endingOver.restart()
  Timer { id: hideLater; interval: 3000; onTriggered: root.shown = root.wanted }
  Timer { id: endThenHide; interval: 900; onTriggered: if (!root.wanted) root.shown = false }
  Timer { id: endingOver; interval: 800; onTriggered: if (!root.shown) root.ending = false }   // after the slide-out
  Timer { id: userEndedOver; interval: 4000; onTriggered: root.userEnded = false }

  // ---- actions from the card: snooze (+5), done, cancel ----
  signal lastOneEnded()     // the card has nothing left to show
  function act(action, unit) {
    root.userEnded = true
    userEndedOver.restart()
    if (action !== "snooze" && root.rows.length <= 1) {
      root.ending = true
      endThenHide.restart()
      root.lastOneEnded()
    }
    Quickshell.execDetached(["morpher-reminder", action, unit])
  }
  // +5 empties the list for a moment between remove and re-add
  signal emptied()
  onRowsChanged: if (root.rows.length === 0) emptyLater.restart(); else emptyLater.stop()
  Timer { id: emptyLater; interval: 1500; onTriggered: if (root.rows.length === 0) root.emptied() }

  // the input line in the island (Super + the reminder key, the bar's reminder button)
  property bool inputOpen: false
  function toggleInput() {
    if (root.inputOpen) root.panel.closeInput()
    else { root.panel.clearForInput(); root.inputOpen = true }
  }
  Command {
    target: "activity.reminders"
    enabled: !!root.panel && root.panel.isCardHost
    function remind(): void { root.toggleInput() }
    function refresh(): void { root.refresh() }
  }
}
