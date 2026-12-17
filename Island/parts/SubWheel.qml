import QtQuick 6.11
import ".."

// Generic vertical wheel for the submenus. rows: [{ title, detail, icon, lit, section,
// lock, failed }]. lit = state -> icon in accent + glow. Section labels sit
// above the first row of each section with a small gap that slides as the
// wheel crosses it. The selected row stays centered; when `focused`, its name
// is full white with a soft white glow.
Item {
  // state color; panels set their own (Bluetooth blue, power green, ...)
  property color tint: ThemeColors.notchAccent
  id: w
  property var rows: []
  property int selectedIndex: 0
  property bool focused: false
  property string emptyText: "Nothing here"
  // no icon column, text centered (tray menu)
  property bool plain: false
  signal activated(int index)
  signal selectRequested(int index)
  signal secondary(int index)

  clip: true
  readonly property real rowH: w.plain ? 24 : 40
  readonly property real step1: w.plain ? 25 : 46
  readonly property real step2: w.plain ? 22 : 38
  readonly property real visibleReach: w.plain ? 1.5 : 3.4
  readonly property real sectionGap: 22
  readonly property int count: w.rows ? w.rows.length : 0
  readonly property int selPos: Math.max(0, Math.min(w.selectedIndex, w.count - 1))
  property bool anim: false
  // widest row -> one left edge for every row, whole block centered
  property real blockW: 0
  function recalcBlock() {
    var m = 0
    for (var i = 0; i < rep.count; i++) { var it = rep.itemAt(i); if (it) m = Math.max(m, it.contentW) }
    w.blockW = m
  }
  property real pos: 0
  Behavior on pos { enabled: w.anim; WheelSpring {} }
  onSelPosChanged: w.pos = w.selPos
  function snap() { w.anim = false; w.pos = w.selPos; w.anim = true }
  Component.onCompleted: w.snap()
  onVisibleChanged: if (w.visible) w.snap()

  // indices where a new section starts (excluding 0)
  readonly property var boundaries: {
    var b = []
    for (var i = 1; i < w.count; i++) if ((w.rows[i].section || "") !== (w.rows[i - 1].section || "")) b.push(i)
    return b
  }
  function gapShift(i) {
    var s = 0
    for (var k = 0; k < w.boundaries.length; k++) {
      var b = w.boundaries[k]
      if (i >= b) s += w.sectionGap
      s -= w.sectionGap * Math.max(0, Math.min(1, w.pos - (b - 1)))
    }
    return s
  }
  function yOf(d) {
    var a = Math.abs(d)
    return Math.sign(d) * (w.step1 * Math.min(a, 1) + w.step2 * Math.max(0, a - 1))
  }

  Repeater {
    id: rep
    model: w.rows
    onCountChanged: Qt.callLater(w.recalcBlock)
    delegate: Item {
      id: row
      required property var modelData
      required property int index
      readonly property real d: row.index - w.pos
      readonly property real ad: Math.abs(row.d)
      readonly property bool centered: row.ad < 0.5
      readonly property bool navSel: row.centered && w.focused
      readonly property bool lit: !!row.modelData.lit
      readonly property real contentW: (w.plain ? 12 : 4 + 28 + 8) + Math.min(220, Math.ceil(Math.max(titleMetrics.advanceWidth, detailMetrics.advanceWidth))) + (lockIcon.visible ? 6 + 16 + 8 : 2)
      // natural text widths (Text.implicitWidth follows the set width once elided)
      TextMetrics { id: titleMetrics; font.family: IslandStyle.font; font.pixelSize: IslandStyle.sizeNormal; font.weight: Font.DemiBold; text: row.modelData.title || "" }
      TextMetrics { id: detailMetrics; font.family: IslandStyle.font; font.pixelSize: 9; text: row.modelData.detail || "" }
      onContentWChanged: Qt.callLater(w.recalcBlock)
      readonly property string sectionTitle: row.modelData.section && (row.index === 0 || w.boundaries.indexOf(row.index) >= 0) ? row.modelData.section : ""
      visible: row.ad < w.visibleReach
      width: w.width
      height: w.rowH
      y: w.height / 2 - w.rowH / 2 + w.yOf(row.d) + w.gapShift(row.index)
      opacity: 1 - 0.25 * Math.min(row.ad, 2.6)

      Text {
        visible: row.sectionTitle !== ""
        anchors.bottom: parent.top
        anchors.bottomMargin: 1
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: row.sectionTitle
        color: IslandStyle.textFaint
        font.family: IslandStyle.font
        font.pixelSize: 9
        font.bold: true
        font.letterSpacing: 1
      }
      // row = the Wi-Fi network row look: icon at the left,
      // name + detail next to it, lock on the right, row spans the half.
      // block = widest row, centered in the half -> equal space both sides
      // (Wi-Fi gets that balance from its lock icon; these have none)
      Item {
        id: body
        x: Math.max(0, Math.round((w.width - w.blockW) / 2))
        width: Math.min(w.width, w.blockW)
        height: parent.height
        scale: 1 - 0.12 * Math.min(row.ad, 1) - 0.08 * Math.max(0, Math.min(row.ad - 1, 1.6))
        Loader {
          anchors.fill: sig
          active: row.lit
          sourceComponent: Glow { target: sig; color: w.tint; strength: 1 }
        }
        Loader {
          anchors.fill: nameCol
          active: row.navSel
          sourceComponent: Glow { target: nameCol; color: "white"; strength: 0.35 }
        }
        Text {
          id: sig
          textFormat: Text.PlainText
          text: row.modelData.icon || ""
          color: row.lit ? Qt.lighter(w.tint, 1.25) : IslandStyle.textFaint
          font.family: IslandStyle.iconFont
          font.pixelSize: IslandStyle.sizeTitle
          visible: !w.plain
          width: w.plain ? 0 : 28
          horizontalAlignment: Text.AlignHCenter
          anchors.left: parent.left
          anchors.leftMargin: w.plain ? 6 : 4
          anchors.verticalCenter: parent.verticalCenter
        }
        Column {
          id: nameCol
          anchors.left: sig.right
          anchors.leftMargin: w.plain ? 0 : 8
          anchors.right: lockIcon.left
          anchors.rightMargin: lockIcon.visible ? 6 : 0
          anchors.verticalCenter: parent.verticalCenter
          spacing: 1
          Text {
            id: titleText
            width: parent.width
            textFormat: Text.PlainText
            text: row.modelData.title || ""
            horizontalAlignment: w.plain ? Text.AlignHCenter : Text.AlignLeft
            color: row.modelData.disabled ? Qt.rgba(1, 1, 1, 0.3) : (row.lit || row.navSel ? "white" : IslandStyle.textDetail)
            font.family: IslandStyle.font
            font.pixelSize: IslandStyle.sizeNormal
            font.weight: row.lit || row.navSel ? Font.DemiBold : Font.Medium
            elide: Text.ElideRight
          }
          Text {
            id: detailText
            visible: text !== ""
            width: parent.width
            textFormat: Text.PlainText
            text: row.modelData.detail || ""
            horizontalAlignment: w.plain ? Text.AlignHCenter : Text.AlignLeft
            color: row.modelData.failed ? "#ff6b6b" : IslandStyle.textFaint
            font.family: IslandStyle.font
            font.pixelSize: 9
            elide: Text.ElideRight
          }
        }
        Text {
          id: lockIcon
          visible: !!row.modelData.lock
          textFormat: Text.PlainText
          text: row.modelData.lock || ""
          color: IslandStyle.textFaint
          font.family: IslandStyle.iconFont
          font.pixelSize: IslandStyle.sizeDetail
          width: visible ? 16 : 0
          anchors.right: parent.right
          anchors.rightMargin: visible ? 8 : 0
          anchors.verticalCenter: parent.verticalCenter
        }
      }
      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (ev) => {
          if (ev.button === Qt.RightButton) { w.secondary(row.index); return }
          if (row.centered) w.activated(row.index)
          else w.selectRequested(row.index)
        }
      }
    }
  }

  Text {
    visible: w.count === 0
    anchors.centerIn: parent
    width: parent.width - 20
    horizontalAlignment: Text.AlignHCenter
    wrapMode: Text.WordWrap
    textFormat: Text.PlainText
    text: w.emptyText
    color: IslandStyle.textDetail
    font.family: IslandStyle.font
    font.pixelSize: IslandStyle.sizeDetail
  }
  Rectangle {
    z: 100; width: parent.width; height: w.plain ? 16 : 48; anchors.top: parent.top
    gradient: Gradient { GradientStop { position: 0.0; color: "#000000" } GradientStop { position: 1.0; color: "transparent" } }
  }
  Rectangle {
    z: 100; width: parent.width; height: w.plain ? 16 : 48; anchors.bottom: parent.bottom
    gradient: Gradient { GradientStop { position: 0.0; color: "transparent" } GradientStop { position: 1.0; color: "#000000" } }
  }
  WheelHandler {
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    property real acc: 0
    onWheel: (ev) => {
      acc += ev.angleDelta.y
      if (Math.abs(acc) >= 120 && w.count > 0) {
        w.selectRequested(Math.max(0, Math.min(w.count - 1, w.selPos + (acc > 0 ? -1 : 1))))
        acc = 0
      }
    }
  }
}
