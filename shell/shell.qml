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
  property int pluginRevision: 0

  QtObject {
    id: shellApi
    property bool sessionLocked: false
    property var json: root.shellConfig
    property var services: ({})

    function toggle(pluginId) {
      root.togglePlugin(String(pluginId || ""))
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

  function togglePlugin(id) {
    if (!id) return "missing"
    const inst = loadedOverlays[id]
    if (inst && typeof inst.toggle === "function") {
      inst.toggle()
      return "ok"
    }
    if (inst && typeof inst.open === "function" && inst.opened !== undefined) {
      if (inst.opened) inst.close()
      else inst.open("{}")
      return "ok"
    }
    return "not-found"
  }

  IpcHandler {
    target: "shell"
    function toggle(pluginId: string): string { return root.togglePlugin(pluginId) }
    function rescanPlugins(): string { root.rescanPlugins(); return "ok" }
    function reloadPlugins(): string { root.reloadPlugins(); return "ok" }
    function reloadTheme(): string { root.reloadTheme(); return "ok" }
    function ping(): string { return "ok" }
  }

  FileView {
    id: configFile
    path: root.shellJsonPath
    watchChanges: true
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
              widgets[m.id] = Commons.Util.fileUrl(m._dir + "/" + m.entryPoints.barWidget)
            }
          }
          root.pluginManifests = manifests
          barWidgetRegistry.widgets = widgets
          root.pluginRevision += 1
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
      if ("omarchyConfigDir" in item) item.omarchyConfigDir = root.configDir
    }
  }

  readonly property var overlayIds: [
    "opro.dock", "opro.launcher", "opro.switcher", "opro.overview",
    "opro.drawer", "opro.snap", "opro.power", "opro.clipboard",
    "opro.image-picker", "opro.capture", "opro.desktop-menu",
    "opro.shortcuts", "opro.emojis", "opro.osd", "opro.lock"
  ]

  Repeater {
    model: root.overlayIds
    Loader {
      required property string modelData
      readonly property var manifest: root.pluginManifests[modelData] || null
      readonly property string entryRel: (manifest && manifest.entryPoints)
        ? (manifest.entryPoints.dock || manifest.entryPoints.overlay || manifest.entryPoints.surface || manifest.entryPoints.main || "")
        : ""
      active: manifest !== null && entryRel !== ""
      source: active ? Commons.Util.fileUrl(manifest._dir + "/" + entryRel) : ""
      onLoaded: {
        if (!item) return
        if ("shell" in item) item.shell = shellApi
        if ("manifest" in item) item.manifest = manifest
        if ("configDir" in item) item.configDir = root.configDir
        if ("omarchyConfigDir" in item) item.omarchyConfigDir = root.configDir
        if ("dockConfig" in item) item.dockConfig = Qt.binding(() => (root.shellConfig && root.shellConfig.dock) ? root.shellConfig.dock : ({}))
        const next = Object.assign({}, root.loadedOverlays)
        next[modelData] = item
        root.loadedOverlays = next
      }
    }
  }

  Component.onCompleted: rescanPlugins()
}
