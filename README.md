<p align="center">
  <a href="https://macloving.app/apps/righthand"><img src="docs/icon.png" width="128" height="128" alt="RightHand app icon"></a>
</p>

<h1 align="center">RightHand for Mac</h1>

<p align="center"><strong>Adds the commands Finder's right-click menu is missing, and lets you arrange them.</strong></p>

<p align="center">
  <img alt="macOS: 26+" src="https://img.shields.io/badge/macOS-26%2B-1f6feb">
  <img alt="Mac: Apple silicon" src="https://img.shields.io/badge/Mac-Apple%20silicon-444">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/License-GPL--3.0-2ea043">
  <img alt="Price: Free" src="https://img.shields.io/badge/Price-Free-8957e5">
</p>

<p align="center">
  <a href="https://macloving.app/download/righthand"><strong>Download</strong></a> ·
  <a href="https://macloving.app/apps/righthand">Website</a> ·
  <a href="#features">Features</a> ·
  <a href="#questions">Questions</a> ·
  <a href="https://macloving.app/support">Support</a>
</p>

New File from templates, Copy Path, Open In, Move To, Cut and Paste, checksums and your own scripts, right in Finder's right-click menu.

<!-- screenshot: docs/screenshot-light.png and docs/screenshot-dark.png go here once they exist -->

## What it does

RightHand puts the file commands you reach for every day into Finder's right-click menu. Make a new file from a template, copy a path in the form you need, open a folder in Terminal or your code editor, or move a selection to a favourite folder, all without leaving the Finder window you are in.

You decide what the menu holds. The editor lays your commands out as a tool roll: drag them to reorder, group them into submenus, hide the ones you never use, and choose whether each shows for files, folders or the empty space in a window. A live preview shows the exact menu Finder will draw.

RightHand never replaces or deletes a file. When a name is taken, you choose to keep both or skip. Your own scripts and Shortcuts show their exact command before they run the first time.

Use it to:

- Create a new text, Markdown or template file in the folder you are looking at
- Copy a file's path for Terminal, a document or a chat in one click
- Open any folder in Terminal or your code editor from Finder
- Move or copy files to the folders you use most without dragging
- Run your own scripts and Shortcuts on the files you select

## Features

- **New File from templates:** Make a text file, a Markdown file or a copy of any file you put in the Templates folder. The new file is selected and ready to rename.
- **Copy Path in five forms:** Copy the plain path, the path with ~, a file URL, a path quoted for Terminal, or just the name.
- **Open In:** Open the folder you clicked, or the folder holding the file, in Terminal, Xcode or any app you add.
- **Move To and Copy To:** Send items to favourite folders, recent folders or any folder you pick. A file with the same name is never replaced: you choose to keep both or skip.
- **Cut and Paste Here:** Cut files in one window and paste them into another to move them, like you would with text.
- **More file tools:** New Folder with Selection, Make Symbolic Link, Copy SHA-256 and Show or Hide Hidden Files.
- **Your own actions:** Add a shell script or a Shortcut that receives the selected paths, give it a name and an icon, and limit it to files, folders or kinds such as images.
- **A menu you arrange:** Drag commands to reorder them, group them into submenus or hide them, and see a live preview of the menu Finder will show.
- **Finder toolbar button:** Add RightHand to Finder's toolbar to reach the same menu with one click.

## Install

1. [Download RightHand](https://macloving.app/download/righthand) from macloving.app.
2. Open the disk image and drag RightHand to Applications.
3. Open it. RightHand checks macloving.app for updates and installs them when you agree.

The download is signed and notarized by Apple. It's free, with no Macloving account.

## Requirements

- macOS 26 or later
- A Mac with Apple silicon
- Turn on RightHand's Finder extension in System Settings › General › Login Items & Extensions › File Providers. The welcome window opens that setting for you.
- Finder does not show extension menus in iCloud Drive or in folders kept in sync by cloud storage apps, so RightHand's commands do not appear there.

### Permissions

| Permission | Why |
| --- | --- |
| Finder extension | You turn it on in System Settings during the welcome steps. Without it Finder cannot show RightHand's commands. |
| Accessibility (optional) | Asked only if you turn on "Start renaming new files right away". It also lets Show or Hide Hidden Files switch without restarting Finder. |
| Open at login (optional) | Off by default. Turn it on so the first command of the day responds at once. |

## Privacy

- **Network:** Only to check macloving.app for updates, once a day. Scripts you write yourself may use the network.
- **Your data:** Your menu, actions and templates stay on your Mac. No analytics, no tracking, no account. Logs never record file names, paths, file contents or script output.

Read the full [privacy policy](https://macloving.app/privacy).

## Questions

### Why don't RightHand's commands show up in Finder?

Check that the Finder extension is on in RightHand › General. Finder also hides extension menus in iCloud Drive and in folders synced by cloud storage apps.

### Can RightHand overwrite or delete my files?

No. When a file with the same name already exists, RightHand asks whether to keep both or skip. Nothing is replaced or deleted.

### Does RightHand need Full Disk Access?

No. It works only on the items you right-click and the folders you choose. Accessibility is optional and only used to start renaming new files and switch hidden files without restarting Finder.

## Build from source

You need Xcode 27 or later.

```bash
git clone https://github.com/maclovingapp-org/RightHand.git
cd RightHand
open RightHand.xcodeproj
```

Pick the **RightHand** scheme, choose your own team under Signing & Capabilities, and press Run.

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how the code is laid out and tested.

## Help and contributing

- Found a bug or have an idea? [Open an issue](https://github.com/maclovingapp-org/RightHand/issues).
- Want to send a change? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Found a security problem? Please report it privately. [SECURITY.md](SECURITY.md) explains how.

## More free Mac apps from Macloving

- [ArchiveKit](https://macloving.app/apps/archivekit): A focused archive studio for the Mac.
- [DietPDF](https://macloving.app/apps/dietpdf): Make PDFs smaller without losing what matters.
- [Maestro PDF](https://github.com/maclovingapp-org/maestropdf): Read, edit and sign PDFs, all on your Mac.
- [Mountwell](https://github.com/maclovingapp-org/Mountwell): Put S3 buckets, SFTP servers and WebDAV shares in Finder's sidebar and work with them like a drive.

See [all apps](https://macloving.app/apps).

## License

RightHand is released under the [GPL-3.0 license](LICENSE). Third-party parts keep their own licenses.

The Macloving and RightHand names, logos and icons are not covered by that license. Please use your own if you publish a changed version.

© 2026 Macloving, a Space Cherries LLC product.
