# Migrating from 1.2 to 1.3

CC-Windows 1.3 is a hardening release, not a redesign. The desktop, the app
contract and the on-disk layout are unchanged: an existing 1.2 computer keeps
its settings, shortcuts, pictures and user files, and every 1.2 app keeps
working. The difference is what happens when a write, a download, a settings
file or an app goes wrong.

This document covers the upgrade itself. For the feature list see the
[release notes](release-notes-1.3.md); for the fault matrix and the test
protocol see [Phase 5 - Hardening & release](phase5-hardening.md).

## Before you upgrade

1. **Back up the things that are yours.** At minimum copy `/ccwin/settings.cfg`,
   the `/desktop` folder and any pictures or documents you created. The
   updater never touches them, but a backup is still the only defence against
   a full disk or a failed power supply.
2. **Check free space.** The full 1.3 tree is about 334 KB. The updater stages
   changed files while the old ones are still present, so leave at least twice
   the changed-file size free. A low-disk install is refused before anything
   live is touched.
3. **Close what you are working on.** Notepad and Paint save through the same
   atomic path, but closing them makes the upgrade a single, quiet transaction
   instead of competing writes.
4. **Use the built release.** `dist/ccwin/` is the minified tree the manifest
   describes. Copying readable `ccwin/` sources also works, but their hashes
   will not match the release manifest, so the first in-OS update will
   re-download those files.

## Upgrade paths

### 1. System → Updates (recommended)

1. Open **System** from the Start menu or desktop.
2. Press **Check for updates**. The version check fetches only
   `ccwin/version`; 1.2 reports
   `Update available: 1.2 to version 1.3. Click Install.`
3. Press **Install update**. The updater reads `manifest.txt`, keeps the
   components this computer installed (from `/ccwin/.installed-manifest`),
   and downloads only files whose SHA-256 differs.
4. When the band reports success, **reboot**. `startup.lua` finishes any
   interrupted transaction before `main.lua` runs.

