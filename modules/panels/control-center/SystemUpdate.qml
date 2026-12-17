import QtQuick 6.11
import "../../../core/brain/util"

// Update notice: nothing checks for updates yet, so it stays hidden.
// `morpher-shell core.system-update refresh|clear` are accepted.
Item {
  id: root
  property var bar: null
  property string moduleName: "morpher.system-update"
  property var settings: ({})
  property bool updateAvailable: false
  visible: updateAvailable
  implicitWidth: 0
  implicitHeight: 0

  Command {
    target: "core.system-update"
    function refresh(): void {}
    function clear(): void { root.updateAvailable = false }
  }
}
