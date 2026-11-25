# CC-Windows 1.3 - release notes

**Release date:** 25 November 2026
**Previous release:** 1.2
**Target:** CC:CE with CC-Graphics (CC:Tweaked + pixel graphics mode)

CC-Windows 1.3 is the Phase 5 hardening release. It adds no desktop features:
the work is about making the existing desktop predictable when storage fills
up, a download is truncated, a settings file is corrupt, an update loses power
or an app crashes. The full upgrade procedure is in
[Migrating from 1.2 to 1.3](migration-1.2-to-1.3.md); the fault matrix and test
protocol are in [Phase 5 - Hardening & release](phase5-hardening.md).

## Highlights

- **Verified atomic storage.** Every important write lands in a `.new` file,
  is read back byte-for-byte, then replaces the live file. Missing parent
  folders are created, low disk is refused before the old file is touched, and
  a failed swap restores the backup. Successful writes leave no `.bak` or
  `.new` behind.
- **Recoverable updates.** The updater's journal is fully validated. A
  truncated, empty or unsafe journal is never partially trusted; recovery
  restores the whole `.update/old` backup tree and discards staging. A failed
  mid-commit swap rolls back every file it reached.
- **Settings that cannot break the boot.** Settings parsing moved into
  `core/settings.lua`: a 64 KB cap, safe unserialise, schema `2`, old wallpaper
  name migration, per-key repair and window-geometry sanitisation. Unknown
  keys survive, so a newer build's settings are not erased by an older one.
- **Diagnostics built in.** `core/diagnostics.lua` keeps a bounded fault ring
  and boot/disk/graphics/settings facts. **System → Diagnostics** shows the
  fault count and last fault, and can save `/ccwin/diagnostics.txt` or copy
  the report to the clipboard. App `create` / `draw` / event crashes now reach
  the same report and the raw `/ccwin/last-error.log`.
- **Fuzz, fault and soak coverage.** Deterministic fuzzing of settings,
  pictures, image decoders, update journals and release paths; a 126-check
  filesystem fault matrix; and an accelerated 72-hour soak with window, theme
  and damage-rendering cycles. An optional on-target 72-hour soak app is
  included for the physical release gate.
- **Smaller failure surface, same size.** The release stays inside the Phase 3
  budgets while adding two core modules: full 333.9 KB, core 140.7 KB,
  standard apps 76.8 KB, extras 116.4 KB. The full release is 36 files.

## Defects fixed

- **Half-written files could replace good ones.** Storage now compares the
  exact bytes read back, not just the size, and restores the old file when the
  swap or final size check fails.
- **A failed write could strand a `.bak` or `.new`.** Backups are transient:
  they are restored on failure and removed after a verified swap. Boot sweeps
  stale temp files left by an interruption.
- **A corrupt update journal could leave a half-installed tree.** Journal
  parsing is all-or-nothing, and corrupt-journal recovery restores the whole
  backup tree.
- **A malformed `windowGeometry` entry could stop a window opening.** Geometry
  is sanitised entry by entry at load time; bad entries are dropped.
- **Theme changes could leave stale window surfaces.** A theme change now
  forces `gfx.invalidate()` so the full framebuffer is re-uploaded.
- **App crashes were invisible outside the crashed window.** `wm.onFault`
  routes create/draw/event failures to diagnostics and the raw log.
- **Boot recovery and maintenance were hard to inspect.** They record notes in
  the diagnostics report (safe mode, recovery, maintenance, update rollback).
- **Settings repair was inline and untestable.** It is now a module shared by
  boot, the System app and the fuzz suite.

The soak's earlier damage/full-frame mismatch was a test artifact, not a
compositor defect: the test moved `win.x` without updating `win.content`, which
no real drag path does. The soak now drives the actual title-bar drag handlers,
and the comparison passes without changing desktop code.

## Compatibility

- **CC:CE + CC-Graphics** is required for the desktop. The graphics API is
  checked at boot and a missing API is a clear refusal, not a text fallback.
