import QtQuick 6.11
import "../../../Island"

// Vertical menu "wheel": the wallpaper wheel turned
// upright. The selected row always sits in the CENTER inside a fixed white
// pill (text inside the pill is drawn black by a second, clipped copy of the
// rows), neighbors shrink + fade toward the top/bottom edges. Up/Down turn
// it (MenuCard keys), mouse wheel turns it, click a side row = select,
// click the center row = activate. Circular only when there are enough rows
// to fill the visible window (else a short list would show duplicates).
Item {
  // NOT `wheel`: inside the Repeater delegate, MouseArea's own `wheel` signal
  // shadows an outer id of that name (row clicks would do nothing).
  id: wheelRoot
  required property var menu        // MenuCard
  required property var model       // its displayModel
  required property bool active     // panel.grown: snap (no spin) while opening
  // script pick mode: no icons, text centered, detail always
  property bool plain: false

  // ---- tunables ----
  readonly property real rowH: wheelRoot.plain ? 24 : 38
  readonly property real step1: wheelRoot.plain ? 25 : 42   // center -> first neighbor
  readonly property real step2: wheelRoot.plain ? 22 : 36   // each further step
  readonly property real edgeFade: wheelRoot.plain ? 16 : 46
  readonly property real visibleReach: wheelRoot.plain ? 1.5 : 2.6

  readonly property int count: wheelRoot.model ? wheelRoot.model.count : 0
  readonly property bool circular: wheelRoot.count >= 6
  readonly property int selPos: Math.max(0, Math.min(wheelRoot.menu.selectedIndex, wheelRoot.count - 1))
  readonly property real centerY: height / 2

  property bool anim: false
  property real target: 0
  property real pos: 0
  // snappy, no overshoot (the notch spring wobbled the row inside the pill);
  // a spring keeps velocity when keys are pressed faster than it settles
  Behavior on pos { enabled: wheelRoot.anim; WheelSpring {} }

  function snap() {
    wheelRoot.anim = false
    wheelRoot.target = wheelRoot.selPos
    wheelRoot.pos = wheelRoot.selPos
    wheelRoot.anim = true
  }
  function follow() {
    const n = wheelRoot.count
    if (n === 0) return
    if (!wheelRoot.circular) { wheelRoot.target = wheelRoot.selPos; wheelRoot.pos = wheelRoot.target; return }
    const cur = ((Math.round(wheelRoot.target) % n) + n) % n
    let d = wheelRoot.selPos - cur
    if (d > n / 2) d -= n
    if (d < -n / 2) d += n
    wheelRoot.target += d
    wheelRoot.pos = wheelRoot.target
  }
  onSelPosChanged: wheelRoot.active ? wheelRoot.follow() : wheelRoot.snap()
  onActiveChanged: if (wheelRoot.active) wheelRoot.snap()
  // Rebuilds recreate the rows. Snap only when the CONTENT really changed
  // (other menu, other search, other row count) — background guard/provider
  // refreshes keep the wheel where it is (else they kill a running scroll).
  property string lastMenu: ""
  property string lastFilter: ""
  property int lastCount: -1
  Connections {
    target: wheelRoot.menu
    function onLayoutSerialChanged() {
      Qt.callLater(function() {
        if (wheelRoot.menu.activeMenu !== wheelRoot.lastMenu || wheelRoot.menu.filterText !== wheelRoot.lastFilter || wheelRoot.count !== wheelRoot.lastCount) {
          wheelRoot.lastMenu = wheelRoot.menu.activeMenu
          wheelRoot.lastFilter = wheelRoot.menu.filterText
          wheelRoot.lastCount = wheelRoot.count
          wheelRoot.snap()
        }
      })
    }
  }

  function offsetOf(i) {
    const raw = i - wheelRoot.pos
    if (!wheelRoot.circular) return raw
    const n = wheelRoot.count
    return raw - n * Math.round(raw / n)
  }
  function yOf(d) {
    const a = Math.abs(d)
    return Math.sign(d) * (wheelRoot.step1 * Math.min(a, 1) + wheelRoot.step2 * Math.max(0, a - 1))
  }
  function scaleOf(d) {
    const a = Math.abs(d)
    return 1 - 0.12 * Math.min(a, 1) - 0.09 * Math.max(0, Math.min(a - 1, 1.6))
  }

  // the centre row is full white, rows further out fade toward the detail grey
  function mix(a, b, t) { return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1) }

  component RowContent: Item {
    id: rc
    required property int index
    required property string label
    required property string icon
    required property string iconFont
    required property string appIcon
    required property string kind
    required property string detail
    readonly property real focusT: Math.max(0, 1 - Math.abs(wheelRoot.offsetOf(rc.index)) * 1.4)
    // right side plain white, no glow; selected = full white
    readonly property color ink: wheelRoot.mix(IslandStyle.textDetail, Qt.rgba(1, 1, 1, 1), rc.focusT)
    readonly property real d: wheelRoot.offsetOf(rc.index)
    readonly property real ad: Math.abs(rc.d)
    readonly property bool near: rc.ad < wheelRoot.visibleReach
    readonly property bool isApp: rc.kind === "app"
    readonly property bool showDetail: (wheelRoot.plain && rc.detail.length > 0) || (wheelRoot.menu.filterText.length > 0 || rc.kind === "calc") && rc.detail.length > 0 && rc.detail !== wheelRoot.menu.menuTitle && rc.detail !== wheelRoot.menu.menuTrail + " › " + wheelRoot.menu.menuTitle
    visible: rc.near
    width: wheelRoot.width
    height: wheelRoot.rowH
    y: wheelRoot.centerY - wheelRoot.rowH / 2 + wheelRoot.yOf(rc.d)
    scale: wheelRoot.scaleOf(rc.d)
    opacity: 1 - 0.34 * Math.min(rc.ad, 2.4)

    Item {
    id: body
    anchors.fill: parent

    Text {
      id: glyph
      visible: !wheelRoot.plain && !rc.isApp && rc.icon.length > 0
      textFormat: Text.PlainText
      text: rc.icon
      color: rc.ink
      font.family: rc.iconFont.length > 0 ? rc.iconFont : IslandStyle.font
      font.pixelSize: 17
      width: 30
      horizontalAlignment: Text.AlignHCenter
      anchors.left: parent.left
      anchors.leftMargin: 8
      anchors.verticalCenter: parent.verticalCenter
    }
    Image {
      visible: rc.isApp
      width: 20; height: 20
      anchors.left: parent.left
      anchors.leftMargin: 13
      anchors.verticalCenter: parent.verticalCenter
      fillMode: Image.PreserveAspectFit
      sourceSize.width: width * Screen.devicePixelRatio
      sourceSize.height: height * Screen.devicePixelRatio
      source: rc.isApp && rc.near && wheelRoot.menu.appLibrary ? wheelRoot.menu.appLibrary.iconSource(rc.appIcon) : ""
      asynchronous: true
    }
    Column {
      anchors.left: parent.left
      anchors.leftMargin: wheelRoot.plain ? 12 : 44
      anchors.right: chevron.left
      anchors.rightMargin: 6
      anchors.verticalCenter: parent.verticalCenter
      spacing: 1
      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: rc.label
        horizontalAlignment: wheelRoot.plain ? Text.AlignHCenter : Text.AlignLeft
        color: rc.ink
        font.family: IslandStyle.font
        font.pixelSize: 14
        font.weight: rc.focusT > 0.5 ? Font.DemiBold : Font.Medium
        elide: Text.ElideRight
      }
      Text {
        visible: rc.showDetail
        width: parent.width
        textFormat: Text.PlainText
        text: rc.detail
        horizontalAlignment: wheelRoot.plain ? Text.AlignHCenter : Text.AlignLeft
        color: rc.ink
        opacity: 0.55
        font.family: IslandStyle.font
        font.pixelSize: IslandStyle.sizeSmall
        elide: Text.ElideRight
      }
    }
    Text {
      id: chevron
      textFormat: Text.PlainText
      text: rc.kind === "menu" || rc.kind === "link" ? "›" : ""
      color: rc.ink
      opacity: 0.45
      font.family: IslandStyle.font
      font.pixelSize: 17
      width: wheelRoot.plain ? 0 : 14
      anchors.right: parent.right
      anchors.rightMargin: wheelRoot.plain ? 6 : 10
      anchors.verticalCenter: parent.verticalCenter
    }
    }
  }

  // ---- rows + click targets ----
  Item {
    id: rows
    anchors.fill: parent
    clip: true
    Repeater {
      model: wheelRoot.model
      delegate: RowContent {
        id: whiteRow
        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: {
            wheelRoot.menu.cursorActive = true
            if (whiteRow.ad < 0.5) wheelRoot.menu.activateIndex(whiteRow.index, true)
            else wheelRoot.menu.selectedIndex = whiteRow.index
          }
        }
      }
    }
  }

  // soft top/bottom fade (panel is pure black)
  Rectangle {
    z: 100
    width: wheelRoot.width; height: wheelRoot.edgeFade
    anchors.top: parent.top
    gradient: Gradient {
      GradientStop { position: 0.0; color: "#000000" }
      GradientStop { position: 1.0; color: "transparent" }
    }
  }
  Rectangle {
    z: 100
    width: wheelRoot.width; height: wheelRoot.edgeFade
    anchors.bottom: parent.bottom
    gradient: Gradient {
      GradientStop { position: 0.0; color: "transparent" }
      GradientStop { position: 1.0; color: "#000000" }
    }
  }

  // empty state
  Text {
    visible: wheelRoot.count === 0
    anchors.centerIn: parent
    width: parent.width - 20
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    text: wheelRoot.menu.filterText ? "No matches" : "Nothing here yet"
    color: "white"
    opacity: 0.6
    font.family: IslandStyle.font
    font.pixelSize: IslandStyle.sizeNormal
    elide: Text.ElideRight
  }

  WheelHandler {
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    property real acc: 0
    onWheel: (ev) => {
      acc += ev.angleDelta.y
      if (Math.abs(acc) >= 120) { wheelRoot.menu.select(acc > 0 ? -1 : 1); acc = 0 }
    }
  }
}
