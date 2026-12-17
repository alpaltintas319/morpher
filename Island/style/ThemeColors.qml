pragma Singleton
import QtQuick 6.11
import Quickshell
import Quickshell.Io
import ".."

// The theme's colors. Base colors from the theme's colors.toml, surface
// colors from [sections] in the theme's shell.toml, overridden by
// settings/shell.toml. A theme switch hands both files in through load(),
// timed by the wallpaper wipe.
Singleton {
  id: root

  readonly property string themeDir: Quickshell.env("HOME") + "/.local/state/morpher/current/theme"

  property color foreground: "#cacccc"
  property color background: "#101315"
  property color accent: "#cacccc"
  property color urgent: "#a55555"
  property color muted: "#707880"

  // The notch's own accent: the theme's hue, made to read on black. Grey ->
  // white, too dark -> brighter, too dull -> a bit more colour, good ones as
  // they are (OKLCH; thresholds from the before/after page of all themes).
  readonly property color notchAccent: tuneForNotch(accent)

  property var themeValues: ({})
  property var userValues: ({})
  readonly property var values: Object.assign({}, themeValues, userValues)

  readonly property color tooltipBackground: composed("tooltip.background", "tooltip.background-alpha", background, 1)
  readonly property color tooltipText: pick("tooltip.text", foreground)
  readonly property color tooltipBorder: composed("tooltip.border", "tooltip.border-alpha", foreground, 1)

  readonly property color polkitAccent: pick("polkit.accent", accent)
  readonly property color polkitBackground: composed("polkit.background", "polkit.background-alpha", background, 1)
  readonly property color polkitText: pick("polkit.text", foreground)
  readonly property color polkitTextError: pick("polkit.text-error", urgent)
  readonly property color polkitScrim: composed("polkit.scrim", "polkit.scrim-alpha", background, 0.5)
  readonly property var polkitBorder: ring("polkit", "border", composed("polkit.border", "polkit.border-alpha", accent, 1), Math.max(1, IslandStyle.space(2)), "border-alpha")
  readonly property var polkitBorderError: ring("polkit", "border-error", composed("polkit.border-error", "polkit.border-alpha", urgent, 1), Math.max(1, IslandStyle.space(2)), "border-alpha")

  readonly property color lockBackground: composed("lock.background", "lock.background-alpha", background, 0.8)
  readonly property color lockText: pick("lock.text", foreground)
  readonly property color lockPlaceholder: values["lock.placeholder"] ? flat(values["lock.placeholder"], withAlpha(foreground, 0.66)) : withAlpha(foreground, 0.66)
  readonly property color lockTextError: pick("lock.text-error", urgent)
  readonly property color lockSelection: composed("lock.selection", "lock.selection-alpha", accent, 0.45)
  readonly property var lockBorderActive: ring("lock", "border-active", composed("lock.border-active", "lock.border-alpha", accent, 1), 3, "border-alpha")
  readonly property var lockBorderError: ring("lock", "border-error", composed("lock.border-error", "lock.border-alpha", urgent, 1), 3, "border-alpha")

  // ---- the notch accent
  function tuneForNotch(c) {
    c = Qt.color(c)
    const lin = x => x <= 0.04045 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4)
    const srgb = x => { x = Math.min(1, Math.max(0, x)); return x <= 0.0031308 ? 12.92 * x : 1.055 * Math.pow(x, 1 / 2.4) - 0.055 }
    const r = lin(c.r), g = lin(c.g), b = lin(c.b)
    const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
    const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
    const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
    const L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
    const A = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
    const B = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    const C = Math.hypot(A, B), H = Math.atan2(B, A)
    if (C < 0.035) return "#ffffff"
    const L2 = L < 0.70 ? 0.76 : L
    let C2 = C < 0.085 ? Math.min(0.10, C + 0.035) : C
    if (L2 === L && C2 === C) return c
    // back to sRGB, giving up chroma until it fits
    for (; C2 >= 0; C2 -= 0.002) {
      const a2 = C2 * Math.cos(H), b2 = C2 * Math.sin(H)
      const l3 = Math.pow(L2 + 0.3963377774 * a2 + 0.2158037573 * b2, 3)
      const m3 = Math.pow(L2 - 0.1055613458 * a2 - 0.0638541728 * b2, 3)
      const s3 = Math.pow(L2 - 0.0894841775 * a2 - 1.2914855480 * b2, 3)
      const rr = 4.0767416621 * l3 - 3.3077115913 * m3 + 0.2309699292 * s3
      const gg = -1.2684380046 * l3 + 2.6097574011 * m3 - 0.3413193965 * s3
      const bb = -0.0041960863 * l3 - 0.7034186147 * m3 + 1.7076147010 * s3
      if ([rr, gg, bb].every(x => x >= -1e-4 && x <= 1 + 1e-4)) return Qt.rgba(srgb(rr), srgb(gg), srgb(bb), 1)
    }
    return c
  }

  // ---- reading values

  function clamp01(n) { return Math.min(1, Math.max(0, n)) }
  function withAlpha(c, a) { c = Qt.color(c); return Qt.rgba(c.r, c.g, c.b, clamp01(a)) }

  function pick(key, fallback) {
    const v = values[key]
    return typeof v === "string" && v.length > 0 ? v : fallback
  }

  function pickAlpha(key, fallback) {
    const v = values[key]
    const n = typeof v === "string" && v.length > 0 ? Number(v) : NaN
    return isFinite(n) ? clamp01(n) : fallback
  }

  // "#rgb", "#rrggbb[aa]", "rgb(rrggbb)", "rgba(rrggbbaa)", "rgb(r,g,b)", "rgba(r,g,b,a)", "0xaarrggbb"
  function parseColor(token, alpha) {
    const s = String(token || "").trim()
    const hex = (rgb, a) => Qt.rgba(parseInt(rgb.substr(0, 2), 16) / 255, parseInt(rgb.substr(2, 2), 16) / 255,
                                    parseInt(rgb.substr(4, 2), 16) / 255, Math.round(clamp01(a) * 255) / 255)
    const byte = n => Math.min(255, Math.max(0, Math.round(Number(n)))).toString(16).padStart(2, "0")
    let m
    if ((m = s.match(/^#([0-9A-Fa-f])([0-9A-Fa-f])([0-9A-Fa-f])$/))) return hex(m[1] + m[1] + m[2] + m[2] + m[3] + m[3], alpha)
    if ((m = s.match(/^#([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})?$/))) return hex(m[1], (m[2] ? parseInt(m[2], 16) / 255 : 1) * alpha)
    if ((m = s.match(/^rgb\(([0-9A-Fa-f]{6})\)$/i))) return hex(m[1], alpha)
    if ((m = s.match(/^rgba\(([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})\)$/i))) return hex(m[1], parseInt(m[2], 16) / 255 * alpha)
    if ((m = s.match(/^rgb\(([0-9]+),([0-9]+),([0-9]+)\)$/i))) return hex(byte(m[1]) + byte(m[2]) + byte(m[3]), alpha)
    if ((m = s.match(/^rgba\(([0-9]+),([0-9]+),([0-9]+),([0-9.]+)\)$/i))) return hex(byte(m[1]) + byte(m[2]) + byte(m[3]), clamp01(Number(m[4])) * alpha)
    if ((m = s.match(/^0x([0-9A-Fa-f]{2})([0-9A-Fa-f]{6})$/))) return hex(m[2], parseInt(m[1], 16) / 255 * alpha)
    return null
  }

  function roleColor(word) {
    switch (String(word || "").trim().toLowerCase()) {
      case "foreground": case "text": return foreground
      case "accent": return accent
      case "urgent": return urgent
      case "muted": return muted
      case "background": return background
      case "transparent": return Qt.rgba(0, 0, 0, 0)
    }
    return null
  }

  // first color of a value ("a b 45deg" -> a), following references like
  // "hyprland.active-border" to their value
  function firstToken(value) {
    const parts = String(value || "").trim().split(/\s+/)
    return parts.find(p => !/^-?\d+(?:\.\d+)?deg$/.test(p)) || value
  }

  function flat(value, fallback) {
    const seen = {}
    let token = firstToken(value)
    let key = String(token || "").trim().toLowerCase()
    while (values[key] && values[key] !== token) {
      if (seen[key]) return fallback
      seen[key] = true
      token = firstToken(values[key])
      key = String(token || "").trim().toLowerCase()
    }
    const role = roleColor(key)
    if (role !== null) return role
    const c = parseColor(token, 1)
    return c !== null ? c : (String(token).charAt(0) === "#" ? token : fallback)
  }

  function composed(colorKey, alphaKey, colorFallback, alphaFallback) {
    return withAlpha(flat(pick(colorKey, colorFallback), colorFallback), pickAlpha(alphaKey, alphaFallback))
  }

  function resolveRef(raw) {
    let s = String(raw || "").trim()
    const seen = {}
    while (/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(s) && !seen[s]) {
      seen[s] = true
      const next = values[s]
      if (next === undefined || next === null || String(next).length === 0) break
      s = String(next).trim()
    }
    return s
  }

  function cssColor(token, alpha) {
    if (token && typeof token === "object" && token.r !== undefined)
      return Qt.rgba(token.r, token.g, token.b, (token.a === undefined ? 1 : token.a) * alpha)
    const role = roleColor(token)
    if (role !== null) return cssColor(role, alpha)
    const c = parseColor(token, alpha)
    return c !== null ? c : String(token || "").trim()
  }

  function gradientOf(raw, fallback, alpha) {
    const s = String(raw || "").trim()
    if (!s) return { colors: [], angle: 0 }
    let angle = 0
    const colors = []
    for (const p of s.split(/\s+/)) {
      if (/^-?\d+(?:\.\d+)?deg$/.test(p)) angle = Number(p.replace(/deg$/, ""))
      else colors.push(cssColor(p, alpha))
    }
    if (colors.length === 0) colors.push(cssColor(fallback, alpha))
    return { colors: colors, angle: angle }
  }

  // a border: { colors (1 = solid), angle, width }
  function ring(section, token, fallbackColor, fallbackWidth, alphaKey) {
    const v = key => { const x = values[section + "." + key]; return x === undefined || x === null ? "" : String(x) }
    const firstOf = keys => keys.map(v).find(x => x.length > 0) || ""
    const alphaRaw = v(alphaKey || token + "-alpha")
    const alpha = alphaRaw.length && isFinite(Number(alphaRaw)) ? clamp01(Number(alphaRaw)) : 1
    const raw = resolveRef(v(token))
    let g = gradientOf(raw.length ? raw : fallbackColor, fallbackColor, alpha)
    if (g.colors.length < 2) {
      const legacy = firstOf(token === "border" ? ["border-gradient"] : [token + "-gradient", "border-gradient"])
      const lg = legacy ? gradientOf(legacy, g.colors[0], alpha) : null
      if (lg && lg.colors.length > 1) g = lg
      else g = { colors: [g.colors.length ? g.colors[0] : cssColor(fallbackColor, alpha)], angle: 0 }
    }
    const widthRaw = firstOf(token === "border" ? ["border-width"] : [token + "-width", "border-width"])
    const n = (String(widthRaw).match(/-?\d+(?:\.\d+)?/) || [])[0]
    const width = widthRaw === "" || n === undefined ? fallbackWidth : Math.max(0, Number(n))
    return { colors: g.colors, angle: g.angle, width: width }
  }

  // ---- loading files

  function loadColors(raw) {
    const found = {}
    for (const line of String(raw || "").split("\n")) {
      const m = line.match(/^\s*([A-Za-z0-9_-]+)\s*=\s*["']?(#[0-9A-Fa-f]{6})/)
      if (m) found[m[1]] = m[2]
    }
    if (found.foreground) foreground = found.foreground; else if (found.color7) foreground = found.color7
    if (found.background) background = found.background; else if (found.color0) background = found.color0
    if (found.accent) accent = found.accent; else if (found.color4) accent = found.color4
    if (found.red || found.color1) urgent = found.red || found.color1
    muted = found.muted || found.color8 || foreground
  }

  function parseShell(raw) {
    const out = {}
    let section = ""
    for (const rawLine of String(raw || "").split("\n")) {
      const line = rawLine.trim()
      if (!line || line.charAt(0) === "#") continue
      const sec = line.match(/^\[([A-Za-z0-9_-]+)\]\s*(#.*)?$/)
      if (sec) { section = sec[1]; continue }
      const kv = line.match(/^([A-Za-z0-9_-]+)\s*=\s*["']([^"']+)["']\s*(#.*)?$/)
        || line.match(/^([A-Za-z0-9_-]+)\s*=\s*(-?\d+(?:\.\d+)?)\s*(#.*)?$/)
        || line.match(/^([A-Za-z0-9_-]+)\s*=\s*(-?\d+(?:\.\d+)?(?:\s+-?\d+(?:\.\d+)?){1,3})\s*(#.*)?$/)
        || line.match(/^([A-Za-z0-9_-]+)\s*=\s*([A-Za-z][A-Za-z0-9_-]*)\s*(#.*)?$/)
      if (kv && section) out[section + "." + kv[1]] = kv[2]
    }
    return out
  }

  function load(colorsRaw, shellRaw) {
    loadColors(colorsRaw)
    themeValues = parseShell(shellRaw)
  }

  FileView {
    path: root.themeDir + "/colors.toml"
    printErrors: false
    onLoaded: root.loadColors(text())
  }
  FileView {
    path: root.themeDir + "/shell.toml"
    printErrors: false
    onLoaded: root.themeValues = root.parseShell(text())
    onLoadFailed: root.themeValues = ({})
  }
  FileView {
    path: Quickshell.env("HOME") + "/.config/morpher/settings/shell.toml"
    watchChanges: true
    printErrors: false
    onLoaded: root.userValues = root.parseShell(text())
    onLoadFailed: root.userValues = ({})
    onFileChanged: reload()
  }
}
