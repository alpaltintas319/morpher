pragma Singleton
import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "../../core/compositor"

// Every color, text size and measure of the notch. Change a look here only.
QtObject {
  // colors with a meaning
  readonly property color alert: "#ff4d4d"      // error, failed, recording, missed call
  readonly property color warning: "#ff9e3b"    // low battery
  readonly property color reminder: "#ffd43b"
  readonly property color good: "#5bd96b"       // charging, microphone, calls
  readonly property color wifi: "#2dd4bf"
  readonly property color bluetooth: "#0082fc"  // also camera
  readonly property color audio: "#8b5cf6"

  // neutral colors
  readonly property color background: "#000000"
  readonly property color text: "#ffffff"
  readonly property color textDetail: Qt.rgba(1, 1, 1, 0.6)
  readonly property color textFaint: Qt.rgba(1, 1, 1, 0.38)
  readonly property color cardDetail: "#9aa0b8"   // second line in a card
  readonly property color fill: Qt.rgba(1, 1, 1, 0.12)

  // text
  readonly property string font: "Inter"
  readonly property int borderWidth: 1           // outlines (confirm box)
  readonly property string iconFont: "Symbols Nerd Font"
  readonly property int sizeSmall: 10
  readonly property int sizeDetail: 12
  readonly property int sizeNormal: 13
  readonly property int sizeCardTitle: 14
  readonly property int sizeTitle: 16
  readonly property int sizeIcon: 20
  readonly property int sizeBig: 24
  readonly property int sizeHuge: 30

  // rounded corners
  readonly property real radiusBar: 3
  readonly property real radiusSmall: 6
  readonly property real radiusButton: 8
  readonly property real radiusRow: 13

  // island outline
  readonly property real topRadius: 12
  readonly property real bottomRadius: 14

  // measures
  readonly property int idleHeight: 36
  readonly property int cardWidth: 404
  readonly property int cardWide: 480
  readonly property int cardPad: 18
  readonly property int cardPadSide: 20
  readonly property int activityPad: 14
  readonly property int activityHeight: 22
  readonly property int windowPad: 14
  readonly property int rowHeight: 40

  // content starts this small and pops to full size
  readonly property real popFrom: 0.94

  // ---- panels and windows follow the Text size slider ----
  // `[font] base-size` (12 = 100 %) from the theme's shell.toml, overridden by
  // ~/.config/morpher/settings/shell.toml (the monitor panel's slider writes
  // it). Themes may also pin single sizes ([font] / [spacing] / [bar] keys).
  // Everything above stays fixed.
  id: style
  property var themeValues: ({})
  readonly property int textBase: {
    const n = parseInt(themeValues["font.base-size"], 10)
    return isFinite(n) && n >= 1 ? n : 12
  }
  readonly property real fontScale: Math.max(1 / 12, textBase / 12)
  readonly property real textScale: {
    const n = parseFloat(themeValues["spacing.scale"])
    const base = isFinite(n) && n >= 0 ? n : 1.0
    return base * (flag("spacing.scale-with-font", true) ? fontScale : 1)
  }
  function flag(key, fallback) {
    const v = themeValues[key]
    if (v === undefined) return fallback
    const t = String(v).trim().toLowerCase()
    if (t === "true" || t === "1" || t === "yes" || t === "on") return true
    if (t === "false" || t === "0" || t === "no" || t === "off") return false
    return fallback
  }
  // a size designed at 12 px, scaled to the slider
  function space(px) {
    const n = Number(px) * textScale
    return isFinite(n) && n > 0 ? Math.max(1, Math.round(n)) : 0
  }
  function fontSize(key, mult) {
    const n = parseInt(themeValues["font." + key], 10)
    return isFinite(n) && n > 0 ? n : Math.max(1, Math.round(textBase * mult))
  }
  function spacing(key, px) {
    const n = parseFloat(themeValues["spacing." + key])
    return isFinite(n) && n >= 0 ? Math.round(n) : space(px)
  }
  function barSize(key, px) {
    const n = parseInt(themeValues["bar." + key], 10)
    const base = isFinite(n) && n > 0 ? n : px
    return Math.max(1, Math.round(flag("bar.scale-with-font", true) ? base * fontScale : base))
  }
  readonly property string panelFont: "monospace"
  readonly property QtObject panelText: QtObject {
    readonly property int caption: style.fontSize("caption", 0.833)           // 10 at 12 px
    readonly property int bodySmall: style.fontSize("body-small", 0.917)      // 11
    readonly property int body: style.fontSize("body", 1.0)                   // 12
    readonly property int title: style.fontSize("title", 1.167)               // 14
    readonly property int heading: style.fontSize("heading", 1.333)           // 16
    readonly property int display: style.fontSize("display", 2.0)             // 24
    readonly property int displayLarge: style.fontSize("display-large", 2.333)  // 28
    readonly property int icon: { const n = parseInt(style.themeValues["font.icon"], 10); return isFinite(n) && n > 0 ? n : title }  // 14
    readonly property int iconLarge: style.fontSize("icon-large", 1.5)        // 18
  }
  readonly property QtObject panelSpacing: QtObject {
    readonly property int hairline: style.space(1)                            // 1
    readonly property int xs: style.spacing("xs", 3)
    readonly property int sm: style.spacing("sm", 4)
    readonly property int md: style.spacing("md", 6)
    readonly property int controlPaddingY: style.spacing("control-padding-y", 6)
    readonly property int rowPaddingX: style.spacing("row-padding-x", 12)
    readonly property int panelPadding: style.spacing("panel-padding", 18)
  }
  // bar icon buttons (control center icons)
  readonly property int barIconSlot: barSize("icon-slot", 27)
  readonly property int barIconCanvas: barSize("icon-canvas", 16)
  readonly property int barIconFont: barSize("icon-font", 13)
  readonly property int barIconSize: Math.min(barIconCanvas, barSize("icon-size", 12))

  // Buttons drawn like the theme's controls ([controls] in shell.toml).
  function controlNumber(key, fallback) {
    const n = parseFloat(themeValues["controls." + key])
    return isFinite(n) ? n : fallback
  }
  function controlAlpha(key, fallback) { return Math.max(0, Math.min(1, controlNumber(key, fallback))) }
  function controlColor(key, foreground, fallback) {
    const t = String(themeValues["controls." + key] || "").trim()
    const role = t.toLowerCase()
    if (!t) return fallback
    if (role === "foreground" || role === "text") return foreground
    if (role === "accent") return ThemeColors.notchAccent
    if (role === "urgent") return ThemeColors.urgent
    if (role === "transparent") return Qt.rgba(0, 0, 0, 0)
    return /^#([0-9A-Fa-f]{3}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$/.test(t) ? Qt.color(t.length === 9 ? "#" + t.slice(7) + t.slice(1, 7) : t) : fallback
  }
  function withAlpha(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

  // theme first, the user's settings on top
  property var themeLook: ({})
  property var userLook: ({})
  function parseLook(raw) {
    const out = {}
    let section = ""
    for (const rawLine of String(raw || "").split("\n")) {
      const line = rawLine.trim()
      if (!line || line.charAt(0) === "#") continue
      const sec = line.match(/^\[([A-Za-z0-9_-]+)\]\s*(#.*)?$/)
      if (sec) { section = sec[1]; continue }
      if (["font", "spacing", "bar", "controls"].indexOf(section) < 0) continue
      const quoted = line.match(/^([A-Za-z0-9_-]+)\s*=\s*["']([^"']*)["']\s*(#.*)?$/)
      const bare = line.match(/^([A-Za-z0-9_-]+)\s*=\s*([^"'#\s][^#]*?)\s*(#.*)?$/)
      const kv = quoted || bare
      if (kv) out[section + "." + kv[1]] = kv[2].trim()
    }
    return out
  }
  function mergeLook() {
    const merged = {}
    for (const k in themeLook) merged[k] = themeLook[k]
    for (const k in userLook) merged[k] = userLook[k]
    themeValues = merged
  }
  property FileView themeLookFile: FileView {
    path: Quickshell.env("HOME") + "/.local/state/morpher/current/theme/shell.toml"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { style.themeLook = style.parseLook(text()); style.mergeLook() }
    onLoadFailed: { style.themeLook = {}; style.mergeLook() }
  }
  property FileView userLookFile: FileView {
    path: Quickshell.env("HOME") + "/.config/morpher/settings/shell.toml"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { style.userLook = style.parseLook(text()); style.mergeLook() }
    onLoadFailed: { style.userLook = {}; style.mergeLook() }
  }

  // the compositor's window rounding, and half its outer gap
  readonly property int windowRadius: Compositor.windowRounding
  readonly property int screenGap: Math.max(0, Math.round(Compositor.outerGap / 2))
  // compositor animations off = no motion here either
  readonly property bool reduceMotion: !Compositor.animationsOn
  function duration(ms) { return reduceMotion ? 0 : ms }
}
