# DrivePrep development

How DrivePrep is built. The safety and interface rules are in [CLAUDE.md](CLAUDE.md), and they come first.

## Commands

Requires macOS 26+, Apple silicon and Xcode. The only third-party package is Sparkle, for updates, at an exact version.

| Command | Result |
| --- | --- |
| `./test.sh` | Runs `swift test`. Fake disks only |
| `./scripts/build-app.sh` | Release build to `dist/DrivePrep.app`, version 0.0.0, signed ad hoc. Does not launch it |
| `./scripts/release.sh` | Rehearses a release: signed, notarized disk image and update feed in `dist/release` |
| `./scripts/release.sh --publish` | The same, then creates the GitHub release |
| `./scripts/test-update.sh` | A demo copy updates itself from a feed on this Mac, and refuses a changed feed |
| `open --env DRIVEPREP_DEMO=1 dist/DrivePrep.app` | Launches with `DemoBackend`. Touches no drive, saves no settings |
| `./art/render.py` | Redraws the images in `docs/images` that are not screenshots |

During development, launch the app only with `DRIVEPREP_DEMO=1`, and never run `diskutil` or `mdutil` against a real drive.

## Targets

`Package.swift` defines two targets and their tests.

- **PrepKit** (`Packages/PrepKit/Sources`): all disk access. No UI.
- **DrivePrep** (`DrivePrep/Sources`): SwiftUI app. Reaches PrepKit's actions only through the `Backend` protocol.

| PrepKit file | Contents |
| --- | --- |
| `Prepper.swift` | `prepare`, `speedTest`, `removeLeftover`, `mount`, `eject`. The only file allowed to erase. `Gate` serialises speed tests |
| `DriveReader.swift` | `drives()` and `drive(id)`: parse `diskutil list/info -plist` into `Drive`. `refusal(info:)` rejects internal, virtual, disk-image and zero-size disks. `isDenied` opens a volume's top folder: on `EPERM` or `EACCES` the file log and leftover file stay unknown |
| `ProtectedDrives.swift` | `DriveIdentity.match`, `ProtectedDrive.covers`, load and save of the protected list |
| `SpeedTest.swift` | Sequential write, then read, of `.driveprep-speedtest` with `F_NOCACHE`. Finds and deletes a leftover file by that exact name |
| `LinkReader.swift` | USB link speed, Thunderbolt and serial from IOKit |
| `DriveWatcher.swift` | DiskArbitration callbacks for appeared, disappeared and changed disks. Copied files cause none, so `DriveList.lookIfFilesMoved` compares the free space every 3 seconds |
| `FolderTree.swift` | Indented text to folder paths, folder creation, `TemplateStore` |
| `VolumeName.swift` | Name validation per format |
| `Models.swift` | `Drive`, `Volume`, `Link`, `DiskFormat`, `PrepOptions`, `PrepStep`, `SpeedResult`, `PrepError` |
| `CommandRunner.swift` | `Process` wrapper behind a protocol. Logs every command, and failed ones with their full output: `log show --last 1h --info --predicate 'subsystem == "com.shakedex.DrivePrep"'`. Tests inject `FakeDisks` |

| App file | Contents |
| --- | --- |
| `DriveList.swift` | `@MainActor` model: drives, selection (`ticked`), all actions, notifications, saved settings |
| `DriveItem.swift` | State of one row: `stage`, `trouble`, `speed`, `trace`, busy flags. Also `SpeedTrace` |
| `Backend.swift` | `Backend` protocol, `LiveBackend`, `DemoBackend` |
| `MainView.swift` | Window, toolbar, Folders popover |
| `Activity.swift` | `Activity` (one finished job), `ActivityLog` (adds lines to its file, never rewrites it), the CSV export |
| `ActivityView.swift` | The Activity window |
| `DriveCommands.swift` | Menu bar: the Drive menu with every action and Activity, Check for Updates, Help |
| `DriveTable.swift` | Header, rows, one view per column, colours |
| `FormatSheet.swift` | Format sheet, Erase button, folder editor |
| `Recipe.swift` | `Recipe` (saved format choices), `Folder` tree and its text form |
| `DrivePrepApp.swift` | App entry, Check for Updates, `QuitGuard` |
| `Updater.swift` | Sparkle. Off in the demo and in version 0.0.0. No check while a drive is busy |

