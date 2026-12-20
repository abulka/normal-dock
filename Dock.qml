import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.Commons
import "DockModel.js" as DockModel
import "AppSearch.js" as AppSearch

// An app dock: pinned apps, running apps, and a grid of every app. A floating
// workspace has no tiles to hand the apps out, so the dock is a place to find
// them there. Tiled workspaces get it too, unless turned off. It stays out
// on an empty workspace and hides once there is a window, and it is where
// minimized windows wait.
Item {
  id: root

  property var shell: null
  property var manifest: null
  // Set by the shell host on plugins that declare it; the env fallback
  // covers a plain quickshell run.
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")

  // The scoped shell API grants an app library only to menu-kind plugins,
  // so a cloned dock gets none from the host and uses its own below.
  readonly property var appLibrary: shell && shell.appLibrary ? shell.appLibrary : localAppLibrary

  // A cloned dock runs third-party, behind the scoped shell API, which
  // carries no shellConfig. Its settings and pins live in shell.json, so
  // the clone reads that file, and the packaged defaults it falls back
  // to, itself, and follows changes to either.
  property var userDock: ({})
  property var defaultDock: ({})

  readonly property var dockConfig: root.userDock
  readonly property var defaultDockConfig: root.defaultDock

  FileView {
    path: (Quickshell.env("HOME") || "") + "/.config/omarchy/shell.json"
    watchChanges: true
    atomicWrites: true
    printErrors: false
    onLoaded: {
      try {
        var parsed = JSON.parse(text())
        root.userDock = parsed && parsed.dock ? parsed.dock : ({})
      } catch (e) { root.userDock = ({}) }
    }
    onLoadFailed: root.userDock = ({})
    onFileChanged: reload()
  }

  FileView {
    path: root.omarchyPath + "/config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onLoaded: {
      try {
        var parsed = JSON.parse(text())
        root.defaultDock = parsed && parsed.dock ? parsed.dock : ({})
      } catch (e) { root.defaultDock = ({}) }
    }
    onLoadFailed: root.defaultDock = ({})
    onFileChanged: reload()
  }

  // Upstream drift: this dock is a fork, so when Omarchy's built-in dock
  // moves ahead, the new work is missing here until someone re-syncs.
  // The fork-time hash of the packaged DockModel.js (kept identical in
  // this repo) is compared at startup; a mismatch notifies once per new
  // upstream hash — a marker file in the state dir keeps it from
  // repeating on every shell start.
  readonly property string forkDockModelHash: "c9f9de19"

  FileView {
    path: root.omarchyPath + "/shell/plugins/dock/DockModel.js"
    printErrors: false
    onLoaded: root.checkUpstreamDrift(text())
  }

  function upstreamHash(text) {
    var hash = 0x811c9dc5
    for (var i = 0; i < text.length; i++) {
      hash ^= text.charCodeAt(i)
      hash = Math.imul(hash, 0x01000193) >>> 0
    }
    return ("0000000" + hash.toString(16)).slice(-8)
  }

  function checkUpstreamDrift(text) {
    var hash = root.upstreamHash(text)
    if (!hash || hash === root.forkDockModelHash) return
    var stateDir = (Quickshell.env("HOME") || "") + "/.local/state/omarchy"
    var marker = stateDir + "/normal-dock-drift-" + hash
    Util.execDetached("test -f " + Util.shellQuote(marker)
      + " || { mkdir -p " + Util.shellQuote(stateDir)
      + " && omarchy-notification-send 'Normal Dock' 'The built-in Omarchy dock has changed since this fork was made. Please raise an issue at github.com/abulka/normal-dock so it can be re-synced.'"
      + " && touch " + Util.shellQuote(marker) + "; }")
  }

  // The dock's own app library, for the scoped shell that grants none:
  // search and names come from the bundled AppSearch, launches go the way
  // AppLibrary sends them — terminal apps through Omarchy's TUI launcher,
  // the rest through gtk-launch under uwsm-app — and icons resolve by file
  // first, like AppLibrary, before Qt's themed lookup. It has no version
  // scan and no hidden-entry filters, so the grid's version line stays
  // empty and hidden apps still list.
  QtObject {
    id: localAppLibrary

    signal appsChanged()
    signal removalNeedsTerminal()

    property int appsRevision: DesktopEntries.applications.values.length
    onAppsRevisionChanged: appsChanged()

    // Omarchy's own app icons are linked into the user's icon dir and
    // redrawn in place after each theme switch, which writes icons.revision.
    // Resolve them to their files first: qtengine's KIconLoader prefers a
    // packaged PNG over a user SVG of the same name, so a plain themed lookup
    // turns e.g. Activity Monitor's themed btop.svg into btop's red B.
    readonly property string home: Quickshell.env("HOME")
    readonly property string userIconsPath: (Quickshell.env("XDG_DATA_HOME") || home + "/.local/share") + "/icons/"
    property var iconIndex: ({})
    property var pendingIconIndex: ({})
    property bool iconRescanQueued: false
    property int themeRevision: 0
    property string lastLinksRevision: ""
    property bool iconsRevisionInitialized: false

    function entryName(entry) {
      return AppSearch.entryName(entry)
    }

    function sortedEntries(query) {
      return AppSearch.sortedEntries(DesktopEntries.applications.values || [], query, function() { return false })
    }

    function iconSource(icon) {
      var revision = localAppLibrary.themeRevision
      function indexedUrl(name) {
        var path = localAppLibrary.iconIndex && Object.prototype.hasOwnProperty.call(localAppLibrary.iconIndex, name) ? localAppLibrary.iconIndex[name] : ""
        return path ? Util.fileUrl(path) + (path.indexOf(localAppLibrary.userIconsPath) === 0 ? "?theme=" + revision : "") : ""
      }
      function lookup(name) {
        var value = String(name || "")
        if (value.length === 0) return ""
        if (value.indexOf("file://") === 0 || value.indexOf("image://") === 0) return value
        if (value.charAt(0) === "/") return Util.fileUrl(value)
        var found = indexedUrl(value)
        if (found) return found
        return Quickshell.iconPath(value, true)
      }
      var candidates = Array.isArray(icon) ? icon : [icon]
      for (var i = 0; i < candidates.length; i++) {
        var resolved = lookup(candidates[i])
        if (resolved.length > 0) return resolved
      }
      return indexedUrl("application-x-executable") || Quickshell.iconPath("application-x-executable", true)
    }

    function indexIconLine(path) {
      var value = String(path || "").trim()
      if (value.length === 0) return
      var slash = value.lastIndexOf("/")
      var file = slash >= 0 ? value.slice(slash + 1) : value
      var dot = file.lastIndexOf(".")
      var name = dot > 0 ? file.slice(0, dot) : file
      if (name.length > 0 && localAppLibrary.pendingIconIndex[name] === undefined)
        localAppLibrary.pendingIconIndex[name] = value
    }

    function iconIndexScanCommand() {
      // One winning app/device icon per basename across the XDG icon dirs and
      // /usr/share/pixmaps, deduplicated in awk so SVG wins over PNG and XDG
      // directory precedence is preserved. Mirrors shell/services/AppLibrary.qml.
      return [
        'dirs=("$HOME/.icons" "${XDG_DATA_HOME:-$HOME/.local/share}/icons");',
        'IFS=":" read -ra xdg_dirs <<< "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}";',
        'for d in "${xdg_dirs[@]}"; do [[ -n $d ]] && dirs+=("$d/icons"); done;',
        '{',
        '  for base in "${dirs[@]}"; do',
        '    [[ -d $base ]] && find "$base" \\( \\( -path "*/apps/*" -o -path "*/devices/*" \\) \\( -name "*.svg" -o -name "*.png" \\) -o \\( -path "*/mimetypes/*" -name "application-x-executable.png" \\) \\) 2>/dev/null;',
        '    echo;',
        '  done;',
        '  find /usr/share/pixmaps -maxdepth 1 \\( -name "*.svg" -o -name "*.png" \\) 2>/dev/null;',
        '} | awk \'',
        '!length { dir++; next }',
        '{',
        '  name = $0; sub(/^.*\\//, "", name); sub(/\\.[^.]+$/, "", name);',
        '  if (!length(name)) next;',
        '  is_png = !/\\.svg$/;',
        '  tier = ($0 ~ /\\/(Adwaita|AdwaitaLegacy|hicolor)\\//) ? 0 : ($0 ~ /\\/HighContrast\\//) ? 2 : 1;',
        '  sz = is_png && match($0, /\\/[0-9]+x[0-9]+[@\\/]/) ? substr($0, RSTART + 1) + 0 : 0;',
        '  if (!(name in best)) {',
        '    order[++count] = name;',
        '    best[name] = $0; best_png[name] = is_png; best_dir[name] = dir; best_tier[name] = tier; best_sz[name] = sz;',
        '  } else if (!is_png) {',
        '    if (best_png[name] || (dir == best_dir[name] && tier < best_tier[name])) { best[name] = $0; best_png[name] = 0; best_dir[name] = dir; best_tier[name] = tier; best_sz[name] = 0 }',
        '  } else if (best_png[name] && (dir < best_dir[name] || (dir == best_dir[name] && (tier < best_tier[name] || (tier == best_tier[name] && sz > best_sz[name]))))) {',
        '    best[name] = $0; best_dir[name] = dir; best_tier[name] = tier; best_sz[name] = sz;',
        '  }',
        '}',
        'END {',
        '  for (i = 1; i <= count; i++) if (!best_png[order[i]]) print best[order[i]];',
        '  for (i = 1; i <= count; i++) if (best_png[order[i]]) print best[order[i]];',
        '}\''
      ].join(' ')
    }

    function refreshIcons() {
      if (dockIconIndexScan.running) localAppLibrary.iconRescanQueued = true
      else dockIconIndexScan.running = true
    }

    function refreshVersions() {}

    function launch(desktopId, name) {
      var id = String(desktopId || "")
      if (!id) return
      var entry = DesktopEntries.byId(id)
      var command = entry && entry.runInTerminal
        ? (entry.command || []).filter(function(word) { return !/^%[a-zA-Z]$/.test(String(word)) })
        : []
      if (command.length > 0) {
        Util.execArgv(["omarchy-launch-tui"].concat(command))
        return
      }
      Util.execArgv(["uwsm-app", "--", "gtk-launch", "--", id + ".desktop"])
    }

    function remove(desktopId, name) {
      var id = String(desktopId || "")
      if (!id) return
      Util.execArgv(["bash", "-lc", 'exec "$@"', "bash", root.omarchyPath + "/bin/omarchy-remove-launcher-entry", id, String(name || id)])
    }
  }

  Process {
    id: dockIconIndexScan
    command: ["bash", "-c", localAppLibrary.iconIndexScanCommand()]
    stdout: SplitParser { onRead: function(line) { localAppLibrary.indexIconLine(line) } }
    onStarted: localAppLibrary.pendingIconIndex = ({})
    onExited: {
      localAppLibrary.iconIndex = localAppLibrary.pendingIconIndex
      if (localAppLibrary.iconRescanQueued) {
        localAppLibrary.iconRescanQueued = false
        running = true
      }
    }
  }

  Timer {
    id: dockIconIndexDebounce
    interval: 750
    onTriggered: localAppLibrary.refreshIcons()
  }

  FileView {
    path: localAppLibrary.home + "/.local/state/omarchy/current/icons.revision"
    watchChanges: true
    preload: true
    printErrors: false
    onFileChanged: reload()
    onLoadFailed: localAppLibrary.iconsRevisionInitialized = true
    onLoaded: {
      var parts = String(text() || "").trim().split(/\s+/)
      var linksRev = parts.length >= 2 ? parts[1] : ""
      if (!localAppLibrary.iconsRevisionInitialized) {
        localAppLibrary.iconsRevisionInitialized = true
        localAppLibrary.lastLinksRevision = linksRev
        return
      }
      localAppLibrary.themeRevision++
      // Theme switches redraw existing icon files in place; only rescan the
      // icon tree when the link-change revision advances (or if an older writer
      // omitted it, or the index has not been populated yet).
      if (linksRev === "" || linksRev !== localAppLibrary.lastLinksRevision || Object.keys(localAppLibrary.iconIndex).length === 0) {
        localAppLibrary.lastLinksRevision = linksRev
        localAppLibrary.refreshIcons()
      }
    }
  }

  Connections {
    target: DesktopEntries.applications
    function onValuesChanged() { dockIconIndexDebounce.restart() }
  }

  readonly property string position: DockModel.normalizePosition(dockConfig.position)
  readonly property bool vertical: DockModel.isVertical(position)
  readonly property string visibility: DockModel.normalizeVisibility(dockConfig.visibility, dockConfig.autohide)
  // Auto unless set to glassy or none, or turned on or off as the
  // backdrop it used to be.
  readonly property string background: dockConfig.background || (dockConfig.backdrop === false ? "none" : dockConfig.backdrop === true ? "glassy" : "auto")
  // Hyprland blurs behind the dock only while its toggle follows a dock that is
  // turned on and may show its shelf, so whatever wrote shell.json, the shell
  // brings it along, from its first start onwards.
  readonly property bool blurred: background !== "none" && visibility !== "off"
  onBlurredChanged: Util.execDetached("omarchy-dock sync-glass")

  // A dock being dragged by its apps button: the screen it is on, the edge it
  // would land on, and its size, for the outline that previews the move.
  property var moveScreen: null
  property string moveEdge: ""
  property real moveLength: 0
  property real moveThickness: 0

  // The dock's order for the session, as desktop ids, set when the user moves
  // an app: a drag moves it, and keeping it in the dock puts it at the end. An
  // app the order does not know yet goes at the end. Pins are saved in this
  // order.
  property var order: []

  // A reorder shows at once rather than when the saved config comes back.
  // Pins saved from outside the dock in another order, such as a reset to the
  // defaults, take over from the session's order.
  property var pendingPins: null
  onDockConfigChanged: {
    if (!pendingPins && !DockModel.orderKeepsPins(order, DockModel.pinnedIds(dockConfig, defaultDockConfig))) order = []
    pendingPins = null
  }

  // Entries that can claim a terminal app's window: those run in a terminal,
  // and those that hand the terminal an app id of their own.
  readonly property var terminalEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (entry.runInTerminal || String(entry.execString || "").indexOf("--app-id=") >= 0)
        out.push({ id: entry.id, execString: entry.execString, command: entry.command, runInTerminal: entry.runInTerminal })
    }
    return out
  }

  // Entries that name a web app's window, which can claim that app's other
  // windows.
  readonly property var webAppEntries: {
    var values = DesktopEntries.applications.values
    var out = []
    for (var i = 0; i < values.length; i++) {
      var entry = values[i]
      if (String(entry.startupClass || "").indexOf("chrome-") === 0)
        out.push({ id: entry.id, startupClass: entry.startupClass })
    }
    return out
  }

  function entryForAppId(appId) {
    var entry = DesktopEntries.heuristicLookup(appId)
    if (entry) return entry
    var id = DockModel.claimingEntryId(appId, root.terminalEntries) || DockModel.webAppEntryId(appId, root.webAppEntries)
    return id ? DesktopEntries.byId(id) : null
  }

  // A pinned app that is not installed has nothing to launch, so it is left
  // out until it is. Windows are matched to the desktop entry that claims them.
  readonly property var items: {
    var appsRevision = DesktopEntries.applications.values.length
    var pinned = (root.pendingPins || DockModel.pinnedIds(dockConfig, defaultDockConfig)).filter(function(id) {
      return !!DesktopEntries.byId(id)
    })

    var windows = []
    var toplevels = Hyprland.toplevels.values
    for (var i = 0; i < toplevels.length; i++) {
      var toplevel = toplevels[i].wayland
      if (!toplevel || !toplevel.appId) continue
      var workspace = toplevels[i].workspace
      var minimized = !!workspace && DockModel.isMinimizedWorkspace(workspace.name)
      // A dialog belongs to its parent's window and has no place of its own,
      // unless it is minimized: the dock is then the only way back to it.
      if (toplevel.parent && !minimized) continue
      var entry = root.entryForAppId(toplevel.appId)
      windows.push({
        key: entry ? DockModel.standInKey(entry.id, entry.categories, pinned) : toplevel.appId,
        hasEntry: !!entry && !entry.noDisplay,
        workspaceId: workspace ? workspace.id : -1,
        minimized: minimized,
        address: toplevels[i].address,
        toplevel: toplevel
      })
    }

    return DockModel.orderItems(DockModel.buildItems(pinned, windows), root.order)
  }

  readonly property var itemsByKey: {
    var byKey = {}
    for (var i = 0; i < root.items.length; i++) byKey[root.items[i].key] = root.items[i]
    return byKey
  }

  function itemFor(key) {
    return root.itemsByKey[key] || null
  }

  // The dock's slots follow this model rather than the items list itself, so
  // a slot survives a window opening or closing instead of being rebuilt
  // under the pointer, and a reorder moves slots rather than replacing them.
  property alias itemModel: itemModel

  ListModel { id: itemModel }

  onItemsChanged: syncItemModel()

  function shownKeys() {
    return root.items.map(function(item) { return item.key })
  }

  function syncItemModel() {
    var keys = root.items.map(function(item) { return item.key })
    for (var i = 0; i < keys.length; i++) {
      if (i < itemModel.count && itemModel.get(i).key === keys[i]) continue
      var found = -1
      for (var j = i + 1; j < itemModel.count; j++) {
        if (itemModel.get(j).key === keys[i]) { found = j; break }
      }
      if (found >= 0) itemModel.move(found, i, 1)
      else itemModel.insert(i, { key: keys[i] })
    }
    if (itemModel.count > keys.length) itemModel.remove(keys.length, itemModel.count - keys.length)
    root.settleLaunches()
  }

  // Minimized windows also get slots of their own, after a separator, one
  // per window — the macOS dock's right-hand section. The app's own slot
  // keeps counting them among its windows, so its running mark and its
  // click behavior (bring forward, minimized first when nothing on this
  // workspace is focused) stay as they were. Wid is the slot's identity
  // in the model below: the window address, or a per-app ordinal for a
  // window that somehow has none.
  readonly property var minimizedItems: {
    var out = []
    for (var i = 0; i < root.items.length; i++) {
      var item = root.items[i]
      var ordinal = 0
      for (var j = 0; j < item.windows.length; j++) {
        var win = item.windows[j]
        if (!win.minimized) continue
        var address = String(win.address || "")
        out.push({ key: item.key, address: address, wid: address || item.key + "#" + ordinal })
        ordinal++
      }
    }
    return out
  }

  property alias minimizedModel: minimizedModel

  ListModel { id: minimizedModel }

  onMinimizedItemsChanged: syncMinimizedModel()

  function syncMinimizedModel() {
    var entries = root.minimizedItems
    for (var i = 0; i < entries.length; i++) {
      if (i < minimizedModel.count && minimizedModel.get(i).wid === entries[i].wid) continue
      var found = -1
      for (var j = i + 1; j < minimizedModel.count; j++) {
        if (minimizedModel.get(j).wid === entries[i].wid) { found = j; break }
      }
      if (found >= 0) minimizedModel.move(found, i, 1)
      else minimizedModel.insert(i, { key: entries[i].key, address: entries[i].address, wid: entries[i].wid })
    }
    if (minimizedModel.count > entries.length) minimizedModel.remove(entries.length, minimizedModel.count - entries.length)
  }

  // An app launched from the dock pulses its dot until a new window of it
  // shows up, a bar panel opens, or ten seconds pass.
  property var launches: ({})
  readonly property int launchTimeout: 10000

  function isLaunching(key) {
    return root.launches[key] !== undefined
  }

  function settleLaunches() {
    var next = {}
    var changed = false
    var now = Date.now()
    for (var key in root.launches) {
      var launch = root.launches[key]
      var item = root.itemsByKey[key]
      var windows = item ? item.windows.length : 0
      if (windows > launch.windows || now - launch.at > root.launchTimeout) changed = true
      else next[key] = launch
    }
    if (changed) root.launches = next
  }

  Timer {
    interval: 1000
    repeat: true
    running: Object.keys(root.launches).length > 0
    onTriggered: root.settleLaunches()
  }

  Connections {
    target: root.shell ? root.shell.bar : null
    ignoreUnknownSignals: true
    function onActivePopoutChanged() {
      if (root.shell.bar.activePopout && Object.keys(root.launches).length > 0) root.launches = ({})
    }
  }

  function entryFor(item) {
    return item ? DesktopEntries.byId(item.key) : null
  }

  // The name a dock icon's tooltip shows: its app's name, or for a window no
  // desktop entry claims (a minimized one waiting in the dock) its title,
  // else the id the window calls itself by.
  function nameFor(item) {
    if (!item) return ""
    var entry = entryFor(item)
    if (entry) return root.appLibrary ? root.appLibrary.entryName(entry) : String(entry.name || entry.id || item.key)
    var toplevel = item.windows && item.windows.length > 0 ? item.windows[0].toplevel : null
    var title = toplevel ? String(toplevel.title || "") : ""
    return title || String(item.key || "")
  }

  function iconFor(item) {
    var entry = entryFor(item)
    var candidates = DockModel.iconCandidates(entry ? entry.icon : "", item ? item.key : "")
    if (root.appLibrary) return root.appLibrary.iconSource(candidates)
    for (var i = 0; i < candidates.length; i++) {
      var themed = Quickshell.iconPath(candidates[i], true)
      if (themed.length > 0) return themed
    }
    return Quickshell.iconPath("application-x-executable", true)
  }

  function launch(item) {
    var entry = entryFor(item)
    if (!entry) return
    var next = Object.assign({}, root.launches)
    next[item.key] = { at: Date.now(), windows: item.windows.length }
    root.launches = next
    root.launchEntry(entry)
  }

  function launchEntry(entry) {
    if (entry && root.appLibrary) root.appLibrary.launch(entry.id, entry.name)
  }

  function activate(item) {
    if (!item) return
    var monitor = Hyprland.focusedMonitor
    var workspaceId = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    // The scoped app library a clone gets has no dockClickMode, so per-app
    // click modes fall back to the default picking here.
    var mode = root.appLibrary && root.appLibrary.dockClickMode ? root.appLibrary.dockClickMode(item.key) : ""
    var index = DockModel.pickClickWindow(mode, item.windows.map(function(window) {
      return { workspaceId: window.workspaceId, minimized: window.minimized, activated: window.toplevel.activated }
    }), workspaceId)
    if (index < 0) {
      root.launch(item)
      return
    }
    root.bringForward(item.windows[index])
  }

  property var pendingNoAnimUnsets: []

  function scheduleNoAnimUnset(address) {
    if (pendingNoAnimUnsets.indexOf(address) < 0)
      pendingNoAnimUnsets = pendingNoAnimUnsets.concat([address])
    noAnimUnsetTimer.restart()
  }

  function flushNoAnimUnsets() {
    noAnimUnsetTimer.stop()
    var addresses = pendingNoAnimUnsets
    pendingNoAnimUnsets = []
    for (var i = 0; i < addresses.length; i++)
      Hyprland.dispatch("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"unset\", window = \"address:" + addresses[i] + "\" })")
  }

  // If the dock is disabled or reloaded within 400ms of restoring a minimized
  // window, flush pending resets immediately so no_anim isn't left stuck on.
  Component.onDestruction: flushNoAnimUnsets()

  Timer {
    id: noAnimUnsetTimer
    interval: 400
    repeat: false
    onTriggered: root.flushNoAnimUnsets()
  }

  // A window the dock brings forward lands on top of the others, focused; a
  // minimized one first comes back to the workspace in front of the user.
  function bringForward(window) {
    var address = String(window.address || "").trim()
    if (address && address.indexOf("0x") !== 0) address = "0x" + address
    if (!/^0x[0-9a-f]+$/i.test(address)) {
      window.toplevel.activate()
      return
    }
    var target = "window = \"address:" + address + "\""
    if (window.minimized) {
      var monitor = Hyprland.focusedMonitor
      var workspace = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
      if (!(workspace >= 1)) return
      // A restored window is simply there again, without animating in.
      Hyprland.dispatch("hl.dsp.window.set_prop({ prop = \"no_anim\", value = \"1\", " + target + " })")
      Hyprland.dispatch("hl.dsp.window.move({ workspace = \"" + workspace + "\", " + target + " })")
      scheduleNoAnimUnset(address)
    }
    Hyprland.dispatch("hl.dsp.focus({ " + target + " })")
    Hyprland.dispatch("hl.dsp.window.alter_zorder({ mode = \"top\", " + target + " })")
  }

  function quit(item) {
    if (!item) return
    var windows = item.windows.slice()
    for (var i = 0; i < windows.length; i++) windows[i].toplevel.close()
  }

  function openApps() {
    appGrid.open()
  }

  readonly property var pinnedKeys: root.pendingPins || DockModel.pinnedIds(root.dockConfig, root.defaultDockConfig)

  function isPinned(key) {
    return root.pinnedKeys.indexOf(key) >= 0
  }

  // Moves an app to a slot in the dock's order, pinning it there; the pins are
  // saved in the new order. The index counts the slots once the app has left
  // its own.
  function placeAt(key, index) {
    if (!key) return
    root.order = DockModel.orderWithKeyAt(root.shownKeys(), key, index)
    var pinned = {}
    root.pinnedKeys.forEach(function(other) { pinned[other] = true })
    pinned[key] = true
    root.savePins(DockModel.pinsInOrder(root.order, pinned, root.pinnedKeys))
  }

  // A reorder shows at once; the saved config catches up after.
  function savePins(pins) {
    root.pendingPins = pins
    Util.execDetached("omarchy-dock pinned " + pins.map(function(id) { return Util.shellQuote(id) }).join(" "))
  }

  function moveItem(fromIndex, toIndex) {
    if (fromIndex !== toIndex) root.placeAt(root.shownKeys()[fromIndex], toIndex)
  }

  // An app dropped before the slot at index, counted as the slots stand.
  function pinAt(key, index) {
    var from = root.shownKeys().indexOf(key)
    root.placeAt(key, from >= 0 && from < index ? index - 1 : index)
  }

  // Keeping an app in the dock puts it at the end; taking one out leaves it in
  // its slot while it still runs.
  function setPinned(key, pinned) {
    if (!key) return
    if (pinned) {
      root.placeAt(key, root.shownKeys().length)
    } else {
      root.pendingPins = root.pinnedKeys.filter(function(other) { return other !== key })
      Util.execDetached("omarchy-dock unpin " + Util.shellQuote(key))
    }
  }

  // Each workspace's layout is read once and cached. It only changes through
  // the layout commands, which ask the dock to refresh, or a config reload.
  // A refresh reads every layout again but keeps the old ones until the new
  // ones arrive: a theme switch reloads the config, and clearing them would
  // hide the dock in the middle of the switch.
  property var modes: ({})
  property var readModes: ({})
  property var pendingModes: []
  property int modeGeneration: 0
  property int modeProcWorkspace: -1
  property int modeProcGeneration: 0

  function isFloating(workspaceId) {
    return root.modes[workspaceId] === "floating"
  }

  function readMode(workspaceId) {
    if (!(workspaceId >= 1) || root.readModes[workspaceId]) return
    root.readModes[workspaceId] = true
    root.pendingModes.push(workspaceId)
    root.readNextMode()
  }

  function readNextMode() {
    if (modeProc.running || root.pendingModes.length === 0) return
    root.modeProcWorkspace = root.pendingModes.shift()
    root.modeProcGeneration = root.modeGeneration
    modeProc.command = ["omarchy-hyprland-workspace-layout-current", String(root.modeProcWorkspace)]
    modeProc.running = true
  }

  function refresh() {
    root.readModes = ({})
    root.pendingModes = []
    root.modeGeneration++
    var monitors = Hyprland.monitors.values
    for (var i = 0; i < monitors.length; i++) {
      if (monitors[i].activeWorkspace) root.readMode(monitors[i].activeWorkspace.id)
    }
    // Read the rest ahead of time, so the dock shows or hides the moment the
    // user switches to one.
    var workspaces = Hyprland.workspaces.values
    for (var j = 0; j < workspaces.length; j++) root.readMode(workspaces[j].id)
  }

  Component.onCompleted: {
    refresh()
    syncItemModel()
    syncMinimizedModel()
    localAppLibrary.refreshIcons()
    Util.execDetached("omarchy-dock sync-glass")
  }

  Process {
    id: modeProc
    stdout: StdioCollector {
      onStreamFinished: {
        var mode = text.trim()
        // A read that started before a refresh may predate the change.
        if (root.modeProcGeneration !== root.modeGeneration) return
        // A failed read is tried again the next time it is asked for.
        if (!mode) {
          delete root.readModes[root.modeProcWorkspace]
          return
        }
        var next = Object.assign({}, root.modes)
        next[root.modeProcWorkspace] = mode
        root.modes = next
      }
    }
    // Deferred: the process still reports running while it signals exit.
    onExited: Qt.callLater(root.readNextMode)
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "configreloaded") root.refresh()
      // Hyprland's window and workspace lists do not follow fullscreen on
      // their own.
      else if (name === "fullscreen") {
        Hyprland.refreshWorkspaces()
        Hyprland.refreshToplevels()
      }
    }
  }

  ShellIpc {
    target: "omarchy.dock"

    // The layout commands call this after changing a workspace's mode.
    function refresh(): void { root.refresh() }
    function apps(): void { appGrid.toggle() }
  }

  // An app dragged out of the app grid: the grid holds the pointer and
  // reports where it is, and the dock on that screen shows where it would land.
  function dockOn(screen) {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) {
      if (windows[i].screen === screen) return windows[i]
    }
    return null
  }

  function moveExternalDrag(screen, x, y) {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) {
      if (windows[i].screen === screen) windows[i].moveExternalDrag(x, y)
      else windows[i].endExternalDrag()
    }
  }

  function dropExternalDrag(screen, x, y, key) {
    var target = root.dockOn(screen)
    if (target) target.dropExternalDrag(x, y, key)
    root.endExternalDrag()
  }

  function endExternalDrag() {
    var windows = docks.instances
    for (var i = 0; i < windows.length; i++) windows[i].endExternalDrag()
  }

  Variants {
    id: docks
    model: Quickshell.screens

    delegate: Component {
      DockWindow {
        required property var modelData

        screen: modelData
        dock: root
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      DockMovePreview {
        required property var modelData

        screen: modelData
        showOn: modelData
        dock: root
      }
    }
  }

  AppGrid {
    id: appGrid
    appLibrary: root.appLibrary
    dock: root
  }
}
