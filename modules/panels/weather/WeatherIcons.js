.pragma library

// Weather glyphs (Weather Icons, in the Nerd Font). [day, night].
const clear  = ["", ""]
const partly = ["", ""]
const cloudy = ["", ""]
const fog    = ["", ""]
const shower = ["", ""]
const sleet  = ["", ""]
const hail   = ["", ""]
const storm  = ["", ""]
const rain   = ["", ""]
const snow   = ["", ""]

function pick(pair, night) { return pair[night ? 1 : 0] }

// Open-Meteo weather_code (WMO)
function openMeteo(code, night) {
  const c = parseInt(String(code || "0"), 10)
  if (c === 0) return pick(clear, night)
  if (c === 1 || c === 2) return pick(partly, night)
  if (c === 45 || c === 48) return pick(fog, night)
  if ([51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82].indexOf(c) >= 0) return pick(rain, night)
  if ([71, 73, 75, 77, 85, 86].indexOf(c) >= 0) return pick(snow, night)
  if (c === 95 || c === 96 || c === 99) return pick(storm, night)
  return pick(cloudy, night)
}

// wttr.in weatherCode (WWO)
const wttrGroups = [
  [clear, [113]],
  [partly, [116]],
  [fog, [143, 248, 260]],
  [shower, [176, 263, 353]],
  [sleet, [179, 227, 230, 323, 326, 368]],
  [hail, [182, 185, 281, 284, 311, 314, 317, 320, 350, 362, 365, 374, 377]],
  [storm, [200, 386, 389, 392, 395]],
  [rain, [266, 293, 296, 299, 302, 305, 308, 356, 359]],
  [snow, [329, 332, 335, 338, 371]]
]
function wttr(code, night) {
  const c = parseInt(String(code || "0"), 10)
  for (const [pair, codes] of wttrGroups) if (codes.indexOf(c) >= 0) return pick(pair, night)
  return pick(cloudy, night)
}