## Where to make a change

| Change | Edit | Also update |
| --- | --- | --- |
| New action on a drive | `Prepper` (call `verified` first), `Backend`, both backends, `DriveList` (call `record` when it ends), `MainView`, `DriveCommands` | `PrepperTests`, a protected-drive case in `ProtectedDrivesTests` |
| New disk format | `DiskFormat` in `Models.swift`, `VolumeName.problem` | `PrepperTests` |
| New table column | `Column`, header, `DriveRow.main` and `VolumeLine` in `DriveTable.swift` | Minimum window width in `DrivePrepApp.swift`, the screenshots |
| New check after an action | `Prepper.problems` | *If something goes wrong* in `README.md` |
| New error | `PrepError` and its `errorDescription`. `log` carries a failed command into Copy Details | *If something goes wrong* in `README.md` |
| Speed test sizes | `DriveList.testSizes` | `README.md` |

## Format sequence

`FormatSheet` → `DriveList.erase` → `Backend.prepare` → `Prepper.prepare`:

1. `DriveList.erase` returns without action if the drive is protected, busy, no longer listed, or the name is invalid.
2. `Prepper.verified` reads the drive and the protected list from disk again. It throws if:
   - the disk is not external and physical: `refused`
   - size, model, media name or identity differ from the selected drive: `driveChanged`
   - the drive is protected: `protected`
   - the list can't be read: `protectedListUnreadable`
   - a volume is mounted at `/` or under `/System`: `refused`
   Then `prepare` throws `moreThanShown` if the drive holds over 100 MB more than the amount the person saw.
   It throws `cannotCreate` if `diskutil listFilesystems` doesn't have the format. NTFS (`UFSD_NTFS`) is there only with Paragon's driver.
3. `diskutil eraseDisk <ExFAT|APFS|JHFS+|UFSD_NTFS> <name> GPT /dev/<id>`
4. Wait for a mounted volume: up to 15 reads, 1 s apart. Throws `driveChanged` if the hardware differs.
5. If Spotlight is to be off: `mdutil -i off -d <mount>`, checked with `mdutil -s`, up to 3 attempts. Then create `<mount>/.fseventsd/no_log`.
6. If folders are on: `FolderTree.create`. Paths outside the volume throw.
7. `Prepper.problems` reads the drive again and compares format, name (case-insensitive on exFAT), Spotlight, file log and folders. An empty result shows *Ready*. Anything else is returned in `PrepResult.warnings` and shown in Status.

An error after step 3 is thrown as `notFinished`, shown as *Not finished* instead of *Couldn't erase*. Quitting stops speed tests and waits for everything else (`DriveList.windDown`). While a drive is being worked on, `DriveList` holds an activity that keeps the Mac awake.

Rename, Spotlight Off and Folders use the same function with `options.format == nil`, which skips step 3. Rename runs `diskutil rename <volume> <name>`. Formats run in parallel, one per drive. Speed tests run one at a time.

Other commands: `diskutil mount <volume>`, `diskutil eject /dev/<id>`.

## Drive identity

`DriveIdentity` holds size, USB or Thunderbolt serial, and the UUIDs of all partitions and volumes. EFI volume UUIDs are left out because every Mac-made EFI partition shares one. `match` applies the first rule that fits:

| Condition | Result |
| --- | --- |
| At least one UUID in common | `same` |
| Same serial and same size | `sameSerial` |
| Both have serials, or both have UUIDs | `different` |
| Same size | `unclear` |
| Otherwise | `different` |

`same`, `sameSerial` and `unclear` all count as protected. So does a partly read drive with the same size as a protected one. `Prepper.verified` throws `driveChanged` for `different`, and for `sameSerial` when both sides have UUIDs.

