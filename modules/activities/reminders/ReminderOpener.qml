import QtQuick 6.11
import Quickshell

// The shell's reminder overlay (core.reminders, e.g. the bar's reminder
// button): the input lives inside the notch, so opening this only asks the
// notch to show it and hides the overlay again.
Item {
  id: root
  property var shell: null
  property var manifest: null
  property bool opened: false

  function open(payloadJson) {
    Quickshell.execDetached(["morpher-shell", "-q", "activity.reminders", "remind"])
    if (root.shell && typeof root.shell.hide === "function")
      Qt.callLater(() => root.shell.hide(root.manifest?.id || "morpher.reminders"))
  }
  function toggle() { root.open("{}") }
  function close() { root.opened = false }
  function dismiss() { root.close() }
}