The updater stages every verified byte under `/ccwin/.update/new`, writes a
journal, then swaps files. The journal is deleted only after every file has
been replaced. A power cut at any point restores the previous tree on the next
boot. See [Update recovery changes](#update-recovery-changes) for the 1.3
difference.

### 2. Re-run the installer

```
wget https://raw.githubusercontent.com/bigoster/oswindows/main/install.lua install.lua
install.lua
reboot
```

The installer asks for an edition (`full`, `standard` or `core`), confirms,
and then skips every file whose hash already matches. Re-running it is a
supported upgrade path and preserves `/ccwin/settings.cfg` and desktop links.
Use this when the in-OS updater cannot reach GitHub, or when you want to force
a known component selection.

### 3. Manual copy

1. Copy `dist/ccwin/` over `/ccwin/`.
2. Copy `dist/ccwin/startup.lua` to `/startup.lua`.
3. Reboot.

A manual copy does not write `/ccwin/.installed-manifest`. The first in-OS
update then treats the computer as having every component and hashes each
local file once.

## What changes on disk

- **New core modules**: `core/settings.lua` (schema, parsing, repair,
  serialisation) and `core/diagnostics.lua` (bounded fault ring, boot facts,
  support report).
- **Updated system files**: `main.lua`, `startup.lua`, `core/storage.lua`,
  `core/update.lua`, `core/wm.lua`, `core/theme.lua` consumers, and the
  System app. The build manifest lists the exact set and hashes.
- **No settings conversion is required.** `/ccwin/settings.cfg` stays a plain
  serialised table. `settings.SCHEMA` is now `2`; old wallpaper names
  (`landscape`, `gradient`) migrate to the equivalent image file, every known
  key is checked, bad values are repaired in memory, and unknown keys are kept
  so an older build cannot erase a newer one.
- **No new required user file.** `/ccwin/diagnostics.txt` is created only when
  you press **Save report**, and is capped at 16 KB. The raw
  `/ccwin/last-error.log` stays capped at 32 KB.
- **`tools/soak_app.lua` is not installed by the manifest.** It is an optional
  on-target test program; copy it to `/ccwin/apps/soak.lua` yourself when you
  want to run the 72-hour soak.

## Storage changes

1.2 already wrote through `.new` files, but 1.3 verifies the bytes and cleans
up more carefully:

- A write reads its `.new` file back and compares the **exact bytes**, not
  just the length, before replacing the live file. A driver that drops part of
  a write but reports the original size can no longer corrupt a document.
- Missing parent folders are created; a caller can still refuse that with
  `makeDirs = false`.
- Free space is checked before the live file is touched. A write that cannot
  fit returns `false, "not enough disk space"` and leaves the old file alone.
- `.bak` is transient. The old file is moved aside while the swap is in
  flight, and the backup is deleted after a verified swap. If the swap fails,
  the backup is restored and the temp file removed. A successful write leaves
  no `.bak` or `.new`.
- Boot sweeps stale `.new` / `.bak` files and interrupted update staging.
- Logs and caches keep their existing caps: 32 KB for `last-error.log`,
  128 KB for `/ccwin/cache`.

Normal app behaviour does not change: Notepad, Paint, settings and received
programs still call the same storage API and still get `true` or
`false, reason`.

## Update recovery changes

The 1.2 updater restores the destinations named by its journal. That is safe
while the journal is intact, but a truncated journal could name only part of a
half-installed tree. In 1.3:

- The journal must start with the expected marker, contain 1-1000
  destinations, and every destination must be `/startup.lua` or under
  `/ccwin/`. A missing marker, an empty list, an unsafe path or an oversized
  journal is treated as **corrupt**, never partially trusted.
- Recovery of a corrupt journal restores the **whole** `.update/old` tree and
  discards staging, rather than restoring only the files it can parse.
- A failed swap midway through a commit rolls back every destination it
  reached, and the commit reports the failure instead of claiming success.
- Update staging uses the same verified-write rules as storage, so a short
  download cannot become a live system file.

The commit point is still the deletion of the journal. Nothing changes for a
successful update; only the failure paths are stricter.

## Diagnostics

**System** now has a **Diagnostics** band directly below **Updates**:

- **Save report** writes `/ccwin/diagnostics.txt` through the verified storage
  path and reports the path (or the reason it could not save).
- **Copy report** puts the same text on the shared clipboard.
- The band shows the number of faults this boot, the last fault, and the
  save/copy status.

The report contains the version, safe-mode state, boot time and uptime,
computer ID/label, CraftOS and Lua versions, screen size and graphics mode,
memory use, disk free/total, installed components, update-journal and boot
marker state, a settings summary, the bounded fault ring (24 entries, repeats
coalesced), recent notes (12), and the tail of `/ccwin/last-error.log`.

App crashes are now recorded in the same place: `wm.onFault` reports a failed
`create`, `draw` or event handler to diagnostics and to the raw log, while the
window shows its usual crashed state. A fault in one app still cannot take
down the desktop.

## Compatibility

- **CC:CE + CC-Graphics** is still the supported target. The graphics API is
  checked at boot, and a missing API still produces a clear refusal rather
  than a half-drawn desktop.
- **CC:Tweaked without CC-Graphics** still refuses to start, with the same
  explanatory error. It does not silently fall back to a text UI.
- **Lua 5.2** remains the language baseline. There are no `//` operators and
  no `goto` requirements beyond what CraftOS provides.
- **App API unchanged.** `ctx` still exposes the same modules plus
  `diagnostics`; existing apps that ignore the new field keep working. The
  app header, drop-in installs, pictures and `.lnk` files are unchanged.
- **Pictures and wallpapers unchanged.** NFP, CWP1 and CWP2 still load; PNG,
  JPEG and WebP still decode on demand. A theme change now forces a full
  framebuffer upload, which fixes stale window surfaces without changing how
  apps draw.
- **Window geometry is sanitised** on load. A malformed saved rectangle is
  dropped; the app opens at its default position instead of failing to open.

## Rolling back

The updater has no downgrade button. To return to 1.2:

1. Keep the 1.2 `dist/ccwin/` tree and `manifest.txt` from the previous
   release.
2. Copy the 1.2 `dist/ccwin/` over `/ccwin/` and its `startup.lua` to
   `/startup.lua`.
3. Reboot.

`/ccwin/settings.cfg` is forward-compatible but not a downgrade contract:
1.2 ignores the `schema` key and any keys it does not know. Back up
`settings.cfg` before downgrading; if 1.2 repairs a value it does not
recognise, the backup is the way back.

If an upgrade fails, do **not** delete `/ccwin/.update` by hand. Reboot first:
the boot recovery runs before `main.lua` and uses the journal and `.update/old`
tree to restore the previous files. Only remove the folder after a clean boot
and a successful version check.

## Post-upgrade checks

1. The desktop reaches the taskbar and the wallpaper draws.
2. **System** shows version `1.3` and **Diagnostics** reports `Faults this
   boot: 0`.
3. Theme switching (Light / Dark / High Contrast) repaints every open window
   with no stale title bars or content.
4. Settings still shows your accent, wallpaper, fit, clock format, taskbar
   side, density and reduced-motion choice.
5. Desktop icons are in the positions you left them, and a new window opens at
   its remembered size.
6. `/ccwin` contains no `.new`, `.bak` or `.update` residue. A `.bak` beside a
   user document is only expected if that document write is still in flight;
   successful writes remove it.
7. `System → Updates → Check for updates` reports
   `Up to date - version 1.3 is installed.`

## Validation status

The Phase 5 battery is green against both the source tree and `dist/ccwin`:
fuzz 55/55, fault matrix 126/126, accelerated soak 35/35, plus the desktop,
installer, updater and core-only suites. The physical 72-hour run on CC:CE and
the CC:Tweaked refusal check are still required on real hardware; they cannot
be executed by the headless harness. Use `tools/soak_app.lua` and record the
result before calling the release fully signed off.