`unprotect` removes an entry only if it shares a UUID with the drive, or if both are blank with the same serial. Any other entry may belong to another drive, so it stays and gets an exception for this one (`ProtectedDrive.exceptions`). After a format, `follow` moves the exception to the drive's new UUIDs. A drive with no serial and no UUIDs can't be protected (`cannotIdentify`).

## Saved data

| Location | Contents | If unreadable |
| --- | --- | --- |
| `~/Library/Application Support/DrivePrep/protected-drives.json` | `[ProtectedDrive]` | All drives locked, file never overwritten |
| `~/Library/Application Support/DrivePrep/folder-templates.json` | `[FolderTemplate]` | Folder changes not saved, file never overwritten |
| `~/Library/Application Support/DrivePrep/activity.jsonl` | One `Activity` per line, with serial numbers | Unreadable lines are left out of the window and stay in the file |
| `UserDefaults`, key `recipe` | `Recipe` as JSON | Defaults: exFAT, Spotlight off, no folders |

## Fixed values

| Value | Location |
| --- | --- |
| Under 100 MB used counts as empty | `DriveItem.hasFiles` |
| Under 4 Gb/s counts as a slow link | `Drive.isSlowLink` |
| Slowdown: remaining average under 70% of the median of the first fifth | `SpeedResult.slowdown` |
| Speed test: 8 MiB blocks, 100 samples, 64 MiB kept free | `SpeedTest` |
| 400 ms wait after a disk event before reading | `DriveList.lookSoon` |

## Tests

| Suite | Covers |
| --- | --- |
| `PrepperTests` | Exact commands, refusals, the check after each action, eject, mount, speed test, parsing |
| `ProtectedDrivesTests` | No action reaches a protected drive, identity matching, damaged list |
| `EraseCapabilitySweepTests` | Scans the source: no disk commands in the app target, erase only in `Prepper.swift`, exactly one `eraseDisk` |
| `EraseSafetyTests` | Amounts that stay true while files are copied, unread parts, twin drives, and what the Erase button names |
| `ActivityTests` | What is noted for each job, the file after damage, search and export |
| `MenuTests` | Which drives the menu bar works on, what VoiceOver reads for each row, and the contrast of the colours |
| `ReportTests` | What Copy Details puts on the clipboard, and denied drives |
| `DriveListTests`, `MountTests`, `ProtectTests`, `QuitTests` | App model: selection, names, numbering, mount, quitting and failure states |

- Assert on `FakeDisks.changes`: every command that would have modified a disk.
- Changes to erase, protect or identity code need a test that proves the refusal.
- Never edit `EraseCapabilitySweepTests` to make it pass. Move the code into `Prepper.swift`.

## Demo drives

| Drive | Case |
| --- | --- |
| SanDisk Extreme | Empty. A 100 GB test shows a slowdown at 46 GB |
| Samsung T7 Shield, PROD_A | USB 2, 812 GB used |
| LaCie Rugged | Thunderbolt, leftover test file |
| Crucial X9 Pro | Blank, no volumes |
| G-DRIVE | Two volumes, one unmounted. Eject fails with `inUse` |
| Samsung T9 | Connected, not mounted |
| Samsung T7 Shield, MY_FILES | Protected |

## Releases

Releases are signed on the maintainer's Mac, never in CI. CI has no certificate and no key.

**Version:** CalVer, `YEAR.MONTH.N`, without leading zeros: `2026.12.0`, then `2026.12.1`, and January starts at `2027.1.0`. The top heading of `CHANGELOG.md` sets it, and it is both the version and the build number. The tag is `v` plus the version.

1. Each pull request that users notice adds a line under **Unreleased** in `CHANGELOG.md`.
2. `./scripts/release.sh` rehearses. It builds the commit you are on and prints the version it would get.
3. Test that disk image.
4. Open a pull request that renames **Unreleased** to the version, and merge it when CI is green.
5. On an up-to-date `main`: `./scripts/release.sh --publish`. It stops if `main` differs from GitHub, CI is not green, the version exists, or the repository is private.
6. The next change starts a new **Unreleased** section.

