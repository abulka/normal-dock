# Normal Dock

![The dock with a Calculator tooltip showing, and running-indicator dots](preview-after.png)

Omarchy's stock dock, with the labels macOS users expect: hover an icon and
its app is named, a dot marks every running app, and minimized windows wait
past a separator where you can see them — all without changing the dock's
look or behavior in any other way.

## Why

The stock dock is a row of unlabeled icons. Which one is the calculator?
Which app is already running? Where did that minimized window go? You learn
the answers by memory and by clicking. macOS solved this decades ago with
three small things — a tooltip naming the hovered app, a dot under running
apps, and minimized windows parked past a divider — and this plugin brings
exactly those three to Omarchy's dock, in Omarchy's own theme colors.

## Before / after

Stock dock — icons only, no names, no running marks:

![Stock dock: a bare row of icons](preview-before.png)

Normal Dock — same dock, same theme, labeled and self-describing:

![Normal Dock: Calculator tooltip and running dots](preview-after.png)

## Features

- **Named on hover.** Rest the pointer on any icon for a moment and a pill
  in the bar tooltip's theme colors names the app, standing inward of the
  dock on any edge. Slide straight to the next icon and its name appears
  instantly, like bar tooltips — no waiting on every icon.
- **Running dots.** A dot at the screen-edge side of an icon while any of
  its windows exist, minimized ones included, so pinned-and-running reads
  at a glance.
- **Minimized section.** Minimized windows also get their own slots after
  a thin separator, one per window. Click one to bring just that window
  back; its tooltip names the window itself. The section appears only
  while something is minimized.
- **Still the stock dock.** Pinned apps in your order, running apps after
  them, click to launch or bring forward (cycling through windows),
  middle-click for a new window, drag to reorder, drag the apps button to
  move the dock to another edge, right-click menus, the all-apps grid, and
  every `omarchy dock` command work as before — settings still live in the
  `dock` section of `shell.json` and apply live.
- **At home in Omarchy.** Theme colors, fonts, and language follow the
  system, the same as the bar. No new settings to learn.
- **Knows when upstream moves.** If Omarchy updates its built-in dock,
  Normal Dock notices once and sends a single notification pointing you
  at this repo's issues to request a re-sync — never more than once per
  upstream change.

## Requirements

- Omarchy 4.6.1 (tested) on Hyprland, with the Quickshell-based shell

## Install

```bash
omarchy plugin add https://github.com/abulka/normal-dock --enable
```

