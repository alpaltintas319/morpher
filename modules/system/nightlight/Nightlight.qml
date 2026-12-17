import QtQuick 6.11
import Quickshell.Io
import "../../../core/brain/util"
import "../../../core/compositor"

// Night light through the compositor: 4000 K on, 6500 K + neutral off.
Item {
  id: root

  property var shell: null

  readonly property int nightTemperature: 4000
  readonly property int dayTemperature: 6500
  property bool stateLoaded: false
  property var temperature: null
  readonly property bool enabled: stateLoaded && temperature !== null && temperature < 6000

  property int queued: 0   // temperature waiting while a change runs

  function refresh() { if (!probe.running) probe.running = true }
  function toggle() { setNightlight(!enabled) }

  function setNightlight(on) {
    const temp = on ? nightTemperature : dayTemperature
    temperature = temp
    stateLoaded = true
    if (applyProc.running) queued = temp
    else apply(temp)
  }

  function apply(temp) {
    applyProc.command = Compositor.argv(["night-set", String(Number(temp))].concat(temp === dayTemperature ? ["neutral"] : []))
    applyProc.running = true
  }

  Process {
    id: probe
    command: Compositor.argv(["night-get"])
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const m = String(text || "").match(/[0-9]+/)
        root.temperature = m ? Number(m[0]) : null
        root.stateLoaded = true
      }
    }
    onExited: code => {
      if (code !== 0) { root.temperature = null; root.stateLoaded = true }
    }
  }

  Process {
    id: applyProc
    onExited: {
      if (root.queued) { const t = root.queued; root.queued = 0; root.apply(t) }
      else root.refresh()
    }
  }

  Command {
    target: "nightlight"
    function status(): string { return JSON.stringify({ enabled: root.enabled, temperature: root.temperature }) }
    function refresh(): void { root.refresh() }
    function enable(): string { root.setNightlight(true); return "enabled" }
    function disable(): string { root.setNightlight(false); return "disabled" }
    function toggle(): string { const on = !root.enabled; root.setNightlight(on); return on ? "enabled" : "disabled" }
  }

  Component.onCompleted: refresh()
}
