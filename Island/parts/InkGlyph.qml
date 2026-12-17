import QtQuick 6.11

// A glyph centered by its ink, not its font box. With paintedSize set, the ink
// is scaled so its longer side is paintedSize (capped by the item size).
Item {
  id: root

  property string text: ""
  property string fontFamily: "monospace"
  property real fontSize: 12
  property real paintedSize: 0
  property color color: "white"

  readonly property int renderedFontSize: Math.max(1, Math.round(fontSize))
  // measured at 100x for an exact ink box
  TextMetrics {
    id: metrics
    font.family: root.fontFamily
    font.pixelSize: root.renderedFontSize * 100
    text: root.text
  }
  readonly property real inkX: metrics.tightBoundingRect.x / 100
  readonly property real inkY: metrics.tightBoundingRect.y / 100
  readonly property real inkW: Math.max(1, metrics.tightBoundingRect.width / 100)
  readonly property real inkH: Math.max(1, metrics.tightBoundingRect.height / 100)
  readonly property real inkScale: paintedSize > 0 ? Math.min(paintedSize, width, height) / Math.max(inkW, inkH) : 1
  readonly property real paintedWidth: inkW * inkScale
  readonly property real paintedHeight: inkH * inkScale

  Text {
    id: glyph
    textFormat: Text.PlainText
    text: root.text
    color: root.color
    font.family: root.fontFamily
    font.pixelSize: root.renderedFontSize
    transformOrigin: Item.TopLeft
    scale: root.inkScale
    x: root.width / 2 - (root.inkX + root.inkW / 2) * root.inkScale
    y: root.paintedSize > 0
      ? root.height / 2 - (baselineOffset + root.inkY + root.inkH / 2) * root.inkScale
      : Math.round((root.height - height) / 2)
    renderType: root.paintedSize > 0 ? Text.QtRendering : Text.NativeRendering
  }
}
