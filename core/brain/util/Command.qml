import QtQuick 6.11
import Quickshell.Io

// An IPC target reachable through morpher-shell's fast socket.
IpcHandler {
  id: handler
  Component.onCompleted: Commands.register(handler)
  Component.onDestruction: Commands.unregister(handler)
}
