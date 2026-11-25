# Phase 5 release report

**Release:** CC-Windows 1.3
**Report date:** 25 November 2026
**Status:** release candidate built and locally validated; the physical
on-target soak remains the only open release gate.

## Delivered scope

| Track | Outcome |
| --- | --- |
| B7 parser fuzzing | `runfuzz` drives settings, NFP/CWP1/CWP2 pictures, PNG/JPEG/WebP data, update journals and release paths with deterministic mutated input; 55 / 55 checks pass. |
| B8 filesystem resilience | Verified atomic writes, parent creation, free-space checks, backup recovery, stale-temp sweeping, corrupt-journal detection and full-backup update recovery. `runfault` passes 126 / 126. |
| B9 diagnostics | Bounded fault ring, boot/disk/graphics/settings facts, System → Diagnostics with Save report / Copy report, app-crash routing. |
| B10 soak and fault injection | Accelerated 72-hour soak plus 400 window cycles; on-target `tools/soak_app.lua` for the physical 72-hour gate. `runsoak` passes 35 / 35. |
| Docs and migration | Phase 5 protocol, 1.2 → 1.3 migration, 1.3 release notes, README refresh. |
| Release build | `ccwin/version` = `1.3`; 36-file dist rebuilt, manifest and `files.txt` regenerated. |

## Validation results

Against the readable source tree:

| Suite | Result |
| --- | --- |
| `run1` | 73 / 73 |
| `run2` | 73 / 73 |
| `run4` | 87 / 87 |
| `run5` | 356 / 356 |
| `runfuzz` | 55 / 55 |
| `runfault` | 126 / 126 |
| `runsoak` | 35 / 35 |
| `runcore` | 21 / 21 |
| `install_test` | 66 / 66 |
| `update_test` | 106 / 106 |

The same desktop, fuzz, fault and soak suites pass against `dist/ccwin`:
73 / 73, 73 / 73, 87 / 87, 356 / 356, 55 / 55, 126 / 126 and 35 / 35.

## Release checks

- `tools/build.lua --check`: current, 36 files, 333.9 KB.
- `tools/budget.lua`: full 341,870 B (333.9 KB), core 144,070 B (140.7 KB),
  standard 78,643 B (76.8 KB), extras 119,157 B (116.4 KB); largest
  `core/image.lua` 78,169 B. All budgets pass.
- Installer matrix: full / standard / core, delta re-run, corrupt download,
  low disk, traversal and rollback all pass.
- Updater matrix: version check, component filtering, verified staging,
  transactional commit, corrupt download, manifest/version mismatch, timeout,
  cancel and simulated power cuts all pass.
- World computer 11 re-synced from `dist/ccwin`: all 36 manifest files match
  their declared size and SHA-256, `/ccwin/settings.cfg` and all eight
  `/desktop` links were preserved, and no `.new`, `.bak`, `.tmp` or `.update`
  residue was left.
- No P1 defects are open. The two soak failures found during development were
  a test artifact (moving `win.x` without updating `win.content`) and a real
  bug in the new soak app (a timer-id field shadowing the `timer` callback);
  both are fixed and covered by the green runs above.

## Open release gate

The following must still be recorded on real hardware before the release is
called fully signed off:

- [ ] 72-hour on-target soak on CC:CE + CC-Graphics, using
      `tools/soak_app.lua`; result must be `PASS` with zero diagnostics faults.
- [ ] CC:Tweaked without CC-Graphics: verify the clear refusal message.
- [ ] Resized terminal: verify the desktop reflows and the wallpaper/damage
      renderer survives the resize.

The headless equivalents are green, but they are not a substitute for the
physical run. `docs/phase5-hardening.md` contains the protocol and the exact
acceptance criteria.

## Recommendation

Publish 1.3 after the three on-target checks above are recorded. The local
release tree is complete, the manifests and notes agree on version `1.3`, and
the installer/updater can upgrade a 1.2 computer without touching user
settings, desktop links or documents.
