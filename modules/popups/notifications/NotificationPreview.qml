import QtQuick 6.11
import Quickshell
import Quickshell.Widgets
import "../../../Island"

// The preview in the island: picture or app icon, app name, summary — body,
// and the action buttons under it.
Item {
  id: root
  required property PreviewData preview
  property bool shown: false
  readonly property var entry: root.preview.entry

  visible: root.shown
  opacity: visible ? 1 : 0
  Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
  anchors.centerIn: parent
  width: parent.width - 56            // inside the concave top corners
  height: row.implicitHeight + (chips.visible ? chips.height + 6 : 0)

  // the sender's picture (avatar, thumbnail) before the app icon; checked as
  // a string, since an empty url never equals ""
  readonly property string iconSrc: !root.entry ? ""
    : root.entry.image ? root.entry.image
    : root.entry.appIcon ? Quickshell.iconPath(root.entry.appIcon, "") : ""

  Row {
    id: row
    anchors.top: parent.top
    width: parent.width
    spacing: 8

    Rectangle {
      id: iconBox
      visible: root.iconSrc !== ""
      width: visible ? 28 : 0
      height: 28
      radius: IslandStyle.radiusSmall
      color: "#2a2a2a"
      clip: true
      anchors.verticalCenter: parent.verticalCenter
      IconImage {
        anchors.fill: parent
        anchors.margins: 3
        source: root.iconSrc
        asynchronous: true
      }
    }

    Column {
      width: parent.width - (iconBox.visible ? iconBox.width + row.spacing : 0)
      anchors.verticalCenter: parent.verticalCenter
      spacing: 3
      Text {
        textFormat: Text.PlainText
        width: parent.width
        elide: Text.ElideRight
        color: "#aaa"
        font.pixelSize: IslandStyle.sizeSmall
        text: root.entry ? (root.entry.app || "Notification") : ""
      }
      Text {
        textFormat: Text.PlainText
        width: parent.width
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        elide: Text.ElideRight
        color: "white"
        font.pixelSize: IslandStyle.sizeDetail
        text: root.entry ? (root.entry.summary || "") + (root.entry.body ? " — " + String(root.entry.body).replace(/<[^>]*>/g, "") : "") : ""
      }
    }
  }

  Row {
    id: chips
    visible: root.preview.actions.length > 0
    anchors.top: row.bottom
    anchors.topMargin: 6
    anchors.horizontalCenter: parent.horizontalCenter
    height: 22
    spacing: 6
    Repeater {
      model: root.preview.actions
      delegate: Rectangle {
        required property var modelData
        height: 22
        width: label.implicitWidth + 20
        radius: IslandStyle.radiusSmall
        color: mouse.containsMouse ? "#444" : "#2a2a2a"
        Text {
          id: label
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: parent.modelData.text
          color: "white"
          font.pixelSize: IslandStyle.sizeSmall
        }
        MouseArea {
          id: mouse
          anchors.fill: parent
          hoverEnabled: true
          onClicked: {
            root.preview.invoke(root.entry, parent.modelData.identifier)
            root.preview.dismiss()
          }
        }
      }
    }
  }
}
