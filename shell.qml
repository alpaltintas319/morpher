import QtQuick
import Quickshell

// Morpher. Everything is loaded by file:// path so all files share one set of
// singletons and see the other files in their folder; Quickshell's own qs:
// paths do neither for files it was not told about at startup.
ShellRoot {
  Loader { source: "file://" + Quickshell.shellDir + "/core/brain/Host.qml" }
}
