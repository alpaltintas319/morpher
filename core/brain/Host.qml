import QtQuick 6.11
import QtQml.Models
import Quickshell
import Quickshell.Io

import "util"
import "../../Island"
import "AuthServiceStore.js" as AuthStore
import "../compositor"

// The shell root. Reads settings/shell.json, starts the modules named there
// (bar, services, panels, bar widgets), routes summon/hide/toggle, the global
// shortcuts and the IPC socket.
Item {
  id: shell

  // One instance each, handed to every module that asks for it.
  property PluginRegistry pluginRegistry: PluginRegistry { configSource: function() { return shell.shellConfig } }
  property BarWidgetRegistry barWidgetRegistry: BarWidgetRegistry { }
  property BrightnessKeys brightnessKeys: BrightnessKeys { host: shell }
  property BackgroundIntro bootIntro: BackgroundIntro { host: shell }

  // Exported by scripts/morpher-shell-launch.
  readonly property string morpherPath: Quickshell.env("MORPHER_SHELL_ROOT")
  readonly property string defaultsPath: morpherPath + "/core/brain/shell-defaults.json"
  readonly property string userConfigPath: Quickshell.env("HOME") + "/.config/morpher/settings/shell.json"

  // ------------------------------------------------------------ shell.json

  // Used until a shell.json is read, and when neither file is usable.
  readonly property var bareConfig: ({ version: 1, idle: { screensaver: 150, lock: 300 }, bar: { position: "top" }, plugins: [] })

  property var defaultsConfig: bareConfig
  property var shellConfig: bareConfig
  property bool shellConfigApplied: false

  function parseConfig(text, name) {
    if (!String(text || "").trim()) return null
    try {
      var parsed = JSON.parse(text)
      if (Util.isPlainObject(parsed) && parsed.version === 1) return parsed
      console.warn(name + " has no \"version\": 1, ignored")
    } catch (e) {
      console.warn(name + " unreadable, ignored: " + e)
    }
    return null
  }

  // The user file replaces the defaults whole; nothing is merged.
  function applyShellConfig() {
    shellConfig = parseConfig(userConfigFile.text(), "settings/shell.json") || defaultsConfig
    shellConfigApplied = true
  }

  onShellConfigChanged: {
    failedBarId = ""
    pluginRegistry.registryRevision++
    pluginRegistry.pluginsChanged()
  }

  FileView {
    id: defaultsFile
    path: shell.defaultsPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      shell.defaultsConfig = shell.parseConfig(text(), "core/brain/shell-defaults.json") || shell.bareConfig
      shell.applyShellConfig()
    }
    onLoadFailed: {
      shell.defaultsConfig = shell.bareConfig
      shell.applyShellConfig()
    }
  }

  FileView {
    id: userConfigFile
    path: shell.userConfigPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: shell.applyShellConfig()
    onLoadFailed: shell.applyShellConfig()
  }

  Component.onCompleted: {
    console.log("morpher-shell root=" + morpherPath + " config=" + userConfigPath)
    pluginRegistry.rescan()
  }

  // Hands a module what it declares a property for.
  function inject(item, manifest) {
    if ("morpherPath" in item) item.morpherPath = shell.morpherPath
    if ("shell" in item) item.shell = shell
    if ("manifest" in item) item.manifest = manifest
    if ("barWidgetRegistry" in item) item.barWidgetRegistry = shell.barWidgetRegistry
    if ("pluginRegistry" in item) item.pluginRegistry = shell.pluginRegistry
  }

  function withKey(map, key, value) {
    var next = ({})
    for (var k in map) next[k] = map[k]
    next[key] = value
    return next
  }

  function withoutKey(map, key) {
    var next = ({})
    for (var k in map) if (k !== key) next[k] = map[k]
    return next
  }

  function moduleFor(id) {
    return pluginRegistry.installedPlugins[String(id || "")] || null
  }

  function hasKind(manifest, kind) {
    return pluginRegistry.hasKind(manifest, kind)
  }

  // ------------------------------------------------------------------- bar

  // core.bar is the built-in fallback (FallbackBar), not a module.
  readonly property string defaultBarId: "core.bar"
  readonly property var barConfig: Util.isPlainObject(shellConfig.bar) ? shellConfig.bar : ({})
  readonly property string selectedBarId: String(barConfig.id || "") || defaultBarId
  // a bar that failed to load is skipped until shell.json changes
  property string failedBarId: ""
  readonly property string selectedBarUrl: {
    pluginRegistry.registryRevision
    var manifest = moduleFor(selectedBarId)
    return hasKind(manifest, "bar") ? pluginRegistry.entryPointUrl(manifest, "bar") : ""
  }
  readonly property string activeBarId: selectedBarId !== failedBarId && selectedBarUrl !== "" ? selectedBarId : defaultBarId
  readonly property var activeBarManifest: {
    pluginRegistry.registryRevision
    return moduleFor(activeBarId)
  }
  property var bar: null

  onBarConfigChanged: if (bar && "barConfig" in bar) bar.barConfig = barConfig

  function attachBar(item, manifest) {
    if (!item) return
    inject(item, manifest)
    if ("barConfig" in item) item.barConfig = shell.barConfig
    shell.bar = item
  }

  // Before shell.json and the module list are read, the configured bar is not
  // known yet; building the fallback then would only throw it away. It may
  // start once both are in, or after 5 s if the scan hangs.
  readonly property bool barFallbackAllowed: fallbackDeadline.passed || (shellConfigApplied
    && (selectedBarId === defaultBarId || pluginRegistry.firstScanDone))
  Timer { id: fallbackDeadline; property bool passed: false; interval: 5000; running: true; onTriggered: passed = true }

  // No bindings inside: here `shell` would mean FallbackBar's own property.
  Component { id: fallbackBarComponent; FallbackBar { } }

  Loader {
    active: shell.activeBarId === shell.defaultBarId && shell.barFallbackAllowed
    sourceComponent: fallbackBarComponent
    onLoaded: shell.attachBar(item, null)
    onActiveChanged: if (!active && shell.activeBarId !== shell.defaultBarId) shell.bar = null
  }

  Loader {
    active: !shell.pluginReloading && shell.activeBarId !== shell.defaultBarId
    source: active ? shell.selectedBarUrl : ""
    asynchronous: true
    onLoaded: shell.attachBar(item, shell.activeBarManifest)
    onActiveChanged: if (!active) shell.bar = null
    onStatusChanged: {
      if (status !== Loader.Error) return
      console.warn("bar " + shell.activeBarId + " failed to load, using the fallback bar")
      shell.failedBarId = shell.activeBarId
    }
  }

  // -------------------------------------------------------------- services

  // id -> instance, for every running service except the authentication ones
  property var _services: ({})
  readonly property var services: _services
  property var _starting: ({})

  function serviceFor(id) {
    return _services[String(id)] || null
  }

  // Takes an old core.* name too.
  function firstPartyServiceFor(id) {
    return serviceFor(pluginRegistry.resolveEnabledId(id))
  }

  // Lock and polkit see passwords: they get no parent and stay out of
  // `services`, held only by this file's private AuthStore copy.
  function isAuthModule(manifest) {
    return !!manifest && Array.isArray(manifest.capabilities) && manifest.capabilities.indexOf("authentication") !== -1
  }

  function serviceUrl(manifest) {
    return hasKind(manifest, "service") ? pluginRegistry.entryPointUrl(manifest, "service") : ""
  }

  function wantsService(id) {
    return serviceUrl(moduleFor(id)) !== "" && pluginRegistry.isEnabled(id)
  }

  function startService(id, manifest) {
    if (_starting[id]) return
    var auth = isAuthModule(manifest)
    var component = Qt.createComponent(serviceUrl(manifest), Component.PreferSynchronous)
    function finish() {
      shell._starting = shell.withoutKey(shell._starting, id)
      if (component.status !== Component.Ready) {
        console.warn("service " + id + " failed to load: " + component.errorString())
        return
      }
      var instance = component.createObject(null)
      if (!instance) {
        console.warn("service " + id + " could not be created")
        return
      }
      shell.inject(instance, manifest)
      if (auth) AuthStore.put(id, instance)
      else shell._services = shell.withKey(shell._services, id, instance)
    }
    if (component.status === Component.Loading) {
      _starting = withKey(_starting, id, true)
      component.statusChanged.connect(finish)
    } else {
      finish()
    }
  }

  function stopService(id) {
    var instance = _services[id]
    _services = withoutKey(_services, id)
    if (instance) instance.destroy()
  }

  function syncServices() {
    var modules = pluginRegistry.installedPlugins
    for (var id in modules) {
      if (!wantsService(id)) continue
      var manifest = modules[id]
      if (isAuthModule(manifest)) {
        if (_services[id]) stopService(id)
        if (AuthStore.has(id)) { AuthStore.setManifest(id, manifest); continue }
      } else {
        if (AuthStore.has(id)) AuthStore.drop(id)
        var running = _services[id]
        if (running) {
          if ("shell" in running) running.shell = shell
          if ("manifest" in running) running.manifest = manifest
          continue
        }
      }
      startService(id, manifest)
    }
    for (var publicId in _services)
      if (!wantsService(publicId)) stopService(publicId)
    var held = AuthStore.ids()
    for (var i = 0; i < held.length; i++)
      if (!wantsService(held[i]) || !isAuthModule(modules[held[i]])) AuthStore.drop(held[i])
  }

  // keepLoaded services (lock, idle, polkit...) outlive a module reload:
  // dropping the lock client while Hyprland still holds the session lock
  // brings up the crashed-lockscreen screen.
  function keepsLoaded(id) {
    var manifest = moduleFor(id)
    return !!manifest && manifest.keepLoaded === true
  }

  function stopReloadableServices() {
    for (var id in _services)
      if (!keepsLoaded(id)) stopService(id)
    var held = AuthStore.ids()
    for (var i = 0; i < held.length; i++)
      if (!keepsLoaded(held[i])) AuthStore.drop(held[i])
  }

  // --------------------------------------------------------------- panels

  // Panels, overlays and menus load into the Instantiator below; bar widgets
  // with a panel live inside the bar and are opened through it.
  property var openPanelIds: ({})
  // id -> payloads waiting for the panel to load, in arrival order
  property var pendingPayloads: ({})
  property var panelLoaders: ({})

  readonly property var panelKinds: ["panel", "overlay", "menu"]

  function panelKindOf(manifest) {
    for (var i = 0; i < panelKinds.length; i++)
      if (hasKind(manifest, panelKinds[i])) return panelKinds[i]
    return ""
  }

  function isBarWidgetPanel(id) {
    var manifest = moduleFor(id)
    return hasKind(manifest, "bar-widget") && panelKindOf(manifest) === ""
  }

  function summon(id, payloadJson) {
    var key = pluginRegistry.resolveEnabledId(id)
    if (!moduleFor(key)) {
      console.warn("summon: no module " + key)
      return false
    }
    if (!pluginRegistry.isEnabled(key)) {
      console.warn("summon: module " + key + " is off")
      return false
    }
    if (isBarWidgetPanel(key)) {
      var shown = !!bar && typeof bar.summonBarWidget === "function" && bar.summonBarWidget(key) === true
      if (!shown) console.warn("summon: the bar has no " + key)
      return shown
    }
    openPanelIds = withKey(openPanelIds, key, true)
    pendingPayloads = withKey(pendingPayloads, key, (pendingPayloads[key] || []).concat([payloadJson || ""]))
    deliverPayloads(key)
    return true
  }

  function hide(id) {
    var key = pluginRegistry.resolveEnabledId(id)
    if (!key) return false
    if (isBarWidgetPanel(key)) {
      var hidden = !!bar && typeof bar.hideBarWidget === "function" && bar.hideBarWidget(key) === true
      if (!hidden) console.warn("hide: the bar has no " + key)
      return hidden
    }
    callPanel(key, "close", null)
    if (openPanelIds[key]) openPanelIds = withoutKey(openPanelIds, key)
    return true
  }

  function isPanelOpen(key) {
    if (isBarWidgetPanel(key))
      return !!bar && typeof bar.isBarWidgetOpen === "function" && bar.isBarWidgetOpen(key)
    var loader = panelLoaders[key]
    if (loader && loader.item && loader.item.opened !== undefined) return loader.item.opened === true
    return openPanelIds[key] === true
  }

  function toggle(id, payloadJson) {
    var key = pluginRegistry.resolveEnabledId(id)
    return isPanelOpen(key) ? hide(key) : summon(key, payloadJson)
  }

  function deliverPayloads(key) {
    var loader = panelLoaders[key]
    var queue = pendingPayloads[key]
    if (!loader || !loader.item || !queue || queue.length === 0) return
    pendingPayloads = withoutKey(pendingPayloads, key)
    if (typeof loader.item.open !== "function") return
    for (var i = 0; i < queue.length; i++) {
      try { loader.item.open(queue[i]) } catch (e) { console.warn(key + " open() threw: " + e) }
    }
  }

  // "unknown" when the panel or method is missing, "error" when it threw.
  function callPanel(key, method, arg) {
    var loader = panelLoaders[key]
    if (!loader || !loader.item || typeof loader.item[method] !== "function") return "unknown"
    try {
      var result = loader.item[method](arg)
      return result === undefined || result === null ? "ok" : String(result)
    } catch (e) {
      console.warn(key + " " + method + "() threw: " + e)
      return "error"
    }
  }

  function unloadPanels() {
    for (var key in panelLoaders) hide(key)
    panelModel.clear()
    panelLoaders = ({})
    pendingPayloads = ({})
    openPanelIds = ({})
  }

  // Synced in place: rebuilding the whole model on each registry change would
  // restart every keepLoaded panel's async load while the last still runs,
  // and two copies could live at once.
  ListModel { id: panelModel }

  function syncPanels() {
    var wanted = ({})
    var order = []
    var modules = pluginRegistry.installedPlugins
    for (var id in modules) {
      var kind = panelKindOf(modules[id])
      if (!kind || !pluginRegistry.isEnabled(id)) continue
      wanted[id] = { pluginId: id, entryKind: kind, keepLoaded: modules[id].keepLoaded === true,
                     sourceUrl: String(pluginRegistry.entryPointUrl(modules[id], kind) || "") }
      order.push(id)
    }
    for (var row = panelModel.count - 1; row >= 0; row--) {
      var have = panelModel.get(row)
      var want = wanted[have.pluginId]
      if (want && want.entryKind === have.entryKind && want.keepLoaded === have.keepLoaded && want.sourceUrl === have.sourceUrl)
        delete wanted[have.pluginId]
      else
        panelModel.remove(row)
    }
    for (var i = 0; i < order.length; i++)
      if (wanted[order[i]]) panelModel.append(wanted[order[i]])
  }

  Instantiator {
    model: panelModel

    delegate: QtObject {
      id: panel
      required property string pluginId
      required property string entryKind
      required property bool keepLoaded
      required property string sourceUrl

      property Loader loader: Loader {
        source: panel.sourceUrl
        active: panel.sourceUrl !== "" && (panel.keepLoaded || shell.openPanelIds[panel.pluginId] === true)
        asynchronous: true
        onLoaded: {
          if (!item) return
          shell.inject(item, shell.moduleFor(panel.pluginId))
          if ("service" in item) item.service = shell.serviceFor(panel.pluginId)
          shell.panelLoaders = shell.withKey(shell.panelLoaders, panel.pluginId, this)
          shell.deliverPayloads(panel.pluginId)
        }
        onStatusChanged: {
          if (status !== Loader.Error) return
          console.warn("panel " + panel.pluginId + " failed to load")
          shell.hide(panel.pluginId)
        }
        Component.onDestruction: {
          if (shell.panelLoaders[panel.pluginId]) shell.panelLoaders = shell.withoutKey(shell.panelLoaders, panel.pluginId)
        }
      }
    }
  }

  // ----------------------------------------------------------- bar widgets

  // id -> { url, component }; component is null while the load runs, so a
  // second sync does not start a second copy of the same widget.
  property var widgetComponents: ({})

  function syncWidgets() {
    var modules = pluginRegistry.installedPlugins
    var wanted = ({})
    for (var id in modules) {
      var manifest = modules[id]
      if (!hasKind(manifest, "bar-widget") || !pluginRegistry.isEnabled(id)) continue
      var url = pluginRegistry.entryPointUrl(manifest, "barWidget")
      if (!url) {
        console.warn("bar widget " + id + " has no barWidget entry point")
        continue
      }
      wanted[id] = true
      var meta = { displayName: (manifest.barWidget && manifest.barWidget.displayName) || manifest.name, pluginId: id }
      var have = widgetComponents[id]
      if (have && have.url === url) {
        if (have.component) barWidgetRegistry.register(id, have.component, meta)
        continue
      }
      loadWidget(id, url, meta)
    }
    for (var loaded in widgetComponents) {
      if (wanted[loaded]) continue
      barWidgetRegistry.unregister(loaded)
      widgetComponents = withoutKey(widgetComponents, loaded)
    }
  }

  function loadWidget(id, url, meta) {
    widgetComponents = withKey(widgetComponents, id, { url: url, component: null })
    var component = Qt.createComponent(url, Component.Asynchronous)
    function finish() {
      if (component.status === Component.Loading) return
      var current = shell.widgetComponents[id]
      if (!current || current.url !== url) return
      if (component.status === Component.Ready) {
        shell.barWidgetRegistry.register(id, component, meta)
        shell.widgetComponents = shell.withKey(shell.widgetComponents, id, { url: url, component: component })
      } else {
        console.warn("bar widget " + id + " failed: " + component.errorString())
        shell.widgetComponents = shell.withoutKey(shell.widgetComponents, id)
        shell.pluginRegistry.pluginLoadFailed(id, component.errorString())
      }
    }
    if (component.status === Component.Loading) component.statusChanged.connect(finish)
    else finish()
  }

  function unloadWidgets() {
    for (var id in widgetComponents) barWidgetRegistry.unregister(id)
    widgetComponents = ({})
  }

  // ------------------------------------------------------- module reloads

  property bool pluginReloading: false
  property bool pluginReloadPending: false

  // Everything not keepLoaded is unloaded, the component cache cleared and
  // modules.json read again; the scan's end starts it all up.
  function reloadPlugins() {
    if (pluginReloading || pluginRegistry.scanning) {
      pluginReloadPending = true
      return
    }
    pluginReloading = true
    unloadPanels()
    stopReloadableServices()
    unloadWidgets()
    Qt.callLater(function() {
      if (!shell.pluginReloading) return
      if (shell.pluginRegistry.scanning) {
        shell.pluginReloadPending = true
        return
      }
      if (typeof Qt.clearComponentCache === "function") Qt.clearComponentCache()
      shell.pluginRegistry.rescan()
    })
  }

  function syncAll() {
    syncServices()
    syncPanels()
    syncWidgets()
  }

  Timer { id: reloadSoon; interval: 150; onTriggered: shell.reloadPlugins() }

  Connections {
    target: shell.pluginRegistry
    function onPluginsChanged() { if (!shell.pluginReloading) shell.syncAll() }
    function onLocalPluginChanged(id) {
      console.log("module list changed, reloading")
      reloadSoon.restart()
    }
    function onScanFinished() {
      shell.pluginReloading = false
      if (shell.pluginReloadPending) {
        shell.pluginReloadPending = false
        Qt.callLater(shell.reloadPlugins)
        return
      }
      shell.syncAll()
    }
  }

  // ------------------------------------------------------ global shortcuts

  // settings/shortcuts, one "<kind> <target>" per line. Hyprland
  // dispatches these straight to the shell: no client process per keypress.
  // default/hypr/helpers.lua reads the same list.
  FileView {
    id: shortcutsFile
    path: shell.morpherPath + "/settings/shortcuts"
    watchChanges: true
    onFileChanged: reload()
  }

  readonly property var shortcuts: {
    var out = []
    var lines = String(shortcutsFile.text() || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var m = /^(menu|panel|audio|brightness|ipc)\s+(\S+)\s*$/.exec(lines[i])
      if (m) out.push({ kind: m[1], target: m[2], name: m[1] + "." + m[2] })
    }
    return out
  }

  // ipc shortcut target -> the service that runs it
  readonly property var ipcShortcutServices: ({ media: "core.media", notifications: "core.notifications" })

  function runShortcut(entry) {
    switch (entry.kind) {
    case "menu":
      toggle("core.menu", JSON.stringify({ menu: entry.target }))
      break
    case "ipc": {
      // media.next -> the media service's next
      var dot = entry.target.indexOf(".")
      var target = entry.target.slice(0, dot)
      var method = entry.target.slice(dot + 1)
      var service = firstPartyServiceFor(ipcShortcutServices[target] || "")
      if (!service || typeof service.runShortcut !== "function" || !service.runShortcut(method))
        Util.execArgv(["morpher-shell", target, method])
      break
    }
    case "brightness":
      if (!brightnessKeys.handle(entry.target))
        Util.execArgv(["morpher-brightness-display", entry.target === "raise" ? "+5%" : "5%-"])
      break
    case "audio": {
      var media = firstPartyServiceFor("core.media")
      if (!media || !media.handleVolumeKey(entry.target))
        Util.execArgv(["morpher-audio-output-volume-stock", entry.target])
      break
    }
    default:
      toggle(entry.target, "{}")
    }
  }

  function shortcutLabel(entry) {
    if (entry.kind === "audio") return "Volume " + entry.target
    if (entry.kind === "brightness") return "Brightness " + entry.target
    if (entry.kind === "ipc") return "Run " + entry.target
    return "Toggle the " + entry.target + " " + entry.kind
  }

  Variants {
    model: shell.shortcuts

    GlobalKey {
      required property var modelData
      name: modelData.name
      description: shell.shortcutLabel(modelData)
      onPressed: shell.runShortcut(modelData)
    }
  }

  // ------------------------------------------------------------ IPC socket

  // morpher-shell talks here first (~5 ms with socat against ~45 ms for a
  // qs ipc client). Request: target, method, args split by \x1f, ended by
  // \x1e. Reply: "OK\x1f<output>" or "SKIP" when nothing ran, and then
  // morpher-shell asks qs ipc for the exact error. The name is a hash of the
  // root and the display, so each running shell has its own socket.
  readonly property string ipcSocketPath: Quickshell.env("XDG_RUNTIME_DIR") + "/morpher-shell-"
    + Qt.md5(morpherPath + "\n" + Quickshell.env("WAYLAND_DISPLAY")).slice(0, 16) + ".sock"

  SocketServer {
    active: shell.morpherPath !== ""
    path: shell.ipcSocketPath

    handler: Socket {
      id: connection
      parser: SplitParser {
        splitMarker: "\u001e"
        onRead: function(data) {
          var fields = String(data).split("\u001f")
          var result = fields.length >= 2 ? Commands.call(fields[0], fields[1], fields.slice(2)) : { ran: false }
          connection.write(result.ran ? "OK\u001f" + result.output + "\u001e" : "SKIP\u001e")
          connection.flush()
          connection.connected = false
        }
      }
    }
  }

  // ---------------------------------------------------- image picker IPC

  function imagePicker() {
    var loader = panelLoaders[pluginRegistry.resolveEnabledId("core.image-picker")]
    return loader && loader.item ? loader.item : null
  }

  // Used by scripts/morpher-menu-images.
  Command {
    target: "image-selector"

    function open(imageDirs: string, imageRowsB64: string, selectedImage: string, selectionFile: string,
                  doneFile: string, showLabels: string, filterable: string): string {
      var payload = JSON.stringify({
        imageDirs: imageDirs,
        imageRows: Util.decodeBase64(imageRowsB64),
        selectedImage: selectedImage,
        selectionFile: selectionFile,
        doneFile: doneFile,
        showLabels: showLabels,
        filterable: filterable
      })
      return shell.summon("core.image-picker", payload) ? "ok" : "unknown"
    }

    function cancel(doneFile: string): string {
      var picker = shell.imagePicker()
      if (picker && typeof picker.closeSelector === "function") picker.closeSelector(doneFile || "")
      else shell.hide("core.image-picker")
      return "ok"
    }

    // shown | hidden | gone: the script's watchdog
    function state(doneFile: string): string {
      var picker = shell.imagePicker()
      return picker && typeof picker.requestState === "function" ? picker.requestState(doneFile) : "gone"
    }

    function ping(): string {
      return "ok"
    }
  }

  // ------------------------------------------------------------ shell IPC

  Command {
    target: "shell"

    function ping(): string {
      return "ok"
    }

    // The theme switch (scripts/morpher-theme-set).
    function prepareThemeIntro(fromPath: string, token: string, colorsB64: string, shellB64: string): void {
      shell.bootIntro.prepareTheme(fromPath, token, colorsB64, shellB64)
    }

    function finishThemeIntro(token: string): void {
      shell.bootIntro.finishTheme(token)
    }

    function themeIntroStatus(token: string): string {
      return shell.bootIntro.themeStatus(token)
    }

    function themeIntroCoverStatus(token: string): string {
      return shell.bootIntro.themeCoverStatus(token)
    }

    function applyTheme(colorsB64: string, shellB64: string): string {
      shell.bootIntro.cancelTheme()
      var wallpaper = shell.firstPartyServiceFor("core.background")
      if (wallpaper && typeof wallpaper.setPendingTheme === "function" && typeof wallpaper.applyPendingTheme === "function") {
        wallpaper.setPendingTheme(colorsB64, shellB64)
        wallpaper.applyPendingTheme()
      } else {
        ThemeColors.load(Util.decodeBase64(colorsB64), Util.decodeBase64(shellB64))
      }
      return "ok"
    }

    function rescanPlugins(): void {
      shell.reloadPlugins()
    }

    function reloadConfig(): string {
      userConfigFile.reload()
      return "ok"
    }

    // Read by morpher-notch-check-new-widgets.
    function listPlugins(): string {
      var out = []
      var modules = shell.pluginRegistry.installedPlugins
      for (var id in modules) {
        var manifest = modules[id]
        var isBar = shell.hasKind(manifest, "bar")
        var active = isBar && id === shell.activeBarId
        out.push({
          id: id,
          name: manifest.name,
          kinds: manifest.kinds,
          enabled: isBar ? active
            : (shell.hasKind(manifest, "bar-widget") ? shell.pluginRegistry.onBar(id) : shell.pluginRegistry.isEnabled(id)),
          active: active,
          canDisable: !isBar,
          firstParty: false,
          alias: String(manifest.alias || "")
        })
      }
      out.sort(function(a, b) {
        var an = String(a.name || a.id), bn = String(b.name || b.id)
        return an < bn ? -1 : an > bn ? 1 : String(a.id).localeCompare(String(b.id))
      })
      return JSON.stringify(out)
    }

    function listShellConfig(): string {
      return JSON.stringify(shell.shellConfig)
    }

    function summon(id: string, payloadJson: string): string {
      return shell.summon(id, payloadJson) ? "ok" : "unknown"
    }

    function hide(id: string): void {
      shell.hide(id)
    }

    function toggle(id: string, payloadJson: string): void {
      shell.toggle(id, payloadJson)
    }

    // SUPER+CTRL+n: the n-th panel of a bar section; "unknown" if none.
    function togglePanelAt(section: string, index: string): string {
      var id = shell.bar && typeof shell.bar.panelWidgetIdAt === "function" ? shell.bar.panelWidgetIdAt(section, index) : ""
      if (!id) return "unknown"
      shell.toggle(id, "{}")
      return id
    }

    function call(id: string, method: string, arg: string): string {
      return shell.callPanel(shell.pluginRegistry.resolveEnabledId(id), method, arg)
    }
  }
}
