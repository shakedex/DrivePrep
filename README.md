![DrivePrep. Gets external drives ready for camera footage](docs/images/banner.png)

DrivePrep is a Mac app for DITs and anyone who offloads camera cards. Plug in the drives for the job and it formats, names and checks them all from one window, before the first card comes in.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/window-dark.png">
  <img alt="The DrivePrep window: seven drives in a table with their used space, format, connection, Spotlight, write and read speed, and status" src="docs/images/window-light.png">
</picture>

<sub>A drawing of the window, with made-up drives.</sub>

## Prepare your drives

1. Plug them in. Every external drive gets a row, and your Mac's own disk never appears.
2. Click a drive to select it, or ⌘-click for several. DrivePrep never selects one for you.
3. Press **Format** and give each drive a name. **Number** continues from the first one: PROD_01, PROD_02, PROD_03.
4. Check what is on each drive, then press the red **Erase** button.
5. Wait for **Ready**. DrivePrep reads the drive again and says this only when everything matches what you asked for. If something doesn't match, it tells you what.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/format-dark.png">
  <img alt="The Format sheet: three drives, how much is on each, their new names, and a red Erase 3 Drives button" src="docs/images/format-light.png" width="600">
</picture>

> [!WARNING]
> Erasing deletes everything on the drive, including its other volumes. DrivePrep can't undo it.
>
> A camera card in a card reader can show up as a drive too. Copy and check your cards first, and unplug the reader before you format anything.

## Protect the drives you keep

Select a drive and press **Protect**. DrivePrep then does nothing to it at all: no erase, no rename, not even eject. It stays protected when you rename it or use another port. Click its lock to unprotect it.

This only applies inside DrivePrep. Finder, Disk Utility and other apps can still change the drive.

## Catch a slow cable

**Connection** shows the speed the drive is really connected at. It turns orange at USB 2, which usually means the wrong cable, port or hub. This is the least time 1 TB can take:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/cable-dark.png">
  <img alt="1 TB takes at least 4 hours 38 minutes over USB 2 and 13 minutes over USB 3.2 at 10 gigabits per second" src="docs/images/cable-light.png" width="720">
</picture>

## Find out if a drive keeps its speed

Many portable SSDs start fast and slow down once their cache is full. **Speed Test** writes and reads one large file, then deletes it. Pick 100 GB for the clearest answer. If the drive slows down part-way, the lower speed appears in orange under the write speed.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/slowdown-dark.png">
  <img alt="Example of a 100 GB test: the drive writes at 930 MB/s for the first 46 GB, then at 240 MB/s" src="docs/images/slowdown-light.png" width="720">
</picture>

<sub>An example, not a measurement of a particular drive.</sub>

## The other buttons

| Button | What it does |
| --- | --- |
| **Spotlight Off** | Stops your Mac from indexing the drive and logging its file changes. It erases nothing and needs no password. |
| **Folders** | Adds your own set of folders. Existing folders stay as they are. |
| **Eject** | Ejects the selected drives, so you can unplug them. |
| **Mount** | Brings back a drive that is connected but not mounted. |
| **Pencil** | Renames a drive without erasing it. |

## Get DrivePrep

There is no public release yet. When there is one, you will find it under [Releases](../../releases).

DrivePrep needs macOS 26 or later. Your Mac may ask whether DrivePrep can access files on a removable volume. Allow it, or DrivePrep can't prepare your drives.

## Questions

**Which format should I choose?**
exFAT works on both Mac and Windows, and its names can have up to 11 characters. APFS and Mac OS Extended are for drives that stay with Macs.

**A drive says "Still in use" when I eject it.**
Another app has something open on it. Close that app and press **Eject** again.

**What does "Remove Test File" mean?**
A speed test was interrupted, for example by a pulled cable, and its file is still on the drive. The button deletes that one file and nothing else.

**Why are all my drives locked?**
DrivePrep can't read its list of protected drives, so it locks everything to be safe. Press **Show in Finder** to see the file.

---

Working on the code? Read [DEVELOPMENT.md](DEVELOPMENT.md).
