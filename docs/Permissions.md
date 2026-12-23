# RightHand permissions

What RightHand can do, and which mechanism each capability uses. This table matches the real entitlements in
`RightHand/RightHand.entitlements` and `RightHandFinder/RightHandFinder.entitlements`.

| Capability | Mechanism | Asked when | Without it |
|---|---|---|---|
| Show commands in Finder's right-click menu and toolbar | Finder Sync extension, turned on by the person in System Settings | Onboarding page 2, General › Finder extension | No menu. The editor says so and links to the setting. |
| Read the menu and hand over requests | App Group `group.com.macloving.righthand` (both targets) | Never asked; part of the signature | — |
| Do the file work (new files, move, copy, links, checksums) anywhere | The host is **not sandboxed** (Developer ID, Hardened Runtime, no exceptions) | Never asked: it only touches what the person right-clicked and chose | — |
| Run the person's scripts and Shortcuts | A child process of the host with the person's shell environment | The first run of each action (and after any change) shows the exact command | The action doesn't run. |
| Start at login | `SMAppService.mainApp` | Onboarding page 3, General (off by default) | The host starts on the first command instead. |
| Start renaming a new file at once | Accessibility (to press Return in Finder) | Only when "Start renaming new files right away" is turned on | The new file is selected; the person presses Return. |
| Show or hide hidden files without restarting Finder | Accessibility (to press Finder's ⌘⇧.) | Same Accessibility grant; never asked for on its own | RightHand changes Finder's setting and, after asking, restarts Finder. |
| Macloving sign-in (membership builds only) | Keychain Sharing group `com.airlystudio.macloving` | Only if the owner makes RightHand a membership app | — |
| Updates | Sparkle through MaclovingKit, network to macloving.app only | Automatic checks once a day | — |

Not used: Full Disk Access, Automation (Apple Events), Screen Recording, Input Monitoring, Files and Folders
prompts, notifications, a privileged helper. The extension reads no files: it sees only the URLs Finder gives it.

## Network

Only Sparkle's update check (and, for membership builds, the Macloving sign-in) through MaclovingKit. No
telemetry, analytics or accounts. Scripts the person writes may use the network; that is their own code.

## Logs

The unified log (subsystem `com.macloving.righthand`) records errors such as "Couldn't write the menu snapshot"
with system error text. It never records file contents, file names, full paths, scripts or their output.
