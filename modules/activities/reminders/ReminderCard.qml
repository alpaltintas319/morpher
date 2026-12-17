import QtQuick 6.11
import "../../../Island"

// Every reminder, one row each: fired ones (+5, Done) then upcoming ones (+5, ✕).
Card {
  id: root
  required property ReminderData reminders
  tint: root.reminders.tint

  readonly property int rowHeight: 44
  readonly property int rowGap: 6
  readonly property int count: root.reminders.rows.length
  contentHeight: Math.max(1, root.count) * root.rowHeight + Math.max(0, root.count - 1) * root.rowGap

  function clockTime(at) { return Qt.formatTime(new Date(at * 1000), "hh:mm AP") }

  Column {
    width: parent.width
    spacing: root.rowGap
    Repeater {
      model: root.reminders.rows
      delegate: Item {
        id: row
        required property var modelData
        readonly property bool due: row.modelData.due
        readonly property real secondsLeft: row.due ? 0 : Math.max(0, row.modelData.at - root.panel.nowSec)
        width: parent.width
        height: root.rowHeight

        Glow { anchors.fill: ring; target: ring; color: root.tint; strength: row.due ? 1 : 0.4 }
        Ring {
          id: ring
          width: 26
          height: 26
          anchors.verticalCenter: parent.verticalCenter
          thickness: 3
          color: root.tint
          frac: row.due ? 1 : row.secondsLeft / Math.max(1, Math.min(row.modelData.total, root.reminders.nearSeconds))
        }

        Column {
          anchors { left: ring.right; leftMargin: 12; right: buttons.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
          spacing: 2
          Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: row.modelData.message || "Reminder"
            color: IslandStyle.text
            font { family: IslandStyle.font; pixelSize: IslandStyle.sizeCardTitle; weight: Font.DemiBold }
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: row.due ? "Time's up · " + root.clockTime(row.modelData.at)
              : "in " + root.panel.fmtClock(row.secondsLeft) + " · at " + root.clockTime(row.modelData.at)
            color: row.due ? root.tint : IslandStyle.cardDetail
            font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail; features: ({ "tnum": 1 }) }
          }
        }

        Row {
          id: buttons
          anchors { right: parent.right; verticalCenter: parent.verticalCenter }
          spacing: 6
          Repeater {
            model: row.due ? [{ label: "+5", action: "snooze" }, { label: "Done", action: "done" }]
                           : [{ label: "+5", action: "snooze" }, { label: "\u{f0156}", action: "cancel" }]   // ✕
            delegate: Rectangle {
              id: button
              required property var modelData
              readonly property bool main: button.modelData.action === "done"
              readonly property bool isIcon: button.modelData.action === "cancel"
              width: Math.max(32, label.implicitWidth + 20)
              height: 26
              radius: IslandStyle.radiusRow
              color: button.main ? root.tint : mouse.containsMouse ? Qt.rgba(1, 1, 1, 0.16) : Qt.rgba(1, 1, 1, 0.08)
              Behavior on color { ColorAnimation { duration: 120 } }
              Text {
                id: label
                anchors.centerIn: parent
                text: button.modelData.label
                color: button.main ? IslandStyle.background : IslandStyle.text
                font {
                  family: button.isIcon ? IslandStyle.iconFont : IslandStyle.font
                  pixelSize: button.isIcon ? IslandStyle.sizeNormal : IslandStyle.sizeDetail
                  weight: Font.DemiBold
                }
              }
              MouseArea {
                id: mouse
                anchors.fill: parent
                hoverEnabled: true
                onClicked: root.reminders.act(button.modelData.action, row.modelData.unit)
              }
            }
          }
        }
      }
    }
  }
}
