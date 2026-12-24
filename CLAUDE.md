# DrivePrep

A free macOS app for DITs. It pre-clears external drives before camera footage is offloaded: format,
Spotlight off, folders, rename, speed test, mount and eject. Nothing beyond that unless asked.

How the code is laid out, built and tested is in `DEVELOPMENT.md`. `README.md` is for the people who use the app.

## Safety

It erases drives, so these rules come first.

- Never run code that touches a real drive. Never launch the app to use it on this Mac's drives. The demo is fine.
- Unit tests may be run (`test.sh`); they never reach a device.
- Only PrepKit may erase, unmount or partition. `EraseCapabilitySweepTests` enforces it; never weaken that test.
- A protected drive is never touched: no erase, rename, write, test, mount or eject. `Prepper` reads the list from disk
  before every action, whatever the window believes. A list that cannot be read protects every drive.
- A drive is recognised by its serial, partitions and volumes, never by its name or port. When unsure, it is protected.
- The erase path, the protected list and the saved folder file are data-safety code: a failure there must refuse, never
  carry on.
- Never delete anything on a drive by itself. The speed test removes its own file; a leftover one goes only when the
  person presses its button, by its exact name.
- Never say a drive is ready before it was read again and matches what was ordered.
- Never overwrite a saved file that could not be read.
- The app never selects a drive by itself, and never calls a drive empty unless all of it could be read.
- An update is never installed without asking, and never while a drive is busy.

## Interface

- One table: a line per drive, the same facts in the same columns, and a toolbar that works on the selected drives.
- Show what is true now, with the action that changes it next to it. Never hide a drive or a volume.
- Standard Mac behaviour and controls. Icons with short labels; no explaining sentences on screen, no illustrations.
- Colour only when it means something, and readable on a selected line.
