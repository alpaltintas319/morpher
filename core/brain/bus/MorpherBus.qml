pragma Singleton
import QtQuick 6.11

// Cross-plugin handoff. Morpher 4.0.4 gave third-party plugins a scoped
// shell (no serviceFor() of other plugins, no panelLoaders), so morpher.osd and
// morpher.notifications register their live instances here and morpher.notch reads
// them from here instead.
QtObject {
  property var osd: null
  property var notif: null
  // ONE-ISLAND rule: the card plugin currently shown INSIDE the
  // notch (menu, clipboard, image picker, wifiqr, speed tests...). A plugin
  // sets itself here when it opens; NotchWindow reparents its `cardItem` into
  // the island and morphs to cardWidth/cardHeight. Plugin API:
  //   opened, cardItem, cardWidth, cardHeight, close(), focusKeys(), optional cardReady
  property var card: null
  // drop shelf: held files, shared by every screen (modules/activities/shelf/ShelfData.qml)
  property var shelf: []
  property bool shelfLoaded: false
}
