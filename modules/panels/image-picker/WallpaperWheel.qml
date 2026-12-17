import QtQuick 6.11
import QtQuick.Effects
import Quickshell.Widgets
import "../../../core/brain/util"
import "../../../Island"

// Wallpaper picker "wheel". WALLPAPER mode only
// (the theme switcher keeps its grid). One row of big 16:9 cards; the
// selected one always sits in the CENTER and is the biggest, neighbors
// shrink and the whole row fades out toward both edges (no hard cut at the
// black border). Left/Right turn the wheel like a tire: it is circular
// (selectAdjacent wraps), so it turns endlessly. Each card carries its own
// name below it: the name follows its card, shrinking + fading as it leaves
// the center, growing + fading in as a new card arrives. No glow.
Item {
  // NOT `wheel`: inside the Repeater delegate, MouseArea's own `wheel` signal
  // shadows an outer id of that name (wheel.picker would be undefined and card
  // clicks would do nothing).
  id: wheelRoot
  required property var picker          // the ImagePickerCard
  required property bool active         // panel.ready: snap (no spin) on open

  // ---- tunables ----
  readonly property real cardW: 280
  readonly property real cardH: Math.round(cardW * 9 / 16)
  readonly property real step1: 258     // center -> first neighbor (px), ~17 px gap
  readonly property real step2: 198     // each further step
  readonly property real edgeFade: 140  // black -> transparent at both edges
  readonly property real nameGap: 12
  readonly property real nameH: 20

  height: cardH + nameGap + nameH

  readonly property var list: wheelRoot.picker.matchedIndices
  readonly property int count: wheelRoot.list.length
  readonly property int selPos: Math.max(0, wheelRoot.list.indexOf(wheelRoot.picker.selectedIndex))

  // unbounded wheel position; target moves by the SHORTEST way round
  property bool anim: false
  property real target: 0
  property real pos: 0
  Behavior on pos { enabled: wheelRoot.anim; IslandSpring { epsilon: 0.002 } }

  function snap() {
    wheelRoot.anim = false
    wheelRoot.target = wheelRoot.selPos
    wheelRoot.pos = wheelRoot.selPos
    wheelRoot.anim = true
  }
  function follow() {
    const n = wheelRoot.count
    if (n === 0) return
    const cur = ((Math.round(wheelRoot.target) % n) + n) % n
    let d = wheelRoot.selPos - cur
    if (d > n / 2) d -= n
    if (d < -n / 2) d += n
    wheelRoot.target += d
    wheelRoot.pos = wheelRoot.target
  }
  onSelPosChanged: wheelRoot.active ? wheelRoot.follow() : wheelRoot.snap()
  onActiveChanged: if (wheelRoot.active) wheelRoot.snap()
  onCountChanged: wheelRoot.snap()

  // circular offset of list position i from the wheel position, in [-n/2, n/2]
  function offsetOf(i) {
    const n = wheelRoot.count
    const raw = i - wheelRoot.pos
    return raw - n * Math.round(raw / n)
  }
  function xOf(d) {
    const a = Math.abs(d)
    return Math.sign(d) * (wheelRoot.step1 * Math.min(a, 1) + wheelRoot.step2 * Math.max(0, a - 1))
  }
  function scaleOf(d) {
    const a = Math.abs(d)
    return 1 - 0.28 * Math.min(a, 1) - 0.16 * Math.max(0, Math.min(a - 1, 1.5))
  }

  Item {
    id: row
    anchors.fill: parent
    clip: true   // outer cards must not reach into the panel padding (past the fade)

    Repeater {
      model: wheelRoot.list
      delegate: Item {
        id: slot
        required property int modelData
        required property int index
        readonly property real d: wheelRoot.offsetOf(slot.index)
        readonly property real ad: Math.abs(slot.d)
        readonly property var img: wheelRoot.picker.images[slot.modelData]
        // only cards near the center are drawn / loaded
        readonly property bool near: slot.ad < 3.2
        visible: slot.near
        z: 10 - slot.ad
        width: wheelRoot.cardW
        height: wheelRoot.height
        x: (row.width - wheelRoot.cardW) / 2 + wheelRoot.xOf(slot.d)
        y: 0

        ClippingRectangle {
          id: thumb
          width: wheelRoot.cardW
          height: wheelRoot.cardH
          radius: IslandStyle.radiusRow
          color: "#171717"
          scale: wheelRoot.scaleOf(slot.d)
          opacity: 1 - 0.3 * Math.min(slot.ad, 2)
          Image {
            anchors.fill: parent
            source: slot.near && slot.img ? Util.fileUrl(slot.img.thumbnailPath || slot.img.filePath) : ""
            sourceSize.width: 640
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
          }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: slot.ad < 0.5 ? wheelRoot.picker.applySelected() : wheelRoot.picker.select(slot.modelData)
          }
        }

        // name: follows its card; full only at the center, shrinks + fades away
        Text {
          textFormat: Text.PlainText
          anchors.horizontalCenter: parent.horizontalCenter
          y: wheelRoot.cardH + wheelRoot.nameGap
          width: wheelRoot.cardW
          horizontalAlignment: Text.AlignHCenter
          elide: Text.ElideRight
          text: slot.img ? wheelRoot.picker.labelForPath(slot.img.filePath) : ""
          color: "white"
          font.family: IslandStyle.font
          font.weight: Font.DemiBold
          font.pixelSize: IslandStyle.sizeNormal
          opacity: Math.max(0, 1 - slot.ad * 1.6)
          scale: 1 - 0.35 * Math.min(slot.ad, 1)
        }
      }
    }
  }

  // soft edge fade: the panel is pure black, so black -> transparent overlays
  // read as the cards fading out (a MultiEffect mask didn't apply). Cards only:
  // names sit below and fade by themselves.
  Rectangle {
    z: 100
    x: 0
    width: wheelRoot.edgeFade
    height: wheelRoot.cardH
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0.0; color: "#000000" }
      GradientStop { position: 1.0; color: "transparent" }
    }
  }
  Rectangle {
    z: 100
    x: wheelRoot.width - wheelRoot.edgeFade
    width: wheelRoot.edgeFade
    height: wheelRoot.cardH
    gradient: Gradient {
      orientation: Gradient.Horizontal
      GradientStop { position: 0.0; color: "transparent" }
      GradientStop { position: 1.0; color: "#000000" }
    }
  }

  // mouse wheel / touchpad turns it too
  WheelHandler {
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    property real acc: 0
    onWheel: (ev) => {
      acc += ev.angleDelta.y + ev.angleDelta.x
      if (Math.abs(acc) >= 120) { wheelRoot.picker.selectAdjacent(acc > 0 ? -1 : 1); acc = 0 }
    }
  }
}
