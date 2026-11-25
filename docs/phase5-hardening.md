# Phase 5 - Hardening & release

Phase 5 makes CC-Windows predictable under faults before it is published as
1.3. It does not add desktop features. The work is split into four tracks;
see the [release report](phase5-release-report.md) for the final results:

- **B7 - Fuzz the parsers.** Settings, picture codecs, image decoders, update
  journals and release paths are driven with deterministic random and mutated
  input. Every target must reject bad data with a normal error, within bounded
  time and memory, and never leave a live file damaged.
- **B8 - Filesystem resilience.** Atomic writes verify the bytes they wrote,
  create missing parent folders, recover orphaned backups, sweep stale temp
  files at boot and keep the old file when a swap fails. A corrupt update
  journal can no longer silently keep a half-installed tree.
- **B9 - Diagnostics.** `/ccwin/last-error.log` remains the raw log. A new
  `core/diagnostics.lua` keeps a bounded in-memory fault ring, records boot
  facts, and writes `/ccwin/diagnostics.txt` from **System > Diagnostics**.
  App crashes now reach the log too.
- **B10 - Soak and fault injection.** An accelerated headless soak simulates
  72 hours of clock/notification traffic plus hundreds of window and theme
  cycles. A fault-injection pass drives storage, graphics, app and update
  failures. The same scenarios are available as an on-target soak program.

## Fault matrix

| Area | Fault | Required behaviour |
| --- | --- | --- |
| Storage | open/write/close fails | write returns false, old file is untouched, no `.new` remains |
| Storage | short or corrupted write | write returns false after read-back, old file is untouched |
| Storage | backup cannot be made | write aborts before the live file is removed |
| Storage | swap/move fails | old file is restored from `.bak` |
| Storage | parent folder missing | folder chain is created, or a normal error is returned |
| Storage | free space is low | write is refused before touching the live file |
| Storage | power cut leaves `.new`/`.bak` | next boot restores the backup and removes the temp file |
| Update | journal truncated or has a bad marker | every file in `.update/old` is restored, staging is discarded |
| Update | journal has an unsafe path | recovery targets only `/ccwin/**` and `/startup.lua` |
| Update | swap fails midway | rollback restores every reached destination |
| Graphics | `drawPixels` throws | render fault is logged, frame is retried, desktop survives |
| Graphics | repeated render faults | palette/wallpaper recovery path runs once, desktop survives |
| Apps | `create`/`draw`/event throws | crashed window, fault in diagnostics, other windows unaffected |
| Settings | unreadable, oversized, wrong types | defaults or repaired values in memory, warning in the log |
| Settings | malformed `windowGeometry` | bad entries dropped, window placement still works |
| Network | off / 404 / timeout / HTML / corrupt bytes | updater reports the reason, nothing live changes |
| Boot | crash marker present | safe defaults in memory, recovery notification |
| Boot | interrupted update | rollback runs before `main.lua` |

## Soak protocol

**Accelerated (CI/headless).** `runsoak` runs:

1. 72 simulated hours of the one-second clock path (4,320 minute steps,
   rendering every few minutes so damage cannot pile up).
2. 400 window cycles over every installed app, with maximise, snap, minimise,
   restore, focus cycling and close.
3. Theme, accent and wallpaper-fit changes every 40 cycles.
4. A forced damage-vs-full-frame pixel comparison every 25 cycles.
5. Injected `drawPixels` and storage failures every 100 cycles.
6. A memory check after every window is closed.

**On-target (release gate).** Copy `tools/soak_app.lua` to the computer and
open it from Files. It runs for 72 hours by default, logging progress to
`/ccwin/soak.log` every ten minutes and stopping on the first crashed window
or reported fault. A pass means: the process reaches 72 h, no window crashed,
`diagnostics.txt` lists no faults, and the log has no `FAIL` line.

## Results

The headless battery is green on both the readable source tree and the built
`dist/ccwin` bytes:

| Suite | Source | `dist/ccwin` |
| --- | --- | --- |
| `run1` boot / desktop / power-off | 73 / 73 | 73 / 73 |
| `run2` reboot with saved settings | 73 / 73 | 73 / 73 |
| `run4` settings / wallpaper / pictures / themes | 87 / 87 | 87 / 87 |
| `run5` desktop shell / Files / fabric / drop-in apps | 356 / 356 | 356 / 356 |
| `runfuzz` parsers, codecs and release paths | 55 / 55 | 55 / 55 |
| `runfault` filesystem fault matrix | 126 / 126 | 126 / 126 |
| `runsoak` accelerated 72 h + 400 window cycles | 35 / 35 | 35 / 35 |
| `runcore` 26-file core-only boot | 21 / 21 | — |

`install_test` passes 66 / 66 and `update_test` passes 106 / 106 against the
real `manifest.txt` and `dist/` tree. `tools/build.lua --check` reports 36
files / 333.9 KB current, and `tools/budget.lua` reports full 341,870 B
(333.9 KB), core 144,070 B (140.7 KB), standard 78,643 B (76.8 KB) and extras
119,157 B (116.4 KB), with `core/image.lua` the largest file at 78,169 B. No
`.new`, `.tmp`, `.bak` or `.update` residue remained after the battery.

The on-target 72-hour soak and the physical CC:CE / CC:Tweaked refusal runs
have **not** been executed here. The protocol and tool are ready, but the
release gate stays open until they are recorded on hardware.

## Release checklist

- [x] Settings, storage, update, fuzz, fault and soak tests pass on source.
- [x] The same battery passes against `dist/ccwin`.
- [x] Installer matrix passes: full, standard, core, delta re-run, corrupt
      download, low disk, traversal, update rollback.
- [x] `tools/budget.lua` passes and `tools/build.lua --check` is current.
- [x] World computer 11 is re-synced with user files preserved.
- [x] No `.new`, `.tmp`, `.bak`, `.update` residue outside intentional
      document backups.
- [x] `ccwin/version` is bumped and the release notes match the manifests.
- [ ] On-target runs recorded on CC:CE + CC-Graphics, CC:Tweaked without
      CC-Graphics (clear refusal), and a resized terminal.

## Exit criteria

- 72 h soak clean (accelerated equivalent in CI, real run on target).
- Fault matrix passes; no P1 defects open.
- Install/update matrix green for 1.2 -> 1.3 and fresh installs.
