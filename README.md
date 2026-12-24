![DrivePrep. Format, name and speed-test drives before you offload](docs/images/banner.png)

DrivePrep gets external drives ready for camera footage. Format, name and speed-test a stack of drives in one go, instead of one by one in Disk Utility.

- Format several drives at once and number them: PROD_01, PROD_02, PROD_03
- Turn off Spotlight and create your folders on every drive
- Spot a bad cable or a slow drive before the shoot
- Lock the drives nobody should touch

**[Download DrivePrep](https://github.com/shakedex/DrivePrep/releases/latest)**: free, for Macs with Apple silicon and macOS 26. It sends nothing about you or your drives.

> [!NOTE]
> This is a public beta. Try it first on a drive without files you need.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/window-dark.png">
  <img alt="The DrivePrep window: seven drives in a table with used space, format, connection, Spotlight, write speed, read speed and status" src="docs/images/window-light.png">
</picture>

## Format drives

1. Select the drives and click **Format**.
2. Name the first one and click **Number** to name the rest.
3. Choose the format, and whether you want Spotlight off and folders.
4. Check what will be erased, shown in red, and click **Erase**.
5. When a drive says **Ready**, it's good to go.

> [!WARNING]
> Erasing can't be undone. Unplug card readers first: a camera card can show up in the list like any other drive.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/format-dark.png">
  <img alt="The Format sheet: three drives, the data on each, their new names, and the Erase 3 Drives button" src="docs/images/format-light.png">
</picture>

**Which format?** exFAT works on Mac and Windows. APFS and Mac OS Extended are for Macs only. NTFS is for Windows, and needs Paragon's NTFS driver on your Mac (experimental).

## Protect a drive

Select a drive and click **Protect**. DrivePrep won't erase, rename or write to it, even after you rename it or plug it in somewhere else. Click the lock to undo it.

Other apps, like Disk Utility, can still erase it.

## Test the speed

**Check the cable first.** If **Connection** is orange, the drive is running at USB 2 speed. Copying 1 TB would take hours instead of minutes:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/cable-dark.png">
  <img alt="USB 2 at 480 Mb/s: 4 hours 38 minutes. USB 3.2 at 10 Gb/s: 13 minutes" src="docs/images/cable-light.png" width="720">
</picture>

**Then test the drive.** Many SSDs start fast and slow down when their cache fills up. A 5 GB test can miss that, so use 100 GB before a big offload:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/slowdown-dark.png">
  <img alt="Write speed over a 100 GB test: 930 MB/s for the first 46 GB, then 240 MB/s" src="docs/images/slowdown-light.png" width="720">
</picture>

## If something goes wrong

| It says | What to do |
| --- | --- |
| **Couldn't erase** | The reason is right under it. Fix that and format again |
| **Not finished** | The drive was erased, but not everything was set up. Format it again |
| **Couldn't eject**, *Still in use* | Close any file that is open on the drive, then eject again |
| **Not mounted** | Click **Mount** |
| **No access** | Click **Allow Access** and turn on Removable Volumes for DrivePrep |
| **… test file** | A speed test was cut off. Click **Remove Test File** |
| **Can't read the protected list** | Every drive is locked to be safe. Click **Show in Finder** to see the file |

**Drive > Activity** shows everything you did to each drive, with speeds and errors.

Found a bug? Choose **Drive > Copy Details** and paste it into a [new issue](https://github.com/shakedex/DrivePrep/issues/new).

---

[Build it yourself](DEVELOPMENT.md) · [MIT licence](LICENSE)
