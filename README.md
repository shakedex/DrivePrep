# DrivePrep

Pre-clears external drives for offloading camera footage. One window: a row per drive, and a toolbar that acts on the selected ones. Internal disks never appear.

- **Columns**: name and model, used space, format, real connection speed (orange at USB 2), Spotlight, write and read speed, status. The pencil renames.
- **Format** opens a sheet with every selected drive, what is on it and its new name. *Number* continues from the first name (PROD_01, PROD_02). Choose exFAT, APFS or Mac OS Extended, Spotlight off and folders; these are remembered. Its red button is the only thing that erases.
- **Spotlight Off** (`mdutil -i off -d` and `.fseventsd/no_log`, no password) and **Folders** do just that, without formatting.
- **Speed Test** writes and reads one 5, 20 or 100 GB file with the cache bypassed, one drive at a time. An orange number under the write speed is what the drive drops to part-way.
- **Eject** (⌘E). A drive that is connected but not mounted stays in the list, dimmed, with a **Mount** button; it makes no difference how it got that way. A drive with several volumes lists each one, mounted or not.

Click a drive to select it; ⌘-click, ⇧-click or the checkboxes for several. The app never selects one by itself.

## Layout

- `Packages/PrepKit`: everything that reads or changes a drive. `Prepper.swift` is the only file that erases.
- `DrivePrep/Sources`: the window. `DriveList` holds the drives, `DriveItem` one of them, `Recipe` the last choices made in the format sheet. It cannot run commands or touch a disk; `EraseCapabilitySweepTests` enforces that.

## Build and test

    ./scripts/build-app.sh    # builds dist/DrivePrep.app, does not launch it
    ./test.sh                 # unit tests with fake disks

`DRIVEPREP_DEMO=1` starts the app with made-up drives and touches nothing:

    open --env DRIVEPREP_DEMO=1 dist/DrivePrep.app

Needs macOS 26 or later.
