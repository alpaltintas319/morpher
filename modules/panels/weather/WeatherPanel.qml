import QtQuick 6.11
import Quickshell
import Quickshell.Io
import "WeatherIcons.js" as Icons
import "../../../Island"
import "../../../core/brain/util"

// Weather. In the control center a single condition glyph; opened, a panel
// inside the notch. Left: condition, temperature, place, feels-like / wind /
// humidity, icons [location, refresh]. Right: the next 3 days, or city
// suggestions while the location is being edited.
// Keys start on the location icon. icons: Left/Right, Right past the last ->
// wheel, Enter = edit location / refresh. wheel: Up/Down, Left -> icons.
// Editing: type, Up/Down pick, Enter save, Esc cancel. An empty city = find
// the place from the IP address.
//
// Sources: Open-Meteo (fast, current + daily, needs coordinates) and wttr.in
// (slow, finds the place from the IP). With a saved place only Open-Meteo
// counts; without one wttr.in finds the place and Open-Meteo follows it.
// The place lives in ~/.local/state/morpher/settings/weather.json
// ({ name, latitude, longitude }, written by morpher-weather-location).
Panel {
  id: root
  moduleName: "core.weather"
  ipcTarget: "core.weather"
  manageIpc: false

  // ---- the saved place ----
  property var place: ({ name: "", latitude: null, longitude: null })
  readonly property bool hasCoords: root.place.latitude !== null && root.place.longitude !== null
  // the wttr.in path: coordinates, else the name, else "" = by IP
  readonly property string query: root.hasCoords ? root.place.latitude + "," + root.place.longitude
                                  : (root.place.name !== "" ? encodeURIComponent(root.place.name) : "")
  function readPlace(raw) {
    let d = null
    try { d = JSON.parse(String(raw || "")) } catch (e) { d = null }
    if (!d || typeof d !== "object") return { name: "", latitude: null, longitude: null }
    const lat = parseFloat(d.latitude), lon = parseFloat(d.longitude)
    const both = !isNaN(lat) && !isNaN(lon)
    return { name: typeof d.name === "string" ? d.name.trim() : "", latitude: both ? lat : null, longitude: both ? lon : null }
  }
  FileView {
    id: placeFile
    path: Quickshell.env("HOME") + "/.local/state/morpher/settings/weather.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    blockLoading: true
    onLoaded: { root.place = root.readPlace(text()); root.useLast() }
    onLoadFailed: { root.place = root.readPlace(""); root.useLast() }
  }
  // the first read sometimes races the shell start; read once more
  Timer { interval: 1500; running: true; onTriggered: placeFile.reload() }

  onQueryChanged: {
    if (root.saving) root.savedQueryLive = true
    root.stopFetches()
    Qt.callLater(root.refresh)
  }

  // ---- what came back (kept when a later fetch fails) ----
  property var wttrReport: null
  property var meteoReport: null
  property string ipPlace: ""           // wttr.in's guess of the city name
  property string label: ""             // the condition glyph; empty = nothing yet

  readonly property var meteoNow: {
    const c = root.meteoReport && root.meteoReport.current
    if (!c || c.temperature_2m === undefined || c.temperature_2m === null) return null
    return {
      temp_C: root.round(c.temperature_2m), temp_F: root.round(root.toF(c.temperature_2m)),
      FeelsLikeC: root.round(c.apparent_temperature), FeelsLikeF: root.round(root.toF(c.apparent_temperature)),
      windspeedKmph: root.round(c.wind_speed_10m), windspeedMiles: root.round(c.wind_speed_10m * 0.621371),
      humidity: root.round(c.relative_humidity_2m), code: c.weather_code, night: Number(c.is_day) === 0
    }
  }
  readonly property var wttrNow: root.wttrReport && root.wttrReport.current_condition ? root.wttrReport.current_condition[0] || null : null
  readonly property var current: root.hasCoords && root.meteoNow ? root.meteoNow : (root.wttrNow || root.meteoNow)
  readonly property var area: root.wttrReport && root.wttrReport.nearest_area ? root.wttrReport.nearest_area[0] || null : null

  // ---- units: setting "unit" (metric/imperial), else the country, else the locale ----
  readonly property bool imperial: {
    const unit = String(root.setting("unit", "")).trim().toLowerCase()
    if (unit === "imperial") return true
    if (unit === "metric") return false
    const country = String(root.area && root.area.country && root.area.country[0] ? root.area.country[0].value : "")
      .trim().replace(/[._-]+/g, " ").toLowerCase()
    if (country !== "")
      return ["us", "usa", "united states", "united states of america", "liberia", "myanmar", "burma"].indexOf(country) >= 0
    return /^(en[_-]US|en[_-]LR|my)($|[_.-])/.test(Qt.locale().name.replace(".", "_"))
  }
  function round(v) {
    if (v === undefined || v === null || v === "") return ""
    const n = parseFloat(String(v))
    return isNaN(n) ? "" : String(Math.round(n))
  }
  function toF(v) {
    if (v === undefined || v === null || v === "") return ""
    const n = parseFloat(String(v))
    return isNaN(n) ? "" : n * 9 / 5 + 32
  }
  readonly property string unit: "°" + (root.imperial ? "F" : "C")
  function withUnit(v) { return v === undefined || v === null || v === "" ? "" : v + root.unit }

  readonly property string placeName: root.place.name || root.ipPlace
                                      || (root.area && root.area.areaName && root.area.areaName[0] ? root.area.areaName[0].value : "")
  readonly property string temp: root.current ? String(root.imperial ? root.current.temp_F : root.current.temp_C) : ""
  readonly property string feels: root.current ? root.withUnit(root.imperial ? root.current.FeelsLikeF : root.current.FeelsLikeC) : ""
  readonly property string wind: root.current ? (root.imperial ? root.current.windspeedMiles + " mph" : root.current.windspeedKmph + " km/h") : ""
  readonly property string humidity: root.current ? root.current.humidity + "%" : ""

  // ---- the next 3 days (Open-Meteo, else wttr.in) ----
  function today() { return Qt.formatDate(new Date(), "yyyy-MM-dd") }
  readonly property var days: {
    const out = []
    const t = root.today()
    const d = root.meteoReport && root.meteoReport.daily
    if (d && d.time) {
      for (let i = 0; i < d.time.length && out.length < 3; i++) {
        if (!(String(d.time[i]).slice(0, 10) > t)) continue
        const hi = d.temperature_2m_max ? d.temperature_2m_max[i] : ""
        const lo = d.temperature_2m_min ? d.temperature_2m_min[i] : ""
        out.push({ date: d.time[i], hiC: root.round(hi), loC: root.round(lo), hiF: root.round(root.toF(hi)), loF: root.round(root.toF(lo)),
                   icon: d.weather_code && d.weather_code[i] !== undefined && d.weather_code[i] !== null ? Icons.openMeteo(d.weather_code[i], false) : "" })
      }
      if (out.length > 0) return out
    }
    for (const w of (root.wttrReport && root.wttrReport.weather) || []) {
      if (out.length >= 3) break
      if (!w.date || !(String(w.date).slice(0, 10) > t)) continue
      out.push({ date: w.date, hiC: w.maxtempC, loC: w.mintempC, hiF: w.maxtempF, loF: w.mintempF, icon: root.noonIcon(w.hourly) })
    }
    return out
  }
  // wttr.in days have no icon of their own: use the hour closest to noon
  function noonIcon(hours) {
    if (!hours || hours.length === 0) return ""
    let best = hours[0], dist = 9999
    for (const h of hours) {
      const d = Math.abs(parseInt(String(h.time || "0"), 10) - 1200)
      if (d < dist) { dist = d; best = h }
    }
    return Icons.wttr(best.weatherCode, false)
  }
  function degrees(v) { return v === undefined || v === null || v === "" ? "" : v + "°" }
  function dayName(date) {
    const d = new Date(date + "T12:00:00")
    return isNaN(d.getTime()) ? "" : Qt.formatDate(d, "dddd")
  }

  // ---- the last answers, kept in ~/.cache/morpher/weather.json ----
  // The control center builds a new panel on every open; read synchronously,
  // this shows the last weather (and the right units) at once instead of an
  // empty island, until the fresh answers arrive.
  FileView {
    id: lastFile
    path: Quickshell.env("HOME") + "/.cache/morpher/weather.json"
    blockLoading: true
    atomicWrites: true
    printErrors: false
    onLoaded: root.useLast()
  }
  // fills only what is still empty, once the saved place is known too
  function useLast() {
    let c = null
    try { c = JSON.parse(String(lastFile.text() || "")) } catch (e) { c = null }
    if (!c || c.query !== root.query) return
    if (!root.wttrReport && c.wttr) root.wttrReport = c.wttr
    if (!root.meteoReport && c.meteo) root.meteoReport = c.meteo
    if (root.label === "" && c.label) root.label = c.label
    if (root.ipPlace === "" && c.ipPlace) root.ipPlace = c.ipPlace
  }
  function remember() {
    const w = root.wttrReport
    lastFile.setText(JSON.stringify({
      query: root.query, label: root.label, ipPlace: root.ipPlace, meteo: root.meteoReport,
      // only the parts of wttr.in's big answer that are used
      wttr: w ? { current_condition: w.current_condition, nearest_area: w.nearest_area,
                  weather: (w.weather || []).map(d => ({ date: d.date, maxtempC: d.maxtempC, mintempC: d.mintempC,
                    maxtempF: d.maxtempF, mintempF: d.mintempF,
                    hourly: (d.hourly || []).map(h => ({ time: h.time, weatherCode: h.weatherCode })) })) } : null
    }))
  }

  // ---- fetching ----
  // Open-Meteo answers 403 to curl's own user-agent
  readonly property string agent: "morpher-weather/1.0"
  readonly property int refreshMinutes: Math.max(1, parseInt(root.setting("refreshMinutes", 15), 10) || 15)
  property int wttrTries: 0
  property int meteoTries: 0
  function stopFetches() {
    root.wttrTries = 0
    root.meteoTries = 0
    wttrProc.running = false
    meteoProc.running = false
  }
  function refresh() {
    root.wttrTries = 0
    root.meteoTries = 0
    if (!wttrProc.running) wttrProc.running = true
    if (root.query === "" && !ipPlaceProc.running) ipPlaceProc.running = true
    root.fetchMeteo(null)
  }
  // Open-Meteo needs coordinates: the saved ones, else where wttr.in placed us
  function fetchMeteo(report) {
    if (meteoProc.running) return
    let lat = root.place.latitude, lon = root.place.longitude
    if (!root.hasCoords) {
      const a = report && report.nearest_area ? report.nearest_area[0] : root.area
      if (!a) return
      lat = parseFloat(String(a.latitude || ""))
      lon = parseFloat(String(a.longitude || ""))
      if (isNaN(lat) || isNaN(lon)) return
    }
    meteoProc.command = ["curl", "-fsS", "-A", root.agent, "--max-time", "5", "https://api.open-meteo.com/v1/forecast"
      + "?latitude=" + encodeURIComponent(String(lat)) + "&longitude=" + encodeURIComponent(String(lon))
      + "&daily=weather_code,temperature_2m_max,temperature_2m_min"
      + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,wind_speed_10m,weather_code,is_day"
      + "&forecast_days=4&timezone=auto"]
    meteoProc.running = true
  }
  // both services drop answers now and then (also right after waking up):
  // try again up to 3 times, 2.5 s apart, before waiting for the next round
  function retryWttr() { if (root.wttrTries < 3) { root.wttrTries++; wttrRetry.restart() } }
  function retryMeteo() { if (root.meteoTries < 3) { root.meteoTries++; meteoRetry.restart() } }
  Timer { id: wttrRetry; interval: 2500; onTriggered: if (!wttrProc.running) wttrProc.running = true }
  Timer { id: meteoRetry; interval: 2500; onTriggered: root.fetchMeteo(null) }
  Timer {
    interval: root.refreshMinutes * 60 * 1000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Process {
    id: wttrProc
    command: ["curl", "-fsS", "--max-time", "10", "https://wttr.in/" + root.query + "?format=j1"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        let r = null
        try { r = JSON.parse(String(text || "").trim()) } catch (e) { r = null }
        if (!r) { root.retryWttr(); return }
        root.wttrReport = r
        root.wttrTries = 0
        // wttr.in has no day/night: its glyph only fills an empty label (also
        // with a saved place, so the panel never stays empty if Open-Meteo fails)
        const now = r.current_condition && r.current_condition[0]
        if (root.label === "" && now && now.weatherCode !== undefined && now.weatherCode !== null)
          root.label = Icons.wttr(now.weatherCode, false)
        root.remember()
        if (!root.hasCoords) {
          root.savedLoaded()
          root.fetchMeteo(r)
        }
      }
    }
  }
  Process {
    id: meteoProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        let r = null
        try { r = JSON.parse(String(text || "").trim()) } catch (e) { r = null }
        if (!r) { root.retryMeteo(); return }
        root.meteoReport = r
        root.meteoTries = 0
        const now = root.meteoNow
        if (now && now.code !== undefined && now.code !== null) root.label = Icons.openMeteo(now.code, now.night)
        root.remember()
        if (root.hasCoords) root.savedLoaded()
      }
    }
  }
  Process {
    id: ipPlaceProc
    command: ["curl", "-fsS", "--max-time", "4", "https://wttr.in/?format=%l"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const raw = String(text || "").trim()
        if (raw !== "") root.ipPlace = raw.split(",")[0]
      }
    }
  }

  // ---- editing the place ----
  // While a new place is saved, the editor stays open with a spinner until the
  // weather for it has arrived (savedQueryLive = its fetch has started).
  property bool editing: false
  property bool saving: false
  property bool savedQueryLive: false
  property var suggestions: []          // [{ name, description, latitude, longitude }]
  property int suggestion: 0
  property string wantedSearch: ""
  property string runningSearch: ""

  function startEditing() {
    root.editing = true
    root.saving = false
    root.savedQueryLive = false
    root.suggestions = []
    root.suggestion = 0
    Qt.callLater(() => {
      cityField.text = root.place.name
      cityField.selectAll()
      cityField.forceActiveFocus()
    })
  }
  function stopEditing() {
    root.editing = false
    root.saving = false
    root.savedQueryLive = false
    root.suggestions = []
    searchDelay.stop()
  }
  function savedLoaded() { if (root.saving && root.savedQueryLive) root.stopEditing() }
  // Enter: the highlighted suggestion, else the typed name alone; empty = by IP
  function commit() {
    const name = cityField.text.trim()
    if (name === "") { root.clearPlace(); return }
    const s = root.suggestions[Math.max(0, Math.min(root.suggestion, root.suggestions.length - 1))]
    root.choose(s || { name: name, latitude: null, longitude: null })
  }
  function choose(s) {
    if (!s) return
    root.saving = true
    root.savedQueryLive = false
    root.place = { name: s.name, latitude: s.latitude, longitude: s.longitude }
    root.store(s.name, s.latitude, s.longitude)
  }
  function clearPlace() {
    root.store("", null, null)
    root.ipPlace = ""
    root.stopEditing()
  }
  function store(name, lat, lon) {
    if (name && lat !== null && lon !== null) storeProc.command = [Util.localPath(Qt.resolvedUrl("morpher-weather-location")), "--set", name, lat + "," + lon]
    else if (name) storeProc.command = [Util.localPath(Qt.resolvedUrl("morpher-weather-location")), "--set", name]
    else storeProc.command = [Util.localPath(Qt.resolvedUrl("morpher-weather-location")), "--clear"]
    storeProc.running = true
  }
  Process {
    id: storeProc
    onExited: code => {
      if (code !== 0 || !root.saving) return
      // the same place saved again changes no query: start the fetch here
      placeFile.reload()
      if (!root.savedQueryLive) {
        root.savedQueryLive = true
        root.stopFetches()
        Qt.callLater(root.refresh)
      }
    }
  }

  // city search, 300 ms after typing stops; one request at a time, and the
  // newest text is searched again when it changed meanwhile
  Timer { id: searchDelay; interval: 300; onTriggered: root.search() }
  function search() {
    const q = cityField.text.trim()
    if (q.length < 2) { root.suggestions = []; return }
    root.wantedSearch = q
    if (!searchProc.running) root.runSearch()
  }
  function runSearch() {
    root.runningSearch = root.wantedSearch
    searchProc.command = ["curl", "-fsS", "-A", root.agent, "--max-time", "5", "https://geocoding-api.open-meteo.com/v1/search?name="
      + encodeURIComponent(root.runningSearch) + "&count=5&language=en&format=json"]
    searchProc.running = true
  }
  Process {
    id: searchProc
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        const out = []
        if (root.editing) {
          let res = []
          try { res = JSON.parse(String(text || "{}")).results || [] } catch (e) { res = [] }
          for (const r of res) {
            if (!r || !r.name || r.latitude === undefined || r.longitude === undefined) continue
            out.push({ name: String(r.name), description: [r.admin1, r.country].filter(p => !!p).join(", "),
                       latitude: r.latitude, longitude: r.longitude })
          }
        }
        root.suggestions = out
        root.suggestion = 0
        if (root.wantedSearch !== root.runningSearch) Qt.callLater(root.runSearch)
      }
    }
  }

  // ---- open / close ----
  function open() {
    root.controller.show()
    placeFile.reload()
    root.refresh()
  }
  function close() {
    if (root.editing) root.stopEditing()
    root.controller.hide()
  }
  function toggle() { if (root.opened) root.close(); else root.open() }
  Command {
    enabled: root.ipcOwner
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(): void { root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function edit(): void { root.open(); root.startEditing() }
  }

  // ---- control-center glyph (its clicks are taken by the control center) ----
  visible: root.label !== ""
  implicitWidth: root.opened ? layout.width : compactGlyph.implicitWidth
  implicitHeight: root.opened ? layout.height : compactGlyph.implicitHeight
  Text {
    id: compactGlyph
    visible: !root.opened
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: root.label
    color: IslandStyle.text
    font { family: IslandStyle.iconFont; pixelSize: 14 }
  }

  // ---- the panel ----
  readonly property color tint: ThemeColors.notchAccent
  readonly property real notchWidth: layout.width + 32
  property string focusSection: "header"
  property int headerIndex: 0
  property int selectedIndex: 0
  onOpenedChanged: if (opened) { root.focusSection = "header"; root.headerIndex = 0; root.selectedIndex = 0 }

  readonly property var wheelRows: root.editing
    ? root.suggestions.map(s => ({ title: s.name || "", detail: s.description || "", icon: "\u{f034e}", lit: false, section: "LOCATIONS" }))
    : root.days.map((d, i) => {
        const name = root.dayName(d.date)
        return { title: i === 0 && name === Qt.formatDate(new Date(), "dddd") ? "Today" : name,
                 detail: root.degrees(root.imperial ? d.hiF : d.hiC) + " / " + root.degrees(root.imperial ? d.loF : d.loC),
                 icon: d.icon, lit: false, section: "FORECAST" }
      })

  function pressIcon(i) {
    if (i === 0) { if (root.editing) root.stopEditing(); else root.startEditing() }
    else root.refresh()
  }
  function handleKey(event) {
    if (root.editing) return false
    const k = event.key
    if (root.focusSection === "wheel") {
      if (k === Qt.Key_Down) { if (root.wheelRows.length > 0) root.selectedIndex = Math.min(root.wheelRows.length - 1, root.selectedIndex + 1); return true }
      if (k === Qt.Key_Up) { root.selectedIndex = Math.max(0, root.selectedIndex - 1); return true }
      if (k === Qt.Key_Left) { root.focusSection = "header"; return true }
      if (k === Qt.Key_Right) return true
    } else {
      if (k === Qt.Key_Left) { root.headerIndex = Math.max(0, root.headerIndex - 1); return true }
      if (k === Qt.Key_Right) {
        if (root.headerIndex < 1) root.headerIndex++
        else if (root.wheelRows.length > 0) root.focusSection = "wheel"
        return true
      }
      if (k === Qt.Key_Up || k === Qt.Key_Down) return true
    }
    if (k === Qt.Key_Tab) {
      root.focusSection = root.focusSection === "wheel" || root.wheelRows.length === 0 ? "header" : "wheel"
      return true
    }
    if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) {
      if (root.focusSection === "header") root.pressIcon(root.headerIndex)
      return true
    }
    return false
  }

  // the left half is as wide as its widest line
  readonly property string titleText: root.current ? root.temp + root.unit : "—"
  TextMetrics { id: mTitle; font.family: IslandStyle.font; font.pixelSize: IslandStyle.sizeTitle; font.weight: Font.DemiBold; text: root.titleText }
  TextMetrics { id: mPlace; font.family: IslandStyle.font; font.pixelSize: 9; font.bold: true; font.letterSpacing: 1; text: root.placeName.toUpperCase() }
  TextMetrics { id: mLabel; font.family: IslandStyle.font; font.pixelSize: IslandStyle.sizeSmall; text: "Feels like" }
  TextMetrics { id: mLabel2; font.family: IslandStyle.font; font.pixelSize: IslandStyle.sizeSmall; text: "Humidity" }
  TextMetrics {
    id: mValue
    font.family: IslandStyle.font
    font.pixelSize: IslandStyle.sizeSmall
    text: [root.feels, root.wind, root.humidity].reduce((a, b) => b.length > a.length ? b : a, "")
  }
  readonly property real leftWidth: Math.ceil(Math.max(mTitle.advanceWidth, mPlace.advanceWidth + 12,
    Math.max(mLabel.advanceWidth, mLabel2.advanceWidth) + mValue.advanceWidth + 24))

  SubLayout {
    id: layout
    visible: root.opened
    leftNeed: root.editing ? 190 : Math.max(120, root.leftWidth)
    rightNeed: wheel.blockW
    minHeight: 170

    SubHeader {
      tint: root.tint
      width: parent.width
      icon: root.label || "\u{f0590}"
      iconLit: !!root.current
      title: root.titleText
      phrase: root.placeName !== "" ? root.placeName : (root.current ? "" : "Fetching forecast")
    }
    SubIconRow {
      id: icons
      anchors.horizontalCenter: parent.horizontalCenter
      focused: root.focusSection === "header" && !root.editing
      current: root.headerIndex
      SubIcon {
        grow: icons.weight(0)
        glyph: "\u{f034e}"
        lit: true
        onClicked: { root.focusSection = "header"; root.headerIndex = 0; root.pressIcon(0) }
      }
      SubIcon {
        grow: icons.weight(1)
        glyph: "\u{f0450}"
        lit: !wttrProc.running && !meteoProc.running
        onClicked: { root.focusSection = "header"; root.headerIndex = 1; root.pressIcon(1) }
      }
    }
    // city search, only while editing
    Item {
      visible: root.editing
      width: parent.width
      height: 26
      Rectangle {
        anchors { left: parent.left; right: clearIcon.left; rightMargin: 8 }
        height: parent.height
        radius: IslandStyle.radiusSmall
        color: Qt.rgba(1, 1, 1, 0.06)
        border { width: 1; color: Qt.rgba(1, 1, 1, 0.14) }
        TextInput {
          id: cityField
          anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
          verticalAlignment: TextInput.AlignVCenter
          enabled: !root.saving
          clip: true
          color: IslandStyle.text
          font { family: IslandStyle.font; pixelSize: 11 }
          onTextChanged: if (root.editing && !root.saving) searchDelay.restart()
          Keys.onPressed: event => {
            event.accepted = true
            if (event.key === Qt.Key_Escape) root.stopEditing()
            else if (event.key === Qt.Key_Down) { if (root.suggestion < root.suggestions.length - 1) root.suggestion++ }
            else if (event.key === Qt.Key_Up) { if (root.suggestion > 0) root.suggestion-- }
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.commit()
            else event.accepted = false
          }
          Text {
            visible: cityField.text === ""
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Search city · empty = auto"
            color: IslandStyle.textFaint
            font { family: IslandStyle.font; pixelSize: 11 }
          }
        }
      }
      // back to "by IP"; a spinner while the new place loads
      Text {
        id: clearIcon
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        width: 16
        horizontalAlignment: Text.AlignHCenter
        textFormat: Text.PlainText
        text: root.saving ? "\u{f0996}" : "\u{f0156}"
        color: IslandStyle.textDetail
        font { family: IslandStyle.iconFont; pixelSize: IslandStyle.sizeDetail }
        RotationAnimator on rotation { running: root.saving; from: 0; to: 360; duration: 800; loops: Animation.Infinite }
        MouseArea {
          anchors { fill: parent; margins: -4 }
          enabled: !root.saving
          cursorShape: Qt.PointingHandCursor
          onClicked: root.clearPlace()
        }
      }
    }
    Column {
      visible: !!root.current && !root.editing
      width: parent.width
      spacing: 3
      SubDetail { label: "Feels like"; value: root.feels }
      SubDetail { label: "Wind"; value: root.wind }
      SubDetail { label: "Humidity"; value: root.humidity }
    }

    rightContent: SubWheel {
      id: wheel
      tint: root.tint
      anchors.fill: parent
      rows: root.wheelRows
      selectedIndex: root.editing ? root.suggestion : root.selectedIndex
      focused: root.editing || root.focusSection === "wheel"
      emptyText: root.editing ? (root.saving ? "Loading…" : "Type a city name") : "Fetching forecast…"
      onSelectRequested: i => {
        if (root.editing) root.suggestion = i
        else { root.focusSection = "wheel"; root.selectedIndex = i }
      }
      onActivated: i => {
        if (root.editing) root.choose(root.suggestions[i])
        else { root.focusSection = "wheel"; root.selectedIndex = i }
      }
    }
  }
}
