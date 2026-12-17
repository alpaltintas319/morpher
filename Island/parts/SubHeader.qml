import QtQuick 6.11
import ".."

// Submenu header: big icon centered over the title and
// a small rotating phrase, all white. `iconLit` = state -> icon in accent + glow.
// Point phrase-swap animations at `phraseItem`.
Column {
  // state color; panels set their own (Bluetooth blue, power green, ...)
  property color tint: ThemeColors.notchAccent
  id: h
  property string icon: ""
  property string title: ""
  property string phrase: ""
  property bool iconLit: false
  property bool iconDim: false
  property alias phraseItem: phraseText
  spacing: 3

  Item {
    width: parent.width
    height: iconText.implicitHeight
    Loader {
      anchors.fill: iconText
      active: h.iconLit
      sourceComponent: Glow { target: iconText; color: h.tint; strength: 0.8 }
    }
    Text {
      id: iconText
      anchors.horizontalCenter: parent.horizontalCenter
      textFormat: Text.PlainText
      text: h.icon
      color: h.iconLit ? Qt.lighter(h.tint, 1.25) : "white"
      opacity: h.iconDim ? 0.4 : 1
      font.family: IslandStyle.iconFont
      font.pixelSize: IslandStyle.sizeHuge
    }
  }
  Text {
    width: parent.width
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    text: h.title
    color: "white"
    font.family: IslandStyle.font
    font.pixelSize: IslandStyle.sizeTitle
    font.weight: Font.DemiBold
    elide: Text.ElideRight
  }
  Text {
    id: phraseText
    visible: text !== ""
    width: parent.width
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    text: h.phrase.toUpperCase()
    color: IslandStyle.textFaint
    font.family: IslandStyle.font
    font.pixelSize: 9
    font.bold: true
    font.letterSpacing: 1
    elide: Text.ElideRight
  }
}
