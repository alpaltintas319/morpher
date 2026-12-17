import QtQuick 6.11
import QtQuick.Shapes
import "../../../Island"

// The shelf's things as chips. A file: click opens it, right-click shows it in
// the file manager, the bin moves it to the trash (a second click within 2 s
// confirms). A link: click opens it, right-click copies it. Text: click or
// right-click copies it. Any chip drags into another app; × takes it off the
// shelf (a file itself is untouched). A click on a chip's badge selects it:
// dragging a selected chip carries every selected file and link, and the
// header acts on the selection (remove, trash, send to phone).
Card {
  id: root
  required property ShelfData shelf
  signal done()                          // a file was opened or shown: close the card
  wantedWidth: 464
  padX: 16
  padY: 14
  contentHeight: 142

  readonly property color line: "#2a2c36"
  readonly property color quiet: "#7c8199"
  readonly property color chipColor: "#17181f"
  readonly property color danger: "#e5534b"

  // the pointer on the card keeps a card opened by a drag from closing itself
  HoverHandler { enabled: root.open; onHoveredChanged: root.shelf.hovered = hovered }

  component HeadButton: Rectangle {
    id: button
    property string label
    signal clicked()
    width: buttonText.implicitWidth + 20
    height: 26
    radius: IslandStyle.radiusButton
    color: buttonMouse.containsMouse ? root.chipColor : "transparent"
    border { width: 1; color: root.line }
    Behavior on color { ColorAnimation { duration: 120 } }
    Text {
      id: buttonText
      anchors.centerIn: parent
      textFormat: Text.PlainText
      text: button.label
      color: root.tint
      font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal }
    }
    MouseArea { id: buttonMouse; anchors.fill: parent; hoverEnabled: true; onClicked: button.clicked() }
  }

  component ChipButton: Text {
    id: chipButton
    signal clicked()
    width: 24
    height: 24
    anchors.verticalCenter: parent.verticalCenter
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    property color hot: IslandStyle.text
    property bool lit: false
    color: chipButton.lit || chipButtonMouse.containsMouse ? chipButton.hot : root.quiet
    MouseArea { id: chipButtonMouse; anchors.fill: parent; hoverEnabled: true; onClicked: chipButton.clicked() }
  }

  Item {
    id: head
    width: parent.width
    height: 26
    Text {
      anchors.verticalCenter: parent.verticalCenter
      textFormat: Text.PlainText
      text: "Shelf"
      color: "#cfd2de"
      font { family: IslandStyle.font; pixelSize: IslandStyle.sizeCardTitle; weight: Font.DemiBold }
    }
    Row {
      anchors.right: parent.right
      spacing: 8
      readonly property bool picking: root.shelf.selected.length > 0
      HeadButton {
        visible: parent.picking
        label: "×  " + root.shelf.selected.length + " selected"
        onClicked: root.shelf.unselect()
      }
      HeadButton { label: "Remove"; visible: parent.picking; onClicked: root.shelf.removeSelected() }
      HeadButton {
        id: trashPicked
        property bool arming: false
        visible: parent.picking && root.shelf.ownPicked > 0
        label: trashPicked.arming ? "Trash " + root.shelf.ownPicked + "?" : "Trash"
        onClicked: {
          if (trashPicked.arming) { trashPicked.arming = false; disarmPicked.stop(); root.shelf.trashSelected() }
          else { trashPicked.arming = true; disarmPicked.restart() }
        }
        Timer { id: disarmPicked; interval: 2000; onTriggered: trashPicked.arming = false }
      }
      HeadButton {
        visible: root.shelf.phoneConnected && root.shelf.sendable.length > 0
        label: {
          const sh = root.shelf
          if (sh.sendState === "sending") return "Sending…"
          if (sh.sendState === "sent") return "Sent " + sh.sentCount
          if (sh.sendState === "failed") return "Not sent" + (sh.sentCount > 0 ? " (" + sh.sentCount + " ok)" : "")
          return "Send to phone"
        }
        onClicked: root.shelf.sendToPhone()
      }
      HeadButton { label: "Clear"; visible: !parent.picking && root.shelf.count > 0; onClicked: root.shelf.clear() }
      HeadButton { label: "Add files"; visible: !parent.picking; onClicked: root.shelf.pick() }
    }
  }

  Item {
    anchors { top: head.bottom; topMargin: 10; bottom: parent.bottom }
    width: parent.width

    Flickable {
      anchors.fill: parent
      clip: true
      contentHeight: chips.height
      boundsBehavior: Flickable.StopAtBounds
      opacity: root.shelf.dropping ? 0.25 : 1
      Behavior on opacity { NumberAnimation { duration: 140 } }

      Flow {
        id: chips
        width: parent.width
        spacing: 8
        Repeater {
          model: root.shelf.files
          delegate: Rectangle {
            id: chip
            required property var modelData
            readonly property bool gone: chip.modelData.gone
            readonly property string kind: chip.modelData.kind || "file"
            readonly property bool picked: root.shelf.selected.includes(chip.modelData.path)
            // a selected chip carries the whole selection (text stays behind)
            readonly property var carried: chip.picked && root.shelf.selected.length > 1
              ? root.shelf.picked.filter(f => (f.kind || "file") !== "text" && !f.gone) : [chip.modelData]
            readonly property string ext: {
              const name = chip.modelData.name, dot = name.lastIndexOf(".")
              return (dot > 0 ? name.substring(dot + 1) : "file").substring(0, 4).toUpperCase()
            }
            property bool arming: false         // the bin was clicked once
            width: 6 + 26 + 8 + name.width + 4 + (bin.visible ? 24 : 0) + 24 + 4
            height: 38
            radius: 10
            color: chipMouse.containsMouse ? "#20222b" : root.chipColor
            border { width: chip.arming || chip.picked ? 1 : 0; color: chip.arming ? root.danger : root.tint }
            opacity: chip.gone ? 0.45 : 1
            Timer { id: disarm; interval: 2000; onTriggered: chip.arming = false }

            Rectangle {
              id: badge
              x: 6
              anchors.verticalCenter: parent.verticalCenter
              width: 26
              height: 26
              radius: 7
              color: root.tint
              Text {
                id: badgeText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                readonly property string glyph: chip.picked ? "\u{f012c}"              // check: selected
                  : chip.kind === "link" ? "\u{f0339}"                                 // link
                  : chip.kind === "text" ? "\u{f09a8}"                                 // text
                  : chip.modelData.dir ? "\u{f024b}" : ""                              // folder
                text: badgeText.glyph !== "" ? badgeText.glyph : chip.ext               // or the extension
                color: "#0b0b10"
                font {
                  family: badgeText.glyph !== "" ? IslandStyle.iconFont : IslandStyle.font
                  weight: badgeText.glyph !== "" ? Font.Normal : Font.ExtraBold
                  pixelSize: badgeText.glyph !== "" ? 15 : chip.ext.length > 3 ? 8 : 10
                }
              }
            }
            Text {
              id: name
              anchors { left: badge.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
              width: Math.min(implicitWidth, 150)
              elide: chip.kind === "file" ? Text.ElideMiddle : Text.ElideRight   // keeps a file's extension readable
              textFormat: Text.PlainText
              text: chip.modelData.name
              color: IslandStyle.text
              font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal; strikeout: chip.gone }
            }

            // what gets dragged: the file's url. Copy only, so a file manager
            // never moves the original.
            Item {
              id: dragged
              Drag.active: chipMouse.drag.active
              Drag.dragType: Drag.Automatic
              Drag.supportedActions: Qt.CopyAction
              Drag.proposedAction: Qt.CopyAction
              Drag.mimeData: chip.carried.length > 1
                ? { "text/uri-list": chip.carried.map(f => (f.kind === "link" ? f.path : root.shelf.urlOf(f.path)) + "\r\n").join("") }
                : chip.kind === "text" ? { "text/plain": chip.modelData.path }
                : chip.kind === "link" ? { "text/uri-list": chip.modelData.path + "\r\n", "text/plain": chip.modelData.path }
                : { "text/uri-list": root.shelf.urlOf(chip.modelData.path) + "\r\n" }
              Drag.imageSource: chipMouse.picture
              Drag.hotSpot.x: 19
              Drag.hotSpot.y: 19
              Drag.onDragStarted: root.shelf.draggingOut = true
              Drag.onDragFinished: { root.shelf.draggingOut = false; dragged.x = 0; dragged.y = 0 }
            }
            MouseArea {
              id: chipMouse
              property url picture
              anchors.fill: parent
              hoverEnabled: true
              preventStealing: true               // a drag here is a file drag, not a scroll
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              drag.target: chip.gone || (chipMouse.pressedButtons & Qt.RightButton) ? null : dragged
              onPressed: mouse => { if (mouse.button === Qt.LeftButton) badge.grabToImage(result => { chipMouse.picture = result.url }) }
              onClicked: mouse => {
                if (chip.gone) return
                if (mouse.button !== Qt.RightButton) root.shelf.use(chip.modelData)
                else if (chip.kind === "file") root.shelf.reveal(chip.modelData.path)
                else root.shelf.copyText(chip.modelData.path)
                root.done()
              }
            }

            // the badge selects
            MouseArea {
              anchors { fill: badge; margins: -3 }
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.shelf.toggleSelect(chip.modelData.path)
            }

            ChipButton {
              id: bin
              visible: root.shelf.own(chip.modelData)
              anchors.right: remove.left
              text: "\u{f0a7a}"                   // trash-can-outline
              hot: root.danger
              lit: chip.arming
              font { family: IslandStyle.iconFont; pixelSize: 14 }
              onClicked: {
                if (chip.arming) { disarm.stop(); chip.arming = false; root.shelf.trash(chip.modelData.path) }
                else { chip.arming = true; disarm.restart() }
              }
            }
            ChipButton {
              id: remove
              anchors { right: parent.right; rightMargin: 4 }
              text: "×"
              font { family: IslandStyle.font; pixelSize: IslandStyle.sizeTitle }
              onClicked: root.shelf.remove(chip.modelData.path)
            }
          }
        }
      }
    }

    // dashed box: the empty shelf, and the target while files hover over it
    Shape {
      id: dropBox
      anchors.fill: parent
      opacity: root.shelf.dropping || root.shelf.count === 0 ? 1 : 0
      visible: opacity > 0.01
      Behavior on opacity { NumberAnimation { duration: 140 } }
      ShapePath {
        strokeColor: root.shelf.dropping ? root.tint : root.line
        strokeWidth: 1
        strokeStyle: ShapePath.DashLine
        dashPattern: [4, 4]
        fillColor: "transparent"
        PathRectangle { x: 0.5; y: 0.5; width: dropBox.width - 1; height: dropBox.height - 1; radius: 10 }
      }
      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: root.shelf.dropping ? "Drop to keep here" : "Drag files, links or text onto the notch"
        color: root.shelf.dropping ? root.tint : root.quiet
        font { family: IslandStyle.font; pixelSize: IslandStyle.sizeNormal }
      }
    }
  }
}
