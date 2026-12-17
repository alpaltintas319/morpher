import QtQuick 6.11
import Quickshell.Io
import "../../core/brain/util"

// What every panel module builds on: whether it is open, its settings block
// from shell.json, and an IPC target (open/close/toggle) under its name.
Item {
  id: root

  property QtObject bar: null
  property string moduleName: ""
  property var settings: ({})
  property string ipcTarget: ""
  property bool manageIpc: true
  // false for a copy that only shows a glyph (the control center's status
  // row): the panel's commands belong to the copy that opens (the drill-in)
  property bool ipcOwner: true
  property alias controller: openState

  readonly property bool opened: openState.open

  function open() { openState.open = true }
  function close() { openState.open = false }
  function toggle() { openState.open = !openState.open }

  function switchPanel(direction) {
    return !!(bar && typeof bar.switchPanelFrom === "function" && bar.switchPanelFrom(root, direction))
  }

  function setting(name, fallback) {
    const v = settings ? settings[name] : undefined
    return v === undefined || v === null ? fallback : v
  }

  QtObject {
    id: openState
    property bool open: false
    function show() { open = true }
    function hide() { open = false }
    function toggle() { open = !open }
  }

  Command {
    enabled: root.manageIpc && root.ipcOwner && root.ipcTarget !== ""
    target: root.ipcTarget
    function open(): void { root.open() }
    function show(): void { root.open() }
    function close(): void { root.close() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
  }
}
