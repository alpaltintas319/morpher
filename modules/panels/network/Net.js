.pragma library

// Small helpers for the network panel: reading morpher-network-status,
// rates and pings, the Wi-Fi list.

const wifiIcons = ["\u{f092f}", "\u{f091f}", "\u{f0922}", "\u{f0925}", "\u{f0928}"]
function wifiIcon(percent) { return wifiIcons[Math.max(0, Math.min(4, Math.ceil(percent / 20) - 1))] }
function connectionIcon(kind, percent) {
  return kind === "wifi" ? wifiIcon(percent) : (kind === "ethernet" ? "\u{f0200}" : "\u{f092e}")
}

// iw prints non-ASCII SSID bytes as \xNN: turn them back into UTF-8
function decodeSsid(raw) {
  try {
    let enc = ""
    for (let i = 0; i < raw.length; i++) {
      const hex = raw.substring(i + 2, i + 4)
      if (raw[i] === "\\" && raw[i + 1] === "x" && /^[0-9a-f]{2}$/i.test(hex)) {
        const b = parseInt(hex, 16)
        enc += b < 32 || b === 127 ? encodeURIComponent(raw.substring(i, i + 4)) : "%" + hex
        i += 3
      } else enc += encodeURIComponent(raw[i])
    }
    return decodeURIComponent(enc)
  } catch (e) { return raw }
}
// "key<TAB>value" lines -> { key: value }
function parseStatus(raw) {
  const out = {}
  for (const line of String(raw || "").split("\n")) {
    const tab = line.indexOf("\t")
    if (tab < 0) continue
    const key = line.substring(0, tab), value = line.substring(tab + 1)
    out[key] = key === "ssid" ? decodeSsid(value) : value.trim()
  }
  return out
}

// Ethernet shows its link speed next to the name ("1gbit")
function linkSpeed(info) {
  if (info.type !== "ethernet") return ""
  const v = parseInt(info.speed || "", 10)
  if (!v || v < 0) return ""
  return v >= 1000 ? (v / 1000).toFixed(v % 1000 === 0 ? 0 : 1) + "gbit" : v + "mbit"
}

function bytes(n) {
  n = Number(n)
  if (!isFinite(n) || n < 0) n = 0
  if (n < 1024) return Math.round(n) + " B"
  if (n < 1048576) return (n / 1024).toFixed(1) + " KB"
  if (n < 1073741824) return (n / 1048576).toFixed(1) + " MB"
  return (n / 1073741824).toFixed(2) + " GB"
}

// pings: null = lost. Average of the last `avg`, loss over all kept.
function pingAverage(samples, avg) {
  const last = samples.slice(Math.max(0, samples.length - avg)).filter(v => typeof v === "number")
  return last.length > 0 ? last.reduce((a, b) => a + b, 0) / last.length : -1
}
function pingLoss(samples) {
  return samples.length === 0 ? 0 : Math.round(samples.filter(v => v === null).length / samples.length * 100)
}
function pingText(ms, any) {
  if (!any) return "--"
  const v = parseFloat(ms)
  return !isFinite(v) || v < 0 ? "Timeout" : v.toFixed(v > 0 && v < 10 ? 1 : 0) + " ms"
}
function lossText(percent, any) {
  if (!any) return "--"
  const v = parseInt(percent, 10)
  return !v || v < 0 ? "0%" : v + "%"
}

// connected first, then saved, then by signal. Plain values only: a live
// WifiNetwork object kept in a row can be destroyed by NetworkManager while a
// delegate still uses it (crashed quickshell once); look it up by name instead.
function rows(networks) {
  return networks.filter(n => !!n).map(n => ({
    connected: !!n.connected, known: !!n.known, ssid: n.name || "",
    signal: Math.round((n.signalStrength || 0) * 100), security: n.security
  })).sort((a, b) => a.connected !== b.connected ? (a.connected ? -1 : 1)
                   : a.known !== b.known ? (a.known ? -1 : 1) : b.signal - a.signal)
}
function sectionTitle(list, i) {
  const n = list[i]
  if (!n) return ""
  if (n.known) return i === 0 ? "KNOWN NETWORKS" : ""
  return i === 0 || list[i - 1].known ? "OTHER NETWORKS" : ""
}

// WPA-Enterprise (PEAP/MSCHAPv2) through nmcli. $1 = SSID, $2 = identity, the
// password comes on stdin: an argument would be readable by anyone in /proc,
// and printf is a builtin, so it never becomes one. A failed attempt deletes
// the half-made profile again.
const enterpriseScript = [
  'u=$(uuidgen); IFS= read -r pw',
  'nmcli connection add type wifi con-name "$1" ssid "$1" connection.uuid "$u"'
    + ' wifi-sec.key-mgmt wpa-eap 802-1x.eap peap 802-1x.phase2-auth mschapv2'
    + ' 802-1x.identity "$2" 802-1x.auth-timeout 8 >/dev/null'
    + ' && printf \'set 802-1x.password %s\\nsave\\nquit\\n\' "$pw" | nmcli connection edit uuid "$u" >/dev/null'
    + ' && nmcli connection up uuid "$u"'
    + ' || { nmcli connection delete uuid "$u" >/dev/null 2>&1; false; }'
].join("; ")