To take a release back, delete it on GitHub: the feed then comes from the one before. People who already have it keep it, so publish a fixed version.

| Needed on the Mac | Location |
| --- | --- |
| Developer ID Application certificate, team N67345KMS8 | Login keychain |
| Notary login | `notarytool` profile `luna-notary`, or `NOTARY_PROFILE` |
| Bun, Node and a Cloudflare login, for the website | `cd site && bunx wrangler login` |
| Update key, shared with VideoBridge | Login keychain, Sparkle's `ed25519`. If it is lost, updates need a key change |

**Updates:** the app reads `appcast.xml` from the latest GitHub release once a day. `Info.plist` requires a signed feed with this app's bundle ID, and checks the disk image before opening it. Sparkle always asks before installing, and quitting for an update goes through `QuitGuard`. Run `test-update.sh` after changing Sparkle, `Updater.swift` or the `SU…` keys in `build-app.sh`.

## Website

`site/` is the public page, a static Astro site for Cloudflare. It needs [Bun](https://bun.sh) and Node 22.23 or later.

| In `site/` | |
| --- | --- |
| `bun install` | Install what it needs |
| `bun run dev` | Look at it while working |
| `bun test` | Test how the release is read |
| `bun run build` | Build into `site/dist` |
| `bun run deploy` | Build it and put it online |

- **Download buttons and version** come from the latest GitHub release, read by `src/lib/release.ts` during the build. If
  GitHub does not answer or the release has no disk image, the build stops and the page that is online stays.
- **A new release** updates the page by itself: `release.sh --publish` puts it online. `website=off` in there stops that.
- **Taking a release back** needs a `bun run deploy` too, or the buttons keep pointing at the deleted file.
- **Pictures and films** in `site/src/img` are the demo at double resolution, light and dark, and phones get their own
  close-up (`-small`). `before` and `ready` are the film's first and last frames. Retake them together with the screenshots
  in `docs/images`.
- **The cables** are drawn to scale: 1 TB at 480 Mb/s and at 10 Gb/s, plug included. They grow to scale too, on one clock, and
  so does the speed test below them. Nothing moves for people who ask for reduced motion.
- **What's new** is `CHANGELOG.md`, read by `src/lib/changelog.ts` during the build, without **Unreleased**.
- **Help** says the same as the README. Change both.
- **Visitor counter:** Cloudflare adds Web Analytics to the pages when it serves them, so it is not in the code. The Privacy page mentions it.
- **Icons** are [Phosphor](https://phosphoricons.com), bold (the Apple logo is the filled one), copied into `src/icons`. `Icon.astro` puts one next to its words.
- **`Shot.astro`** makes each picture in the sizes and formats a visitor's screen needs, so only the largest one is kept here.
- **The address** is in `astro.config.mjs` and `wrangler.jsonc`.

## Images and icon

- `DrivePrep/Resources/AppIcon.icon`: the app icon. Edit it in Icon Composer, and check the cable tick in all six styles and at 16 px. `build-app.sh` compiles it. The drive covers the plug's metal tip: the plug is fully inserted.
- `window-*.png` and `format-*.png` in `docs/images`: screenshots of the demo, light and dark. Retake them when `DriveTable`, `MainView` or `FormatSheet` changes: `screencapture -x -l<window id>` keeps the shadow.
- `art/pictures.html`: every other image, one entry each in the `pictures` object. `banner` and `social` use the icon's drive and cable. Preview one with `pictures.html?picture=cable&theme=dark`.
- Brand colours: cable `#ff5b1a`, drive `#4b515b` to `#1c1f25`, background `#f4f6f8` to `#c9d0d8`. Font: Archivo.
- `docs/images/social.png`: GitHub social preview, uploaded by hand in the repository settings
- `render.py` needs `pip install playwright && playwright install chromium`

## Contributing

- Changes reach `main` through pull requests from `fix/…`, `feat/…`, `ci/…` or `docs/…` branches.
- CI (`.github/workflows/ci.yml`) runs the tests and builds the app. Merge with squash, when it is green.
- A change that users notice adds a line to `CHANGELOG.md`.
