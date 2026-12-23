# RightHand design system: native macOS

Owner decision, 21 Nov 2026: RightHand sticks to the native macOS look, following the shared Macloving Mac UI
guide (`macloving-mac-ui.md`, the main-window profile and its inspector, sidebar and form rules). This replaces
the earlier "tool roll" (denim, canvas pockets, DM Sans, custom glyphs), which is kept only in git history.

Code: `RightHand/Design/DesignSystem.swift` (roles: colour, type, metrics, motion) and
`RightHand/Design/Controls.swift` (window material, container, top bar, bar groups and buttons, inspector panel,
row backgrounds, status badges). Views use these, never colour or size literals.

## The window

```
+------------------------------------------------------+
| o o o  translucent window material                   |
|         +------------------------------------------+ |
| Menu    | Title            [group] [group] [action]| |
| Actions |                                          | |
| Places  |  opaque rounded container                | |
| General |  (list, inspector, or a grouped form)    | |
|         |                                          | |
| status  +------------------------------------------+ |
+------------------------------------------------------+
```

| Element | Value |
|---|---|
| Window | Titled, hidden transparent title bar, full-size content, no toolbar. Moves from its top strip; never `isMovableByWindowBackground` (it would steal drags from the list) |
| Frame | `NSVisualEffectView`, `.sidebar` material, `.behindWindow`, follows the window's active state |
| Sidebar | 228 pt, fixed, always visible (no toggle, no Show/Hide Sidebar command). Content starts 46 pt from the top, 12 pt side insets |
| Sidebar rows | 28 pt tall, 8 pt corners, 14 pt symbol in an 18 pt column, 8 pt gap, 13 pt label (semibold when selected), counts 11 pt semibold. Selected row: regular glass |
| Sidebar footer | Pinned: the Finder extension status card (glass), the settings-file notice and the membership banner when they apply |
| Container | `controlBackgroundColor`, 12 pt continuous corners, 12 pt margin top/right/bottom, shadow black 2 %, radius 5, y 1 |
| Top bar | First thing in each screen: 14 pt top and sides, 10 pt bottom. Title (13 pt semibold) over a subtitle (11 pt). Controls 36 pt capsules, 10 pt apart, in one `GlassEffectContainer` |
| Bar groups | Related icon buttons share one `.regular.interactive()` glass capsule; every icon button has a tooltip and an accessibility label |
| Main action | At most one per screen, `.glassProminent` capsule: New Action on Actions. Menu, Places and General have none |
| Inspector | Menu screen only. One inset, flat, rounded panel: `quaternaryLabelColor` at 60 %, 18 pt corners, 300 pt wide, 12 pt gutter and 12 pt right/bottom clearance. No glass, border or shadow. Its content scrolls inside it |
| Content lists | 30 pt rows, 8 pt rounded selection: `selectedContentBackgroundColor` when the window is key, `unemphasizedSelectedContentBackgroundColor` when not; light hover fill. No row separators, so nothing cuts the rounded highlight |
| Forms | Places, General and the action editor are native grouped `Form`s (hidden scroll background so the container shows), up to 760 pt wide, leading-aligned |

Other windows keep the system's own look: alerts, open panels, the About window (MaclovingAbout) and onboarding
(MaclovingOnboarding, `.native` style).

## Type

The system font in four sizes only, scaled by the person's text size choice (View › Larger Text):

| Size | Role | Use |
|---|---|---|
| 11 pt | `subheadline` | Secondary text, captions, section headings (semibold) |
| 13 pt | `body`, `headline` (semibold) | Almost everything |
| 15 pt | `title3` | Inspector title, empty-state titles |
| 22 pt | `title` | Reserved |

Scripts in custom actions are the person's content and use the system monospaced font.

## Colour

System colours only, so Dark Mode, Increase Contrast and the accent colour follow System Settings. Nothing is
tinted. The app icon's own colours stay in the icon.

| Role | Colour |
|---|---|
| Container | `controlBackgroundColor` |
| Hairlines | `separatorColor` |
| Text | `labelColor`, `secondaryLabelColor`, `tertiaryLabelColor` |
| Hover fills, inspector | `quaternaryLabelColor` |
| Selection, progress, accents | `controlAccentColor` / `selectedContentBackgroundColor` |
| Status | `systemGreen` (on), `systemRed` (off, problems), `systemOrange` (waiting); always with a word, never colour alone |

## Icons

SF Symbols everywhere, including Finder's menu: `GlyphName.symbolName` in `RightHandCore` maps each stored icon
name (the raw values in settings never change) to a symbol. A core test checks every symbol exists. Apps in
Open In show their own app icons, which are content.

## Words

Plain terms: an item in the menu, a submenu, a divider, items not in the menu. The editing commands live in the
Item menu (Move Up/Down ⌥⌘↑/↓, Show in Menu or Hide from Menu ⇧⌘H, Put in New Submenu ⌘G, Empty Submenu ⇧⌘G,
Remove ⌘⌫) and in each row's context menu.

## Feedback outside the window

The note and progress strip at the bottom of the screen ("Moved 3 items to Archive", progress with Cancel) is a
small floating glass capsule with a native progress bar and a Cancel button.

## Checking it

`./script/screenshots.sh` renders every screen off screen in light and dark. Off-screen rendering doesn't capture
Liquid Glass or the behind-window material, so glass controls and the translucent frame have to be checked on
screen; `--onboarding` also renders the onboarding pages, which brings RightHand to the front for a few seconds.
