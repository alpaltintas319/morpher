import QtQuick 6.11
import Quickshell
import Quickshell.Wayland
import "../../Island"
import "../compositor"

// The backup bar, only up when the notch failed to load: workspaces, clock,
// and a hint how to get the notch back.
Item {
  id: root

  property var shell: null
  property string morpherPath: ""

  // the host calls these on whatever bar is up
  function summonBarWidget(id) { return false }
  function hideBarWidget(id) { return false }
  function isBarWidgetOpen(id) { return false }
  function panelWidgetIdAt(section, index) { return "" }
  function debugBarGeometry() { return [] }
  function toggleTransparency() { return "no-bar" }

  SystemClock { id: clock; precision: SystemClock.Minutes }

  Variants {
    model: Quickshell.screens

    PanelWindow {
      required property var modelData
      screen: modelData
      anchors { top: true; left: true; right: true }
      implicitHeight: IslandStyle.barSize("size-horizontal", 26)
      color: ThemeColors.background
      WlrLayershell.namespace: "morpher-fallback-bar"
      WlrLayershell.layer: WlrLayer.Top

      Row {
        anchors.left: parent.left
        anchors.leftMargin: IslandStyle.space(8)
        anchors.verticalCenter: parent.verticalCenter
        spacing: IslandStyle.space(4)

        Repeater {
          model: Compositor.workspaces
          delegate: Text {
            required property var modelData
            visible: modelData.id > 0
            text: modelData.id
            color: modelData.focused ? ThemeColors.accent : ThemeColors.foreground
            font.family: IslandStyle.panelFont
            font.pixelSize: IslandStyle.panelText.body
            font.bold: modelData.focused
            leftPadding: IslandStyle.space(4)
            rightPadding: IslandStyle.space(4)
            MouseArea { anchors.fill: parent; onClicked: modelData.activate() }
          }
        }
      }

      Text {
        anchors.centerIn: parent
        text: Qt.formatDateTime(clock.date, "dddd HH:mm")
        color: ThemeColors.foreground
        font.family: IslandStyle.panelFont
        font.pixelSize: IslandStyle.panelText.body
      }

      Text {
        anchors.right: parent.right
        anchors.rightMargin: IslandStyle.space(10)
        anchors.verticalCenter: parent.verticalCenter
        text: "notch failed to load · morpher-shell-restart"
        color: ThemeColors.urgent
        font.family: IslandStyle.panelFont
        font.pixelSize: IslandStyle.panelText.bodySmall
      }
    }
  }
}
