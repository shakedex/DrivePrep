![DrivePrep. Format, name and speed-test drives before you offload](docs/images/banner.png)

DrivePrep is a macOS app that prepares external drives for offloading camera cards. It works on several drives at once:

- formats to exFAT, APFS or Mac OS Extended, and names the drives in sequence
- turns off Spotlight indexing
- creates your folder structure
- shows the real connection speed and measures write and read speed
- locks drives that must not be touched

It is free, and needs a Mac with Apple silicon and macOS 26 or later.

## Install

1. Download the disk image from the [latest release](https://github.com/shakedex/DrivePrep/releases/latest).
2. Open it and drag **DrivePrep** to **Applications**.

DrivePrep looks for a new version once a day, and asks before it installs one. It sends nothing about you or your drives.

> [!NOTE]
> DrivePrep is in public beta. Try it first on a drive without files you need.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/window-dark.png">
  <img alt="The DrivePrep window: seven drives in a table with used space, format, connection, Spotlight, write speed, read speed and status" src="docs/images/window-light.png">
</picture>

## Format drives

> [!WARNING]
> Erasing deletes every volume on the drive. It can't be undone. Camera cards in a USB reader can appear in the list as drives: unplug card readers before you format.

1. Connect the drives. Internal disks are never listed.
2. Click a drive. ⌘-click or use the checkboxes to select more.
3. Click **Format**.
4. Type a name for each drive. **Number** fills in the rest from the first name: PROD_01, PROD_02, PROD_03. exFAT names can have up to 11 characters.
5. Choose the format, and turn **Spotlight off** and **Folders** on or off. DrivePrep remembers these choices.
6. Check the amount of data shown in red next to each drive. *+ unread* means part of the drive could not be read. Click **Erase**.
7. Wait for **Ready** in the Status column.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/format-dark.png">
  <img alt="The Format sheet: three drives, the data on each, their new names, and the Erase 3 Drives button" src="docs/images/format-light.png">
</picture>

**Which format:** exFAT works on Mac and Windows. APFS and Mac OS Extended are for drives used only with Macs. NTFS, the Windows format, is in the list only if Paragon's NTFS driver is installed on the Mac. It is experimental.

## Protect a drive

Select it and click **Protect**. DrivePrep then refuses to erase, rename, test, mount, eject or write to it. The lock stays after you rename the drive or connect it to another port. To remove it, click the lock at the start of the row. If DrivePrep can't tell a drive from a protected one, it locks that drive too.

The lock works only in DrivePrep. Finder, Disk Utility and other apps can still erase the drive.

## Other actions

None of these erase the drive. They are also in the **Drive** menu.

| Action | Result |
| --- | --- |
| **Spotlight Off** | Turns off Spotlight indexing and the macOS file-change log on the drive |
| **Folders** | Creates your folders. Existing folders and files stay unchanged |
| **Speed Test** | Writes and reads a 5, 20 or 100 GB file, then deletes it. Tests one drive at a time |
| **Eject** (⌘E) | Ejects the selected drives |
| **Mount** | Mounts a drive that is connected but not mounted |
| **Pencil** | Renames the drive |

## Read the table

| Column | What it shows |
| --- | --- |
| **Used** | Space used and total size. *Empty* means under 100 MB is used and every volume was read. *Unread* means it is not mounted or could not be read, so there may be files on it. The amount follows as files are copied |
| **Name** | Two connected drives of the same model and size also show the end of their serial number |
| **Connection** | The speed the drive is connected at now. Orange means USB 2 or slower: change the cable, port or hub |
| **Spotlight** | *Off* means indexing and the file-change log are both off |
| **Write**, **Read** | Average speed of the last test, in MB/s. An orange number is the speed the drive dropped to during the test |
| **Status** | The current step, or the result of the last action |

**A USB 2 connection makes a fast SSD slow.** Shortest possible time to copy 1 TB:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/cable-dark.png">
  <img alt="USB 2 at 480 Mb/s: 4 hours 38 minutes. USB 3.2 at 10 Gb/s: 13 minutes" src="docs/images/cable-light.png" width="720">
</picture>

**Many portable SSDs slow down when their cache is full.** A 5 GB test can miss this, so use 100 GB before a large offload. In this example, write speed drops from 930 to 240 MB/s after 46 GB:

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/slowdown-dark.png">
  <img alt="Write speed over a 100 GB test: 930 MB/s for the first 46 GB, then 240 MB/s" src="docs/images/slowdown-light.png" width="720">
</picture>

## Status messages

After a format, rename, Spotlight or folder action, DrivePrep reads the drive again and compares it with what you asked for.

| Status | Meaning | What to do |
| --- | --- | --- |
| **Ready** | The drive was formatted, and its name, format, Spotlight and folders match | Use it. The message goes away once the drive has files on it |
| **Format is …**, **Name is …** | The drive has a different format or name than you asked for | Format it again. For a wrong name, the pencil is enough |
| **Spotlight is still on**, **File-event log is still on** | macOS did not turn it off | Click **Spotlight Off** |
| **A folder is missing** | Not all folders were created | Click **Folders** |
| **Couldn't check the drive** | The drive could not be read after the action | Reconnect it and check it before use |
| **Couldn't erase** | The format did not complete. The reason is under it; hold the pointer over it to read all of it. *New files on it* means files were copied to the drive after you last saw the amount | Fix the cause and format again |
| **Not finished** | The drive was erased, but a later step failed. The reason is under it | Format it again |
| **No access** | macOS does not let DrivePrep use the drive | Click **Allow Access** and turn on Removable Volumes for DrivePrep |
| **Couldn't eject**, *Still in use* | Another app has a file open on the drive | Close the file, then eject again |
| **… test file** | An interrupted speed test left its file on the drive | Click **Remove Test File** |
| **Can't read the protected list** | DrivePrep locked all drives because its list is damaged or unreadable | Click **Show in Finder** to see the file |

If macOS asks to let DrivePrep access files on a removable volume, click **Allow**. DrivePrep needs this to create folders, turn off the file-change log and test speed.

**To see past jobs and errors,** open **Drive > Activity**. It lists what DrivePrep did to each drive and how it ended, with speeds. Click a failed job to see its full error. **Export** saves the list as a spreadsheet. The list stays on this Mac.

**To report a problem,** select the drive and choose **Drive > Copy Details**, or copy it from Activity, and paste the text into a [new issue](https://github.com/shakedex/DrivePrep/issues/new). It has the drive model, the error and the versions of DrivePrep and macOS, and no serial number.

---

Build and tests: [DEVELOPMENT.md](DEVELOPMENT.md). Licence: [MIT](LICENSE).
