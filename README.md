# normal-dock

A clone of Omarchy's stock dock (`omarchy.dock`) with hover tooltips, plus
the repairs a third-party clone needs to behave like the original.

The stock dock shows app icons with no labels. This version adds a macOS-style
tooltip naming the hovered app, running-indicator dots, and a separator with
a minimized-windows section, and otherwise keeps stock behavior: pinned
apps in pin order, running-but-unpinned apps appended, one icon per app,
click to launch or bring a window forward, drag to reorder or move the dock
to another edge, right-click menus, and the all-apps grid.

## Why a clone, and why it needs repairs

Omarchy's shell plugins are QML services running in one long-lived
Quickshell process. Customizing a built-in means cloning it into
`~/.config/omarchy/plugins/<username>.<name>/` (`omarchy plugin clone
omarchy.dock`); editing `/usr/share/omarchy/` is never the way.

The catch: a clone is a *third-party* plugin, so the host hands it a scoped
shell API (`PluginShellApi`) instead of the full shell. That API carries no
`shellConfig` and grants an `appLibrary` only to `menu`-kind plugins. The
stock dock code assumes first-party access, so an unmodified clone silently
degrades:

- `shell.shellConfig.dock` is undefined → the pinned-apps list is empty, and
  position/visibility/background fall back to their defaults. (Invisible if
  your settings happen to equal the defaults — ours did.)
- `shell.appLibrary` is null → the all-apps grid is empty and
  click-to-launch does nothing (activating already-running windows still
  works, since that path needs no library).

This repo is the stock dock with those three breaks repaired, plus tooltips:

1. **Self-read config.** The clone reads the `dock` section of
   `~/.config/omarchy/shell.json` (and the packaged defaults in
   `$OMARCHY_PATH/config/omarchy/shell.json` that it falls back to) with
   watching `FileView`s, so pins and settings set by `omarchy dock ...` or
   the dock's own menus apply live, no restart needed.
2. **Local app library shim.** Search/ranking reuse a bundled copy of
   Omarchy's `AppSearch.js`; icons use the themed lookup; launches follow
   `AppLibrary` exactly (terminal apps through `omarchy-launch-tui`, the
   rest through `uwsm-app gtk-launch`); removal goes through
   `omarchy-remove-launcher-entry`. Used only when the host grants no
   app library.
3. **Capability guards.** `dockClickMode`, `refreshVersions`, and `version`
   don't exist on the scoped proxy/shim, so call sites check before calling.

Known deviations from stock, all consequences of the scoped API:

- Per-app `X-Omarchy-Dock-Click` modes ("new window" / "current workspace
  only") fall back to the default window picking.
- The app grid's version subtitle stays empty (no version scan).
- User-hidden desktop entries are not filtered out of the app grid.
- Icon choice uses the plain themed lookup, not Omarchy's app-icon index,
  so ambiguous icon names may resolve differently.
- Launches skip the shell's launch-feedback OSD, and grid uninstalls are
  fire-and-forget (the grid still refreshes when the entry disappears).

## Tooltips

- Shown on hover after 400 ms; once one has been up (or was up within
  400 ms), sliding straight to the next icon shows its label immediately —
  the same warm-up behavior as bar tooltips.
- Styled with the bar tooltip's theme colors (`Commons.Color.tooltip.*`)
  in a `BorderSurface` pill, standing inward of the hovered slot on all
  four dock positions, clamped on screen. Uses the room the dock window
  already reserves for its menus.
- The label is the app's desktop-entry name. For a window no entry claims
  (e.g. a minimized one waiting in the dock) it falls back to the window
  title, then the app id. All label text is `Text.PlainText`.
- Hidden while a menu is open, while dragging/reordering, while the dock
  itself is being dragged to another edge, and while the button is held.
- The apps-grid button's tooltip is the existing `dock.searchApps`
  (“Search apps…”) string, so it follows the system language.

## Running indicators and minimized windows

- A dot sits at the screen-edge side of an app's icon while any of its
  windows exist — minimized ones included — on all four dock positions.
- Minimized windows also get their own slots after a thin separator bar,
  one slot per window, like the macOS dock's right-hand section. The
  separator and section appear only while something is minimized. Clicking
  a minimized slot brings just that window back (to the workspace in
  front of you, focused); its tooltip names the window when it has a
  title. The app's own slot is unchanged: it still counts the minimized
  window for its dot and its bring-forward picking.
- Minimized slots are not draggable and don't take part in reorder or
  insert-position math, which counts app slots only.

## Install

The live copy of this plugin is expected at
`~/.config/omarchy/plugins/normal.dock/`. To install from this repo:

```bash
git clone <this-repo> ~/.config/omarchy/plugins/normal.dock
omarchy plugin enable normal.dock
omarchy restart shell
```

Enabling it replaces the built-in dock (the registry disables the
`clonedFrom` source). A shell restart is recommended after install or after
editing the plugin: hot-reload did not reliably recreate the service during
development.

To uninstall and restore the stock dock:

```bash
omarchy plugin remove normal.dock
omarchy restart shell
```

## Publishing as a community plugin

The repo root *is* the plugin folder, so once hosted it installs with:

```bash
omarchy plugin add https://github.com/<user>/<repo>.git --enable
```

Before publishing: validate with `omarchy plugin validate .`, and keep
`DockModel.js`/`AppSearch.js` in sync with Omarchy's copies under
`/usr/share/omarchy/shell/` when updating the stock dock code here.
Docs: the upstream fix worth requesting is exposing the `dock` config
section (and the app library) to clones of `omarchy.dock` in the scoped
shell API — host capabilities are already stamped from the source plugin,
but the API surface never uses them for this.

## Layout

| File | Purpose |
|---|---|
| `Dock.qml` | Service root: items model, config reading, local app library |
| `DockWindow.qml` | Per-screen surface, slots, menus, tooltips, running dots, minimized section |
| `DockModel.js` | Stock dock model logic (unchanged) |
| `DockMovePreview.qml` | Edge outline while dragging the dock |
| `AppGrid.qml` | All-apps grid (stock, plus proxy guards) |
| `AppSearch.js` | Search/ranking for the grid (copy of Omarchy's) |
| `manifest.json` | Plugin manifest (`normal.dock`, cloned from `omarchy.dock`) |
