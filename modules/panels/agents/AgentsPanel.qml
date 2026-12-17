import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../../Island"
import "../../../core/brain/util"

// AI agent usage inside the notch. Left: the agent and its plan, a switch
// when there is more than one, rate limits / credits with reset times.
// Right: wheel of tokens by day, then by model.
// Keys: Left/Right (H/L) switch agent, Up/Down turn the wheel,
// Enter/Space = rescan everything.
Panel {
  id: root
  moduleName: "core.agents"
  manageIpc: false

  readonly property color tint: ThemeColors.notchAccent
  readonly property var providers: usage.providers
  // follow the agent, not its slot, so a late first scan can't swap the view
  property string selectedProviderId: ""
  readonly property int providerIndex: {
    for (let i = 0; i < root.providers.length; i++)
      if (root.providers[i].providerId === root.selectedProviderId) return i
    return 0
  }
  readonly property var provider: root.providers.length > 0 ? root.providers[root.providerIndex] : null
  // a clock for the reset countdowns and "today"
  property double nowMs: Date.now()

  readonly property var limits: (root.provider ? root.provider.limits : []).filter(e => Number((e || {}).percent) >= 0)
    .map(e => ({ title: String(e.title || "") !== "" ? String(e.title) : root.windowTitle(e.label), percent: Number(e.percent), resetAt: String(e.resetsAt || "") }))
  readonly property var balance: root.provider ? root.provider.balance : null
  // red light when the fullest limit is at 90% or under 10% credit is left
  readonly property bool alarming: root.limits.some(w => w.percent >= 0.9)
    || (!!root.balance && root.balance.funded > 0 && root.balance.remaining / root.balance.funded <= 0.1)

  function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }
  function selectProvider(i) {
    const n = root.providers.length
    if (n > 0) root.selectedProviderId = root.providers[((i % n) + n) % n].providerId
  }

  // "Session (5-hour)" / "5h window" / "7-day" / "Monthly" -> Session/Weekly/Monthly
  function windowTitle(label) {
    const t = String(label || "").toLowerCase()
    if (t.indexOf("month") >= 0) return "Monthly"
    if (t.indexOf("30-day") >= 0 || t.indexOf("week") >= 0 || t.indexOf("7-day") >= 0 || t.indexOf("seven") >= 0) return "Weekly"
    if (t.indexOf("session") >= 0 || /(\d+)\s*-?\s*h(?:our)?\b/.test(t) || /(\d+)\s*-?\s*m(?:in(?:ute)?s?)?\b/.test(t)) return "Session"
    const plain = String(label || "").replace(/\s*\(.*\)\s*/, "").trim()
    return plain === "" ? "Limit" : plain
  }
  function duration(ms) {
    const m = Math.floor(ms / 60000), h = Math.floor(m / 60), d = Math.floor(h / 24)
    if (d > 0) return d + "d " + (h % 24) + "h"
    if (h > 0) return h + "h " + (m % 60) + "m"
    return Math.max(1, m) + "m"
  }
  function limitText(w) {
    const pct = w.percent >= 0 ? Math.round(w.percent * 100) + "%" : "—"
    const at = w.resetAt === "" ? NaN : new Date(w.resetAt).getTime()
    const left = isFinite(at) ? at - root.nowMs : -1
    return left > 0 ? pct + " · " + root.duration(left) : pct
  }
  function money(v, currency) {
    const code = String(currency || "USD").toUpperCase()
    const sign = code === "USD" ? "$" : code === "EUR" ? "€" : code === "GBP" ? "£" : code + " "
    const n = Number(v)
    return sign + (isFinite(n) ? n : 0).toFixed(2)
  }
  // the plan under the agent's name
  function plan(p) {
    if (!p) return ""
    if (p.usageStatusText !== "") return p.usageStatusText
    return p.tierLabel === "" ? "Subscription" : p.tierLabel.charAt(0).toUpperCase() + p.tierLabel.slice(1)
  }
  // only when the numbers cover more than this machine
  readonly property string footer: usage.syncStatus !== "" ? usage.syncStatus
    : root.provider && root.provider.syncEnabled && root.provider.syncDeviceCount > 0
      ? "Merged from " + root.provider.syncDeviceCount + " device" + (root.provider.syncDeviceCount === 1 ? "" : "s") : ""

  property int selectedIndex: 0
  readonly property var wheelRows: {
    const out = []
    const p = root.provider
    const now = new Date(root.nowMs)
    const today = now.getFullYear() + "-" + String(now.getMonth() + 1).padStart(2, "0") + "-" + String(now.getDate()).padStart(2, "0")
    const days = p ? p.recentDays : []
    for (let i = days.length - 1; i >= 0; i--) {
      const d = days[i]
      const isToday = String(d.date || "") === today
      const date = new Date(String(d.date || "") + "T00:00:00")
      const name = isToday ? "Today" : isNaN(date.getTime()) ? String(d.date || "") : ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][date.getDay()]
      out.push({ title: name, detail: usage.tokens(Number(d.messageCount || 0)) + " tokens", icon: "󰃭", lit: isToday, section: "TOKENS BY DAY" })
    }
    const models = []
    const byModel = p ? p.modelUsage : {}
    for (const id in byModel) {
      const b = byModel[id] || {}
      models.push({ name: usage.modelName(id), total: Number(b.inputTokens || 0) + Number(b.outputTokens || 0)
                    + Number(b.cacheReadInputTokens || 0) + Number(b.cacheCreationInputTokens || 0) })
    }
    models.sort((a, b) => b.total - a.total)
    for (const m of models.slice(0, 4))
      out.push({ title: m.name, detail: usage.tokens(m.total) + " tokens", icon: "󰧑", lit: false, section: "TOKENS BY MODEL" })
    return out
  }
  onProviderIndexChanged: root.selectedIndex = 0

  function handleKey(event) {
    const k = event.key
    const n = root.wheelRows.length
    if (k === Qt.Key_Down) { if (n > 0) root.selectedIndex = Math.min(n - 1, root.selectedIndex + 1); return true }
    if (k === Qt.Key_Up) { root.selectedIndex = Math.max(0, root.selectedIndex - 1); return true }
    if (k === Qt.Key_Left || k === Qt.Key_H) { if (root.providers.length > 1) root.selectProvider(root.providerIndex - 1); return true }
    if (k === Qt.Key_Right || k === Qt.Key_L) { if (root.providers.length > 1) root.selectProvider(root.providerIndex + 1); return true }
    if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) { usage.update("force"); return true }
    return false
  }

  // the bar slot disappears while no agent has numbers
  visible: root.providers.length > 0
  // closed = the bar button, open = the drill-in layout (NotchWindow sizes from this)
  implicitWidth: root.opened ? layout.width : button.implicitWidth
  implicitHeight: root.opened ? layout.height : button.implicitHeight
  readonly property real notchWidth: layout.width + 32

  onOpenedChanged: if (opened) {
    root.nowMs = Date.now()
    root.selectedIndex = 0
    usage.update("limits")
  }

  AgentsData {
    id: usage
    settings: root.settings
  }
  Timer {
    interval: 30000
    running: root.opened
    repeat: true
    onTriggered: root.nowMs = Date.now()
  }

  // bar button: left = panel, middle = next agent, right = start an agent
  IconButton {
    id: button
    visible: !root.opened
    anchors.fill: parent
    bar: root.bar
    text: "󱚣"
    active: root.alarming
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton) {
        if (root.bar) root.bar.run("morpher-agent --pick")
        root.close()
      } else if (buttonCode === Qt.MiddleButton) root.selectProvider(root.providerIndex + 1)
      else root.toggle()
    }
  }

  // left column width follows its content
  TextMetrics { id: tmTitle; font.family: IslandStyle.font; font.pixelSize: IslandStyle.sizeTitle; font.weight: Font.DemiBold; text: root.provider ? root.provider.providerName : "" }
  TextMetrics { id: tmPhrase; font.family: IslandStyle.font; font.pixelSize: 9; font.bold: true; font.letterSpacing: 1; text: root.plan(root.provider).toUpperCase() }

  SubLayout {
    id: layout
    visible: root.opened
    leftNeed: Math.ceil(Math.max(150, tmTitle.advanceWidth, tmPhrase.advanceWidth + 12, root.providers.length * 70))
    rightNeed: wheel.blockW
    minHeight: 200

    SubHeader {
      tint: root.tint
      width: parent.width
      icon: "󱚣"
      iconLit: !!root.provider && !root.alarming
      title: root.provider ? root.provider.providerName : "Agents"
      phrase: root.provider ? root.plan(root.provider) : "No usage yet"
    }
    SubChoices {
      visible: root.providers.length > 1
      tint: root.tint
      names: root.providers.map(p => p.providerName)
      current: root.providerIndex
      onPicked: i => root.selectProvider(i)
    }
    // sign-in help, only when the collector also reported a problem
    Text {
      visible: !!root.provider && root.provider.authHelpText !== "" && root.provider.usageStatusText !== ""
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: root.provider ? root.provider.authHelpText : ""
      color: "#ff6b6b"
      font.family: IslandStyle.font
      font.pixelSize: IslandStyle.sizeSmall
    }
    Column {
      visible: !!root.balance || root.limits.length > 0
      width: parent.width
      spacing: 10
      SubSlider {
        visible: !!root.balance
        enabled: false
        label: "Credits"
        glyph: "󰄬"
        maxValue: 1
        value: root.balance && root.balance.funded > 0 ? root.clamp(root.balance.remaining / root.balance.funded, 0, 1) : 0
        valueText: root.balance ? root.money(root.balance.remaining, root.balance.currency) : ""
        selected: true
      }
      Repeater {
        model: root.limits
        SubSlider {
          required property var modelData
          enabled: false
          label: modelData.title
          glyph: "󰔟"
          maxValue: 1
          value: root.clamp(modelData.percent, 0, 1)
          valueText: root.limitText(modelData)
          selected: true
        }
      }
    }
    Text {
      visible: text !== ""
      width: parent.width
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: root.footer
      color: IslandStyle.textFaint
      font.family: IslandStyle.font
      font.pixelSize: 9
      elide: Text.ElideRight
    }

    rightContent: SubWheel {
      id: wheel
      tint: root.tint
      anchors.fill: parent
      rows: root.wheelRows
      selectedIndex: root.selectedIndex
      focused: true
      emptyText: "No usage recorded yet"
      onSelectRequested: i => root.selectedIndex = i
      onActivated: i => root.selectedIndex = i
    }
  }
}
