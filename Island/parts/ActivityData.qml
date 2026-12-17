import QtQuick 6.11

// What every activity's Data starts from. The island knows activities only
// through this: it loads each Data named in modules.json (kind "activity"),
// puts `active` ones in the strip and loads the view files named here.
// The Data declares `active` (in the strip now) itself, and `alerting` /
// `inputOpen` when it has an alert / input view.
Item {
  id: base
  visible: false

  property var panel: null              // the island window, set when it loads the module
  property string activityId: ""        // the strip slot and card name
  property string viewKey: ""           // the property name the view files use for this data

  // view files (empty = none)
  property url activityView: ""         // small view in the strip
  property url cardView: ""             // big view, opened by a click on the strip
  property url alertView: ""            // takes the whole island over everything (while `alerting`)
  property url inputView: ""            // a line that takes the island (while `inputOpen`)
  property url layerView: ""            // an invisible layer over the island (drops, say)

  // the views the island made from them
  property Item activityItem: null
  property Item cardItem: null
  property Item alertItem: null
  property Item inputItem: null
  property Item layerItem: null

  property bool yields: false           // shows only while nothing else is in the strip
  property bool overFullscreen: false   // while true the island shows over a fullscreen window
  property bool shutCardOnEnd: true     // the card closes when the activity ends
  property bool systemCard: false       // the card steps aside for the OSD, a preview, an alert
  property bool cardTakesKeys: false    // the open card gets the keyboard (Esc closes it)
  property bool drivesEdge: false       // the edge line shows this module's progress
  readonly property bool cardOpen: !!base.panel && base.activityId !== "" && base.panel.openCard === base.activityId

  // a click / right click on its strip view; true = handled here
  function stripClick() { return false }
  function stripRightClick() { return false }
  function dismissAlert() { }
  // the island made the card: hook up its signals here
  function cardMade(card) { }
  // the test fakes that are on, for the test menu's ✓ marks
  function fakes() { return [] }

  // ---- for the module's own use ----
  function shutCard() { if (base.panel) base.panel.shutCard(base.activityId) }
  function unhide() { if (base.panel) base.panel.strip.unhide(base.activityId) }
  // back from hidden, in as the newest one (the right side)
  function comeBack() {
    if (!base.panel) return
    base.panel.strip.forceNewest = base.activityId
    base.panel.strip.unhide(base.activityId)
    base.panel.strip.update()
  }
  function module(id) { return base.panel ? base.panel.activity(id) : null }
}