Or by hand (clone, don't copy, so updates work):

```bash
git clone https://github.com/abulka/normal-dock.git ~/.config/omarchy/plugins/normal.dock
omarchy plugin enable normal.dock
omarchy restart shell
```

Enabling it replaces the built-in dock (the registry disables the
`clonedFrom` source). Restart the shell after installing — see
[Development](#development) for why.

## Update

Plugins do not update themselves. Omarchy clones this repo at whatever commit
was on `main` when you installed it and leaves it there, so fixes pushed
later — like the icon-resolution fix — reach you only when you ask for them:

```bash
omarchy plugin update normal.dock
omarchy restart shell
```

`omarchy plugin update` fetches the latest `main` commit, shows you the diff,
and fast-forwards the clone with your confirmation. It refuses to overwrite
local edits, and rolls back an update that fails `omarchy plugin validate`.
Run it without an id to update every git-managed plugin. Restart the shell
afterwards so Quickshell drops its cached QML — see [Development](#development).

If you copied files into `~/.config/omarchy/plugins/normal.dock` by hand
instead of cloning, there is no git checkout to update: remove that folder and
install again with the git command above.

## Configure

There is nothing new to configure. Pins, position, visibility, and
background are the stock `dock` settings:

```bash
omarchy dock pin <desktop-id>
omarchy dock unpin <desktop-id>
omarchy dock position [top|bottom|left|right]
omarchy dock visibility [always|first-app|hidden|off]
omarchy dock background [auto|glassy|none]
```

Right-clicking an icon (or the apps button) in the dock offers the same.

## Uninstall

```bash
omarchy plugin remove normal.dock
omarchy restart shell
```

Removing the clone restores the built-in dock automatically.

## Development

```bash
omarchy plugin validate ~/.config/omarchy/plugins/normal.dock
omarchy restart shell   # after edits: Quickshell serves plugin QML from a
                        # disk cache and a running service may keep its old
                        # instance, so saves can look like they had no
                        # effect until the shell restarts
```

This repo is the source of truth; the live copy is
`~/.config/omarchy/plugins/normal.dock/`. When Omarchy updates its dock,
`scripts/check-upstream.sh` reports whether the copies this plugin keeps
identical to upstream (`DockModel.js`, `AppSearch.js`) have drifted.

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

## License

MIT — see [LICENSE](LICENSE). Based on Omarchy's stock dock.

---

## Appendix: why a clone of the stock dock needs repairs (historical)

Normal Dock began as `omarchy plugin clone omarchy.dock` to add tooltips —
you can't edit the packaged dock in `/usr/share/omarchy/`. The clone then
lost its pinned apps, its app grid, and click-to-launch, all silently.

Cause: a clone is third-party, so the host gives it a scoped shell API
instead of the full shell. That API carries no `shellConfig` (the dock reads
its pins and settings from there) and grants an `appLibrary` only to
`menu`-kind plugins — a kind validation rejects without a menu entry point.
With both missing, the stock dock code fell back to defaults: empty pins,
an empty grid, and launches that went nowhere, invisible only because the
user's settings happened to match the defaults.

Repairs, now general features of this plugin:

- The clone reads the `dock` section of `~/.config/omarchy/shell.json` and
  the packaged defaults itself, via watching `FileView`s.
- A local app-library shim covers search (bundled `AppSearch.js`), icons
  (resolved by file through a local icon index mirroring `AppLibrary`'s,
  falling back to Qt's themed lookup), and launches (terminal apps via
  `omarchy-launch-tui`, the rest via `uwsm-app gtk-launch`, exactly as
  `AppLibrary` does).
- Call sites guard the few library methods the scoped surface lacks
  (`dockClickMode`, `refreshVersions`, `version`).

Upstream drift is detected at startup by hashing the packaged
`DockModel.js` and comparing it with the fork-time hash embedded in
`Dock.qml`. A mismatch sends one notification (asking users to raise an
issue at github.com/abulka/normal-dock so the fork can be re-synced and
the features re-applied) and records a marker in
`~/.local/state/omarchy/` keyed by the new hash, so it never repeats for
the same upstream change. The maintainer-side equivalent is
`scripts/check-upstream.sh`.

### Icon resolution and the red B (Activity Monitor)

Omarchy links its themed app icons into the user's hicolor directory. For
Activity Monitor, `~/.local/share/icons/hicolor/scalable/apps/btop.svg`
points at the themed
`~/.local/state/omarchy/current/icons/btop.svg` (the blue dashboard icon),
while packages such as `btop` ship their own
`/usr/share/icons/hicolor/48x48/apps/btop.png` — the red "B". The stock dock
and menu resolve `Icon=btop` through `AppLibrary.iconIndex`, which scans the
user's icon directories first and prefers SVG, so the themed icon wins.

A cloned dock gets no host `appLibrary`, and its local shim originally used
`Quickshell.iconPath` / `QIcon::fromTheme`. With `qtengine`'s platform theme
that goes through KDE's `KIconLoader`, which tries `.png` before `.svg`
across the whole theme. The packaged `btop.png` therefore won, and both
Activity Monitor and `btop++` (whose desktop entry also sets `Icon=btop`)
showed the red B in the dock and the all-apps grid.

The fix gives `localAppLibrary` its own icon index matching `AppLibrary`:
scan the XDG icon directories, prefer the user's SVG over a packaged PNG of
the same name, and append the `icons.revision` cache-busting query so theme
switches redraw existing icon files in place. This also restores other
themed icons that had been shadowed by packaged PNGs. Note that editing
`Dock.qml` can leave the running dock service on its old instance even
though the shell logs `Local plugin changed`; run `omarchy restart shell`
to load the change and verify it on screen.

Remaining deviations from stock, all from the scoped API: per-app
`X-Omarchy-Dock-Click` modes fall back to default picking, the grid's
version subtitle stays empty, and user-hidden entries aren't filtered from
the grid. The clean upstream fix would be exposing the `dock` config section
(and the app library) to clones of `omarchy.dock` — host capabilities are
already stamped from the source plugin, but the scoped API never surfaces
them for this.
