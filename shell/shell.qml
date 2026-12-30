import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

ShellRoot {
  id: root

  readonly property string homeDir: Quickshell.env("HOME") || ""
  readonly property string xdgConfig: Quickshell.env("XDG_CONFIG_HOME") || (homeDir + "/.config")
  readonly property string configDir: Quickshell.env("OPRO_CONFIG_DIR") || (xdgConfig + "/opro")
  readonly property string pluginsDir: Quickshell.env("OPRO_PLUGINS_DIR") || (configDir + "/plugins")
  readonly property string shellJsonPath: configDir + "/shell.json"

  property var shellConfig: ({})
  property var pluginManifests: ({})
  property var loadedOverlays: ({})
  property var _loadedOverlayUrls: ({})
  property int pluginRevision: 0

  readonly property var pluginAliases: ({
    "omarchy.image-picker": "opro.image-picker",
    "omarchy.emojis": "opro.emojis",
    "omarchy.dock": "opro.dock",
    "omarchy.osd": "opro.osd",
    "omarchy.lock": "opro.lock",
    "omarchy.clipboard": "opro.clipboard",
    "omarchy.power": "opro.power",
    "omarchy.menu": "opro.launcher",
    "omarchy.system-update": "opro.updates",
    "omarchy.tray": "opro.tray",
    "omarchy.notifications": "opro.notifications",
    "omarchy.polkit": "opro.polkit"
  })

  function resolvePluginId(id) {
    const raw = String(id || "")
    return pluginAliases[raw] || raw
  }

  // Hidden visual host so dynamic service/overlay/dock components can be instantiated
  // reliably (Repeater inside non-visual ShellRoot never instantiates delegates).
  Item {
    id: pluginHost
    visible: false
  }

  QtObject {
    id: shellApi
    property bool sessionLocked: false
    property var json: root.shellConfig
    property var services: ({})

    function toggle(pluginId, payload) {
      return root.togglePlugin(String(pluginId || ""), payload) === "ok"
    }

    function summon(pluginId, payload) {
      return root.summonPlugin(String(pluginId || ""), payload) === "ok"
    }

    function serviceFor(name) {
      return services[name] || null
    }
  }

  QtObject {
    id: barWidgetRegistry
    property var widgets: ({})
    property int revision: root.pluginRevision
    function metadataFor(id) {
      return pluginManifests[id] || null
    }
  }

  function parseShellConfig(text) {
    try {
      const obj = JSON.parse(String(text || "{}"))
      if (obj && typeof obj === "object") {
        shellConfig = obj
      }
    } catch (e) {
      console.warn("opro-shell: failed to parse shell.json:", e)
    }
  }

  function rescanPlugins() {
    scanProc.running = true
  }

  function reloadPlugins() {
    configFile.reload()
    rescanPlugins()
  }

  function reloadTheme() {
    Commons.Color.reload()
  }

  function syncOverlays() {
    const nextLoaded = Object.assign({}, root.loadedOverlays)
    const nextUrls = Object.assign({}, root._loadedOverlayUrls)

    for (let i = 0; i < overlayIds.length; i++) {
      const id = overlayIds[i]
      const manifest = root.pluginManifests[id] || null
      const entryRel = (manifest && manifest.entryPoints)
        ? (manifest.entryPoints.dock || manifest.entryPoints.service || manifest.entryPoints.panel || manifest.entryPoints.overlay || manifest.entryPoints.surface || manifest.entryPoints.main || "")
        : ""
      const url = (manifest && entryRel) ? Commons.Util.fileUrl(manifest._dir + "/" + entryRel) : ""

      if (!url) {
        if (nextLoaded[id]) {
          try { nextLoaded[id].destroy() } catch (e) {}
          delete nextLoaded[id]
          delete nextUrls[id]
        }
        continue
      }

      if (nextLoaded[id] && nextUrls[id] === url) {
        continue
      }

      if (nextLoaded[id]) {
        try { nextLoaded[id].destroy() } catch (e) {}
        delete nextLoaded[id]
        delete nextUrls[id]
      }

      const comp = Qt.createComponent(url)
      if (comp.status === Component.Error) {
        console.warn("opro-shell: failed to compile plugin", id + ":", comp.errorString())
        continue
      }
      if (comp.status !== Component.Ready) {
        console.warn("opro-shell: plugin not ready", id, url)
        continue
      }
      const inst = comp.createObject(pluginHost)
      if (!inst) {
        console.warn("opro-shell: createObject returned null for", id)
        continue
      }
      if ("shell" in inst) inst.shell = shellApi
      if ("manifest" in inst) inst.manifest = manifest
      if ("dockConfig" in inst) {
        inst.dockConfig = Qt.binding(() => (root.shellConfig && root.shellConfig.dock) ? root.shellConfig.dock : ({}))
      }
      if ("publishSessionLocked" in inst) {
        inst.publishSessionLocked = function(locked) { shellApi.sessionLocked = !!locked }
      }
      nextLoaded[id] = inst
      nextUrls[id] = url
    }

    root.loadedOverlays = nextLoaded
    root._loadedOverlayUrls = nextUrls
  }

  function togglePlugin(id, payload) {
    const resolved = resolvePluginId(id)
    if (!resolved) return "missing"
    const inst = loadedOverlays[resolved]
    if (!inst) return "not-found"
    if (resolved === "opro.lock" && typeof inst.beginLock === "function") {
      return inst.beginLock() ? "ok" : "failed"
    }
    if (typeof inst.toggle === "function") {
      if (payload !== undefined && payload !== null && String(payload).length > 0 && inst.toggle.length >= 1) {
        inst.toggle(String(payload))
      } else {
        inst.toggle()
      }
      return "ok"
    }
    if (typeof inst.open === "function" && inst.opened !== undefined) {
      if (inst.opened) inst.close()
      else inst.open(payload !== undefined && payload !== null ? String(payload) : "{}")
      return "ok"
    }
    return "not-found"
  }

  function summonPlugin(id, payload) {
    const resolved = resolvePluginId(id)
    if (!resolved) return "missing"
    const inst = loadedOverlays[resolved]
    if (!inst) return "not-found"
    if (resolved === "opro.lock" && typeof inst.beginLock === "function") {
      return inst.beginLock() ? "ok" : "failed"
    }
    if (typeof inst.open === "function") {
      inst.open(payload !== undefined && payload !== null ? String(payload) : "{}")
      return "ok"
    }
    if (typeof inst.toggle === "function") {
      inst.toggle()
      return "ok"
    }
    return "not-found"
  }

  IpcHandler {
    target: "shell"
    function toggle(pluginId: string): string { return root.togglePlugin(pluginId) }
    function summon(pluginId: string, payload: string): string { return root.summonPlugin(pluginId, payload) }
    function rescanPlugins(): string { root.rescanPlugins(); return "ok" }
    function reloadPlugins(): string { root.reloadPlugins(); return "ok" }
    function reloadTheme(): string { root.reloadTheme(); return "ok" }
    function ping(): string { return "ok" }
  }

  FileView {
    id: configFile
    path: root.shellJsonPath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.parseShellConfig(text())
  }

  Process {
    id: scanProc
    command: [
      "python3", "-c",
      "import json, pathlib, sys\n" +
      "root = pathlib.Path(sys.argv[1])\n" +
      "out = []\n" +
      "if root.is_dir():\n" +
      "  for d in sorted(root.glob('opro.*')):\n" +
      "    mf = d / 'manifest.json'\n" +
      "    if mf.is_file():\n" +
      "      try:\n" +
      "        m = json.loads(mf.read_text(encoding='utf-8'))\n" +
      "        m['_dir'] = str(d)\n" +
      "        out.append(m)\n" +
      "      except Exception: pass\n" +
      "print(json.dumps(out))\n",
      root.pluginsDir
    ]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          const list = JSON.parse(String(text || "[]"))
          const manifests = {}
          const widgets = {}
          for (let i = 0; i < list.length; i++) {
            const m = list[i]
            if (!m || !m.id) continue
            manifests[m.id] = m
            if (m.entryPoints && m.entryPoints.barWidget) {
              const url = Commons.Util.fileUrl(m._dir + "/" + m.entryPoints.barWidget)
              const prev = barWidgetRegistry.widgets ? barWidgetRegistry.widgets[m.id] : null
              let comp = (prev && prev.url === url && prev.component) ? prev.component : null
              if (!comp) {
                comp = Qt.createComponent(url)
                if (comp.status === Component.Error) {
                  console.warn("opro-shell: failed to compile bar widget", m.id + ":", comp.errorString())
                  comp = null
                }
              }
              if (comp) {
                widgets[m.id] = { component: comp, url: url, manifest: m }
              }
            }
          }
          root.pluginManifests = manifests
          barWidgetRegistry.widgets = widgets
          root.pluginRevision += 1
          root.syncOverlays()
        } catch (e) {
          console.warn("opro-shell: manifest scan failed:", e)
        }
      }
    }
  }

  readonly property string barId: (shellConfig && shellConfig.bar && shellConfig.bar.id) ? String(shellConfig.bar.id) : "opro.bar"
  readonly property var barManifest: pluginManifests[barId] || null
  readonly property string barSource: (barManifest && barManifest.entryPoints && barManifest.entryPoints.bar)
    ? Commons.Util.fileUrl(barManifest._dir + "/" + barManifest.entryPoints.bar)
    : ""

  Loader {
    id: barLoader
    active: root.barSource !== ""
    source: root.barSource
    onLoaded: {
      if (!item) return
      if ("barConfig" in item) item.barConfig = Qt.binding(() => (root.shellConfig && root.shellConfig.bar) ? root.shellConfig.bar : ({}))
      if ("barWidgetRegistry" in item) item.barWidgetRegistry = barWidgetRegistry
      if ("shell" in item) item.shell = shellApi
      if ("manifest" in item) item.manifest = root.barManifest
      try {
        if ("omarchyConfigDir" in item) item.omarchyConfigDir = root.configDir
      } catch (e) {
      }
    }
  }

  readonly property var overlayIds: [
    "opro.dock", "opro.launcher", "opro.switcher", "opro.overview",
    "opro.drawer", "opro.snap", "opro.power", "opro.clipboard",
    "opro.image-picker", "opro.capture", "opro.desktop-menu",
    "opro.shortcuts", "opro.emojis", "opro.osd", "opro.lock",
    "opro.notifications", "opro.polkit"
  ]

  Component.onCompleted: rescanPlugins()
}
