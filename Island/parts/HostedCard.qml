import QtQuick 6.11
import ".."
import "../../core/brain/bus"

// A plugin's card shown inside the notch (speed test, emoji, Wi-Fi QR...).
// While `opened`, the notch takes `cardItem` into the island, sizes the island
// to cardWidth x cardHeight, gives it the keys through focusKeys(), and closes
// it with close(). A card may add `cardReady` to make the notch wait.
// Only one card fits: with closeWhenReplaced, a card still open when another
// takes its place closes for real (so a waiting picker gets its answer).
Item {
  id: root
  visible: false
  property bool opened: false
  property Item cardItem: null
  property real cardWidth: 0
  property real cardHeight: 0
  property bool closeWhenReplaced: false
  signal closeRequested()
  function close() { root.closeRequested() }
  function focusKeys() { if (root.cardItem) root.cardItem.forceActiveFocus() }
  onOpenedChanged: if (root.opened) MorpherBus.card = root
  Component.onDestruction: if (MorpherBus.card === root) MorpherBus.card = null
  Connections {
    target: MorpherBus
    enabled: root.closeWhenReplaced
    function onCardChanged() { if (root.opened && MorpherBus.card !== root) root.close() }
  }
}
