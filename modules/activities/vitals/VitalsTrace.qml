import QtQuick 6.11

// Draws vitals traces, several rows on one canvas (one canvas = one glow for
// all of them). rows: [{ key, y, h }]. samples: how much of the CPU heartbeat
// fits the width; the other rows always show their whole buffer.
Canvas {
  id: canvas
  required property VitalsData vitals
  required property var rows
  property int samples: canvas.vitals.beatLength
  readonly property bool isHeartbeat: canvas.rows[0].key === "cpu"

  Connections {
    target: canvas.vitals
    enabled: canvas.visible
    function onSampled() { if (canvas.isHeartbeat) canvas.requestPaint() }
    function onSlowSampled() { if (!canvas.isHeartbeat) canvas.requestPaint() }
  }
  onPaint: {
    const g = canvas.getContext("2d"), w = canvas.width
    g.reset()
    g.lineWidth = 1.6
    g.lineJoin = "bevel"                 // round joins cost a lot with hundreds of points
    for (const row of canvas.rows) {
      const cpu = row.key === "cpu"
      const values = canvas.vitals.traces[row.key], n = cpu ? canvas.samples : values.length, start = values.length - n
      const asleep = row.key === "gpu" && !canvas.vitals.gpuAwake
      g.strokeStyle = cpu ? canvas.vitals.color : canvas.vitals.okColor
      g.globalAlpha = asleep ? 0.35 : cpu ? 1 : 0.85
      g.setLineDash(asleep ? [3, 4] : [])
      g.beginPath()
      if (asleep) {                      // a flat dashed line: two points are enough
        g.moveTo(0, row.y + row.h / 2)
        g.lineTo(w, row.y + row.h / 2)
        g.stroke()
        continue
      }
      for (let i = 0; i < n; i++) {
        const x = i / (n - 1) * w
        // NET sits on a baseline, the others swing around their middle
        const y = row.key === "net" ? row.y + row.h - 3 - values[start + i] * (row.h - 6)
          : row.y + row.h * (cpu ? 0.62 : 0.5) - values[start + i] * row.h * (cpu ? 0.5 : 0.42)
        if (i) g.lineTo(x, y)
        else g.moveTo(x, y)
      }
      g.stroke()
    }
  }
}
