import QtQuick 6.11
import "../../../Island"

// One row per device in use, naming the apps that use it.
Card {
  id: root
  required property PrivacyData privacy

  readonly property int rowGap: 6
  readonly property var rows: {
    const list = []
    if (root.privacy.camOn) list.push({ glyph: "\u{f05a0}", title: "Camera", apps: root.privacy.camApps, tint: root.privacy.camTint })
    if (root.privacy.micOn) list.push({ glyph: "\u{f036c}", title: "Microphone", apps: root.privacy.micApps, tint: root.privacy.micTint })
    return list
  }
  contentHeight: Math.max(1, root.rows.length) * IslandStyle.rowHeight + Math.max(0, root.rows.length - 1) * root.rowGap

  readonly property var niceNames: ({ pipewire: "PipeWire", wireplumber: "WirePlumber", firefox: "Firefox",
    chromium: "Chromium", discord: "Discord", obs: "OBS", pacat: "parecord" })
  function niceName(app) {
    const name = String(app || "")
    return root.niceNames[name.toLowerCase()] || name.charAt(0).toUpperCase() + name.slice(1)
  }

  Column {
    width: parent.width
    spacing: root.rowGap
    Repeater {
      model: root.rows
      delegate: Item {
        id: row
        required property var modelData
        width: parent.width
        height: IslandStyle.rowHeight

        Glow { anchors.fill: icon; target: icon; color: row.modelData.tint; strength: root.panel.glowStrength }
        Text {
          id: icon
          width: 26
          anchors.verticalCenter: parent.verticalCenter
          horizontalAlignment: Text.AlignHCenter
          text: row.modelData.glyph
          color: row.modelData.tint
          font { family: IslandStyle.iconFont; pixelSize: IslandStyle.sizeIcon }
        }
        Column {
          anchors { left: icon.right; leftMargin: 12; right: parent.right; verticalCenter: parent.verticalCenter }
          spacing: 2
          Text {
            textFormat: Text.PlainText
            text: row.modelData.title
            color: IslandStyle.text
            font { family: IslandStyle.font; pixelSize: IslandStyle.sizeCardTitle; weight: Font.DemiBold }
          }
          Text {
            width: parent.width
            textFormat: Text.PlainText
            elide: Text.ElideRight
            text: "In use by " + row.modelData.apps.map(app => root.niceName(app)).join(", ")
            color: IslandStyle.cardDetail
            font { family: IslandStyle.font; pixelSize: IslandStyle.sizeDetail }
          }
        }
      }
    }
  }
}
