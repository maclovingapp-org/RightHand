# Working on RightHand

## Requirements

macOS 26 or later on Apple silicon. Free and open source.

## Getting started

1. Open RightHand. The welcome window explains the two things to set up.
2. Turn on the Finder extension: System Settings › General › Login Items & Extensions › File Providers, switch
   on RightHand (the onboarding button and General › Open System Settings open that sheet).
3. Optionally let RightHand open at login, so the first command of the day is instant.
4. Right-click a file, a folder or the empty space in a Finder window.

To add the toolbar button: Control-click Finder's toolbar, choose Customize Toolbar, drag RightHand in.

## Architecture

```
Finder ──menu(for:)──▶ RightHandFinder.appex (sandboxed Finder Sync extension)
                         │  builds the menu from the in-memory snapshot (no I/O while Finder waits)
                         │  Copy Path: writes the clipboard itself
                         ▼  anything else: writes Requests/<id>.json, opens righthand://perform?id=<id>
App Group container YOURTEAMID.com.macloving.righthand
   Menu/menu-snapshot.json  ◀── written by the host whenever settings, templates or apps change
   Requests/<id>.json       ──▶ read and removed by the host
                         ▼
RightHand.app (host, background agent, not sandboxed)
   Performer: new files, move/copy with conflict questions, cut/paste, links, checksums, Open In, scripts
   Editor window (AppKit window, SwiftUI content), native macOS look
```

- `Packages/RightHandCore`: the domain logic with no interface code, unit tested with Swift Testing: the menu
  model and editing (`MenuLayout`), menu resolution for a selection (`MenuResolver`), Copy Path formats, the
  request queue, settings and snapshot storage (atomic, versioned, damaged files set aside, newer formats
  refused), file operations (never overwrite, never delete), checksums, the script runner (login shell
  environment, timeout, cancellation, captured output). `RightHandGlyphs` draws the glyphs for both targets.
- `RightHandFinder`: the extension. It watches the root of every mounted volume, rebuilds its directory list when
  volumes mount or unmount, and reloads the snapshot only when the host rewrites it.
- `RightHand`: the host. `AppModel` (settings, undo, snapshot publishing, templates folder watcher, system
  status), `Performer` (requests), `FinderBridge` (select and rename, hidden files), `Feedback` (a quiet strip
  at the bottom of the screen with notes and cancellable progress), the editor views, onboarding, and
  Debug-only automation and fixtures.

The host runs as an agent (no Dock icon). Opening RightHand shows the editor and a Dock icon; closing the editor
returns it to the background. Opening a `righthand://` link (the extension does this) starts it if needed.

## Permissions

See `docs/Permissions.md`. In short: the Finder extension must be turned on by you; Accessibility is optional and
asked only if you turn on "Start renaming new files right away" (it also makes Show or Hide Hidden Files work
without restarting Finder); open at login is opt-in. No Full Disk Access, no Automation, no network except
updates.

## Data

| What | Where |
|---|---|
| Settings (menu layout, actions, apps, folders) | `~/Library/Application Support/RightHand/Settings.json` (versioned JSON, atomic writes) |
| Templates | `~/Library/Application Support/RightHand/Templates/` (or a folder you choose) |
| Menu snapshot for the extension, waiting requests | `~/Library/Group Containers/YOURTEAMID.com.macloving.righthand/` |
| Text size, onboarding shown, beta updates | RightHand's user defaults |

A damaged settings file is kept as `Settings (damaged <date>).json` and RightHand starts with the standard menu,
saying so. A settings file from a newer RightHand is left untouched and the editor is read-only until you update.

## Troubleshooting

- **No RightHand items in Finder's menu.** Check General › Finder extension says On. Not in iCloud Drive or
  synced folders (see above). If Finder was open during an update, quit and reopen Finder.
- **A command does nothing.** RightHand starts on the first command; give it a second. If the menu shows only
  "RightHand Settings…", the host hasn't written its snapshot yet: open RightHand once.
- **A custom action fails.** RightHand shows its output. Scripts run with your login shell and its settings, in
  the folder you right-clicked, and stop after their time limit.
- **Hidden files need a Finder restart.** Allow RightHand in Accessibility (General) to switch without one.

## Development

Licences: `LICENSES.md`.
