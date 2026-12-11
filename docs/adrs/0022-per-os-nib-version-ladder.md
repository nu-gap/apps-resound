# 0022. Per-OS NIB selection via a compile-time version define

**Date:** 2026-12-12
**Status:** accepted

## Context

ADR 0009 resolved the nib loads by logical name, per platform
(GNUstep: the bare name, which finds the `.gorm`; native: the 1998
`.nib`).  The 10.6 work showed the native branch was not
platform-finished: the 1998 typed-stream archives load on 10.6 only
for the nine NIBs without OpenStep-only objects, while the four
carrying `NSIBOutletConnector` throw
`NSArchiverArchiveInconsistency` — the class is gone from the modern
runtime.  Interface Builder (10.6) re-saves of all 13 app NIBs
(`Source/*.10.6.nib`, keyed archives) fix them; probe-verified on
10.6.8 (the legacy `+loadNibNamed:owner:` reads both formats, with or
without the `.nib` extension) and GUI-verified (menu, document
window, Sound Inspector, Console, Record, Volume, Preferences).

The port direction is a series of per-OS xcodeproj variants, all
sharing the same Objective-C source, step by step up the macOS line.
There is no single app bundle that fits everything: the 1998 bundle,
the 10.6 re-saves and a later 10.9 re-save are different artifacts,
and some older app bundle versions do not run on newer macOS
releases — even within the Intel line.  So the NIB a build depends
on is a per-OS choice, and the choice belongs where the OS is known:
in the project, at compile time.

## Decision

- NIB variants are named `<LogicalName>.<macOS version>.nib` (the
  existing `.10.6` suffix), produced by that OS's Interface Builder.
  The 1998 folders and the `.gorm` files stay side by side
  (ADR 0008, 0009).
- Each per-OS xcodeproj variant sets one build setting,
  `RESOUND_NIB_VERSION`, consumed twice: as a C preprocessor
  definition (`GCC_PREPROCESSOR_DEFINITIONS`) and as the Info.plist
  expansion `NSMainNibFile = Resound.${RESOUND_NIB_VERSION}` — one
  shared plist, no per-project copies.
- `ResoundNibs`' native branch resolves the logical name to
  `<name>.<version>.nib`; if the main bundle does not carry that
  variant it falls back to the 1998 `<name>.nib`.  The fallback
  exists for NIBs a build deliberately does not version (`error`, the
  module NIBs); shipping a 1998 file is then an explicit per-project
  choice.  A native build without the define (the 1998-era Rhapsody
  case) uses the unversioned names, exactly as ADR 0009.
- Cross-OS compatibility is never assumed.  Each new project variant
  must re-run the NIB probe matrix (decode plus instantiate through
  the target OS's real loaders, per NIB) before it is accepted; the
  10.6 evidence is 10.6 evidence only.

## Consequences

- The series member for 10.6 selects the `.10.6` re-saves.  The
  project file keeps its 2004 name (`Resound-on-10.4.xcodeproj`) for
  now; it is renamed to `Resound-on-10.6.xcodeproj` when the second
  project lands, and each further variant follows
  `Resound-on-<version>.xcodeproj`.
- One shared Objective-C tree across all per-OS projects; the only
  per-OS differences are the project file, the one version setting,
  and the NIB variant folders.
- The xcodebuild resource copy flattens a keyed NIB directory into a
  single file (`keyedobjects.nib` renamed to `<name>.10.6.nib`; the
  `designable.nib` IB metadata is not shipped).  Verified loadable in
  that flat form (byte-identical, every loader path); accepted as
  the bundle representation.
- The series tops out where Intel macOS does (10.15).  A 11+ build
  needs an arm64 toolchain and a re-saved binary; that is a separate
  effort, out of scope for the NIB ladder.

## References

- ADR 0008 (the `.gorm` conversion), 0009 (logical names) — the
  platform split this ADR extends with the per-OS axis.
- `Source/ResoundNibs.{h,m}`, `Source/Resound.app-Info.plist`, and
  the project's `Development` / `Deployment` build configurations.
- `docs/GNUSTEP_BUILD.md` — the 10.6 section (NIB forensics, the
  probe evidence).
