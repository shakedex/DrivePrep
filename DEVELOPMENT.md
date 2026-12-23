# Developing DrivePrep

For people and agents working on the code. What the app does for its users is in [README.md](README.md). The rules for safety and interface are in [CLAUDE.md](CLAUDE.md): read them first, because this app erases drives.

## Build, test, look

Needs macOS 26 or later and Swift 6. There are no dependencies.

```sh
./test.sh                 # unit tests, with fake disks
./scripts/build-app.sh    # builds dist/DrivePrep.app, does not launch it
open --env DRIVEPREP_DEMO=1 dist/DrivePrep.app    # made-up drives, touches nothing
```

**Always look at the interface in the demo.** Without `DRIVEPREP_DEMO=1` the app works on the drives plugged into this Mac. Agents never start it that way.

The demo has a drive for each awkward case: a USB 2 link, a leftover test file, a blank drive, a second volume that isn't mounted, a drive that refuses to eject, one that isn't mounted, and a protected one. A 100 GB test on the SanDisk shows the slowdown.

## Layout

Two targets. PrepKit does the work, and the app shows it.

| In `Packages/PrepKit/Sources` | |
| --- | --- |
| `Prepper.swift` | Everything done to a drive. The only file that erases. |
| `DriveReader.swift` | Lists external drives with `diskutil`. Reads only. Decides which disks are never touched. |
| `ProtectedDrives.swift` | The protected list, and how one drive is told from another. |
| `SpeedTest.swift` | Writes and reads one file with the cache bypassed. Deletes only `.driveprep-speedtest`. |
| `LinkReader.swift` | Connection speed and serial, from the I/O registry. |
| `DriveWatcher.swift` | Tells when a disk comes, goes, mounts or is renamed. |
| `FolderTree.swift` | Folder paths, and the saved folder file. |
| `VolumeName.swift` | Which names are allowed. |
| `Models.swift` | `Drive`, `Volume`, `Link`, `PrepOptions`, `PrepError`. |
| `CommandRunner.swift` | Runs command-line tools. Tests replace it. |

| In `DrivePrep/Sources` | |
| --- | --- |
| `DriveList.swift` | All drives, the selection, and every action the window can start. |
| `DriveItem.swift` | One drive and what is happening to it. |
| `Backend.swift` | The app's only way to PrepKit: `LiveBackend`, and `DemoBackend` for the demo. |
| `Recipe.swift` | The last choices in the Format sheet, and the folder tree. |
| `MainView.swift` | The window and its toolbar. |
| `DriveTable.swift` | The table and its cells. |
| `FormatSheet.swift` | The Format sheet, with the red button. |
| `DrivePrepApp.swift` | Starts the app, and holds back quitting while a drive is being worked on. |

## What happens when a drive is formatted

1. The red button calls `DriveList.erase`. It stops if the drive is gone, protected or busy, or if the name isn't allowed.
2. `Prepper.prepare` calls `verified`, as every action does. It reads the drive again and refuses if it isn't external, isn't the drive that was picked, is protected, or holds a system volume. The protected list is read from disk each time.
3. `diskutil eraseDisk <format> <name> GPT /dev/diskN`. The erase appears once in the code.
4. It waits for the volume to mount, and checks that it is still the same hardware.
5. Spotlight off: `mdutil -i off -d`, then `.fseventsd/no_log`. No admin rights.
6. Folders.
7. It reads the drive again and compares name, format, Spotlight and folders with the order. No differences means *Ready*. Anything else becomes the warning in Status.

Rename, **Spotlight Off** and **Folders** take the same path without the erase. Several drives are formatted at once, but speed tests run one at a time.

## How a drive is recognised

By serial, and by the UUIDs of its partitions and volumes. Never by name or port. `DriveIdentity.match` answers same, different or unclear:

- A shared UUID means same. So does the same serial with the same size.
- If both drives have serials, or both have UUIDs, and nothing matched, they are different.
- Otherwise the same size is unclear, and an unclear drive counts as protected.

## What the app saves

| Where | What | If it can't be read |
| --- | --- | --- |
| `~/Library/Application Support/DrivePrep/protected-drives.json` | Protected drives | Every drive is locked, and the file is left alone |
| `~/Library/Application Support/DrivePrep/folder-templates.json` | The folder tree | New folders aren't saved, and the file is left alone |
| User defaults, `recipe` | Format, Spotlight and Folders choices | Back to exFAT, Spotlight off, no folders |

## Tests

No test reaches a device. `FakeDisks.swift` stands in for `diskutil` and `mdutil` and records each command, so a test can check exactly what would have run. Files go to a temporary folder.

`EraseCapabilitySweepTests` reads the source and fails if the app target mentions a disk command, or if anything but `Prepper.swift` can erase. **Never weaken it.** If it fails, the code is in the wrong place.

A change to erasing, protecting or recognising drives needs a test that shows it refuses when it should.

## Pictures

`docs/images` is drawn from `art/pictures.html`. The window and the Format sheet there are drawings of the interface, not screenshots, so change them when the interface changes.

```sh
pip install playwright && playwright install chromium
./art/render.py
```

`social.png` is for the repository's social preview, in the GitHub settings. `art/icon-layers` holds the app icon in four layers, for Icon Composer. The icon in the app today comes from `scripts/make-icon.swift`.

## Issues

Open work is in the [milestones](../../milestones), in order. Two labels tell an agent to stop and ask:

- `needs hardware`: has to be tried by a person, on real drives.
- `decision`: the owner decides first.
