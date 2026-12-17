import QtQuick 6.11
import "../../../Island"

// Camera and microphone icons: grey while idle, glowing while in use.
Activity {
  id: root
  required property PrivacyData privacy
  activityId: "privacy"
  width: icons.width

  Row {
    id: icons
    anchors.centerIn: parent
    spacing: 16
    Repeater {
      model: [
        { glyph: "\u{f05a0}", on: root.privacy.camOn, tint: root.privacy.camTint },   // webcam
        { glyph: "\u{f036c}", on: root.privacy.micOn, tint: root.privacy.micTint }    // microphone
      ]
      delegate: Item {
        id: device
        required property var modelData
        width: 18
        height: root.height
        Glow {
          anchors.fill: glyph
          target: glyph
          color: device.modelData.tint
          strength: device.modelData.on ? root.panel.glowStrength : 0
          Behavior on strength { NumberAnimation { duration: 250 } }
        }
        Text {
          id: glyph
          anchors.centerIn: parent
          text: device.modelData.glyph
          color: device.modelData.on ? device.modelData.tint : "#666"
          Behavior on color { ColorAnimation { duration: 250 } }
          font { family: IslandStyle.iconFont; pixelSize: IslandStyle.sizeTitle }
        }
      }
    }
  }
}
