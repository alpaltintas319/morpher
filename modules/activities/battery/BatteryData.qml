import QtQuick 6.11
import Quickshell.Services.UPower
import "../../../Island"
import "../../../core/brain/util"

// The laptop battery: its charge, whether the charger is in, and whether it
// is low enough to warn about.
ActivityData {
  id: root
  activityId: "battery"
  viewKey: "battery"
  activityView: Qt.resolvedUrl("BatteryActivity.qml")

  readonly property int lowAt: 20      // percent; the phone uses the same line
  readonly property var device: UPower.displayDevice
  readonly property bool present: !!root.device && root.device.isLaptopBattery

  readonly property real percent: root.faked ? root.fakePercent : root.present ? root.device.percentage * 100 : 0
  readonly property bool pluggedIn: root.faked ? !root.fakeUnplugged : !UPower.onBattery
  readonly property bool low: (root.present || root.faked) && !root.pluggedIn && Math.round(root.percent) <= root.lowAt
  readonly property bool active: root.low
  // plugging in flips `low` too: the strip moves once (its update waits a turn)
  onPluggedInChanged: if (root.panel) { if (root.pluggedIn) root.unhide(); Qt.callLater(root.panel.strip.update) }

  // test fake: morpher-shell activity.battery fake <percent> <unplugged>; percent -1 = real again
  property real fakePercent: -1
  property bool fakeUnplugged: false
  readonly property bool faked: root.fakePercent >= 0
  function fake(percent, unplugged) {
    root.fakePercent = percent
    root.fakeUnplugged = unplugged
  }

  function fakes() { return root.faked ? ["battery"] : [] }
  Command {
    target: "activity.battery"
    enabled: !!root.panel && root.panel.isCardHost
    function fake(percent: real, onBattery: bool): void { root.fake(percent, onBattery) }
  }
}
