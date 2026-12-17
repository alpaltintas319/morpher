.pragma library
// Engineering calculator for the Morpher menu's `=` mode. Own parser, so SI
// prefixes mean what an engineer means:
//   4.7k || 10k      parallel (|| or //)      100n 10u 2.2M 1G  SI prefixes
//   10k*100nF        units Ω ohm Hz F H V A W are allowed and ignored
//   db(x) = 20 log10, dbp(x) = 10 log10, sqrt ln log sin cos tan abs (radians)
// Precedence, loosest first: + -  |  ||  |  * /  |  unary -  |  ^
// Words/characters it doesn't know throw with `foreign = true`: MenuCard then
// hands the expression to qalc (unit conversions like =5 km to miles).

var PRE = { p: 1e-12, n: 1e-9, u: 1e-6, "µ": 1e-6, "μ": 1e-6, m: 1e-3, k: 1e3, K: 1e3, M: 1e6, G: 1e9 }
var FN = {
  sqrt: Math.sqrt, ln: Math.log, log: Math.log10,
  db: function(x) { return 20 * Math.log10(x) },
  dbp: function(x) { return 10 * Math.log10(x) },
  sin: Math.sin, cos: Math.cos, tan: Math.tan, abs: Math.abs
}

function fail(msg, foreign) { var e = new Error(msg); e.foreign = !!foreign; throw e }

function lex(src) {
  if (/[\d.]\s+[\d.]/.test(src)) fail("Two numbers in a row")   // "2 3" is not 23
  var t = [], i = 0, s = src.replace(/\s+/g, ""), m
  while (i < s.length) {
    var r = s.slice(i)
    // number + optional SI prefix + optional unit; a letter right after that
    // means it was a longer word (5km, 10mi), not a prefix -> not ours
    if ((m = r.match(/^(\d+\.?\d*(?:[eE][+-]?\d+)?|\.\d+(?:[eE][+-]?\d+)?)([pnuµμmkKMG])?(?:Ω|[oO]hms?|Hz|[FHVAW])?/))) {
      if (/^[a-zA-Zµμ°%]/.test(r.slice(m[0].length))) fail("Unknown unit", true)
      var v = parseFloat(m[1])
      if (m[2]) v *= PRE[m[2]]
      t.push({ k: "n", v: v, si: !!m[2] })
      i += m[0].length
      continue
    }
    if (r.indexOf("||") === 0 || r.indexOf("//") === 0) { t.push({ k: "||" }); i += 2; continue }
    if (r === "|") fail("Incomplete")                       // typing the second |
    if ((m = r.match(/^[a-z]+/i))) { t.push({ k: "id", v: m[0].toLowerCase() }); i += m[0].length; continue }
    if ("+-*/^()".indexOf(r[0]) >= 0) { t.push({ k: r[0] }); i++; continue }
    fail("Unexpected \"" + r[0] + "\"", true)
  }
  return t
}

// -> { value, text }; text = what is shown and copied
function evaluate(src) {
  var t = lex(src), i = 0, eng = false
  function is(k) { return i < t.length && t[i].k === k }
  function need(k) { if (i >= t.length) fail("Incomplete"); if (t[i].k !== k) fail("Expected " + k); i++ }
  function add() { var v = par(); while (is("+") || is("-")) { var o = t[i++].k, w = par(); v = o === "+" ? v + w : v - w } return v }
  function par() { var v = mul(); while (is("||")) { i++; eng = true; var w = mul(); v = v * w / (v + w) } return v }
  function mul() { var v = un(); while (is("*") || is("/")) { var o = t[i++].k, w = un(); v = o === "*" ? v * w : v / w } return v }
  function un() { if (is("-")) { i++; return -un() } if (is("+")) { i++; return un() } return pow() }
  function pow() { var b = prim(); if (is("^")) { i++; return Math.pow(b, un()) } return b }   // -2^2 = -4, 2^-1 = 0.5
  function prim() {
    var x = t[i++]
    if (!x) fail("Incomplete")
    if (x.k === "n") { if (x.si) eng = true; return x.v }
    if (x.k === "(") { var v = add(); need(")"); return v }
    if (x.k === "id") {
      if (x.v === "pi") return Math.PI
      if (Object.prototype.hasOwnProperty.call(FN, x.v)) { need("("); var a = add(); need(")"); if (x.v === "db" || x.v === "dbp") eng = true; return FN[x.v](a) }
      fail("Unknown \"" + x.v + "\"", true)
    }
    fail("Unexpected " + x.k)
  }
  var value = add()
  if (i < t.length) fail("Unexpected " + (t[i].v !== undefined ? t[i].v : t[i].k), t[i].k === "id")
  if (!isFinite(value)) fail("Not a finite number")
  // engineering notation only when the input was engineering: =1234*5678
  // stays 7006652 instead of 7.007M
  return { value: value, text: eng ? engText(value) : plainText(value) }
}

// 10 significant digits, but never fewer than the whole-number part + 2 decimals
function plainText(v) {
  var whole = Math.abs(v) < 1 ? 1 : Math.floor(Math.log10(Math.abs(v))) + 1
  return String(Number(v.toPrecision(Math.min(15, Math.max(10, whole + 2)))))
}

// 4 significant digits + SI prefix (3.197k)
function engText(v) {
  v = Number(v.toPrecision(4))
  if (v === 0) return "0"
  var P = [[1e9, "G"], [1e6, "M"], [1e3, "k"], [1, ""], [1e-3, "m"], [1e-6, "µ"], [1e-9, "n"], [1e-12, "p"]]
  var a = Math.abs(v)
  if (a >= 1e13 || a < 1e-13) return v.toExponential(3)
  for (var j = 0; j < P.length; j++)
    if (a >= P[j][0] * 0.99999 || j === P.length - 1) return String(Number((v / P[j][0]).toPrecision(4))) + P[j][1]
}