- **CC:Tweaked without CC-Graphics** still refuses to start with the same
  explanatory error.
- **Lua 5.2** syntax throughout. No `//` operators, no `goto` dependency.
- **App contract unchanged.** Drop-in apps, the `--- CC-Windows` header, icon
  pictures, `.lnk` files, the shared `ctx` and the Console shell all behave as
  in 1.2. `ctx` gains `diagnostics`; apps that ignore it are unaffected.
- **Wallpapers and pictures unchanged.** NFP, CWP1 and CWP2, plus PNG, JPEG
  and WebP decoding, are unchanged.
- **Upgrade preserves user data.** `/ccwin/settings.cfg`, `/desktop` links,
  pictures and documents are not replaced. Re-running the installer skips
  files whose hash already matches.

## Validation

All checks below pass against the source tree, and the same desktop, fuzz,
fault and soak suites pass against the built `dist/ccwin` bytes.

| Suite | Result |
| --- | --- |
| `run1` boot / desktop / power-off | 73 / 73 |
| `run2` reboot with saved settings | 73 / 73 |
| `run4` settings, wallpaper, picture and theme matrix | 87 / 87 |
| `run5` desktop shell, Files, fabric and drop-in apps | 356 / 356 |
| `runfuzz` parsers, codecs and release paths | 55 / 55 |
| `runfault` filesystem fault matrix | 126 / 126 |
| `runsoak` accelerated 72 h + 400 window cycles | 35 / 35 |
| `runcore` boot from a 26-file core-only tree | 21 / 21 |
| `install_test` installer matrix | 66 / 66 |
| `update_test` updater and power-cut matrix | 106 / 106 |

Release checks:

- `tools/build.lua --check`: dist is current, 36 files, 333.9 KB.
- `tools/budget.lua`: full 341,870 B (333.9 KB), core 144,070 B (140.7 KB),
  standard 78,643 B (76.8 KB), extras 119,157 B (116.4 KB). Largest file
  `core/image.lua` at 78,169 B. All budgets pass.
- Installer matrix includes full / standard / core selection, delta re-runs,
  corrupt downloads, low disk, unsafe paths and rollback.
- No `.new`, `.tmp`, `.bak` or `.update` residue after the test battery.

**Still pending on physical hardware:** the real 72-hour soak on CC:CE with
CC-Graphics, the CC:Tweaked-without-CC-Graphics refusal check, and a resized
terminal run. The headless equivalent is green, but these are release gates
that only a real computer can sign off. Run `tools/soak_app.lua` and record
`/ccwin/soak-report.txt` before publishing the final "fully validated" claim.

## Sizes

| Component | 1.3 |
| --- | --- |
| Full release (36 files) | 333.9 KB |
| Core | 140.7 KB |
| Standard apps | 76.8 KB |
| Extras | 116.4 KB |

The full release stays under the 350 KB budget; core stays under 210 KB.

## Upgrading

From 1.2:

1. Open **System → Updates**, press **Check for updates**, then **Install
   update**, and reboot when it finishes.
2. Or re-run `install.lua` and choose the same edition.
3. Or copy `dist/ccwin/` and `dist/ccwin/startup.lua` manually.

Full instructions, rollback and post-upgrade checks are in
[Migrating from 1.2 to 1.3](migration-1.2-to-1.3.md).

## Known limitations

- The 72-hour physical soak and the CC:Tweaked refusal run are still pending
  on target hardware, as noted above.
- There is no in-OS downgrade button. Returning to 1.2 means restoring the 1.2
  release files from a backup.
- The updater needs `http` enabled and a reachable GitHub raw endpoint. It
  reports the exact failure when either is unavailable.
- Installing by hand does not create `/ccwin/.installed-manifest`, so the
  first in-OS update re-hashes every local file.
- `/ccwin/diagnostics.txt` is capped at 16 KB and `/ccwin/last-error.log` at
  32 KB; very long fault histories keep only the newest entries by design.
