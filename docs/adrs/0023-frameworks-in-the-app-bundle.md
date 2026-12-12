# 0023. Frameworks in the app bundle, per OS line

**Date:** 2026-12-12
**Status:** accepted

## Context

The music side of the app (SndKit, MKPerformSndMIDI) arrives as
frameworks whose binaries carry the 2005 install names
`/Library/Frameworks/…`: the built binaries are found only through
`DYLD_FRAMEWORK_PATH`, which `open` / LaunchServices strip — so the
app does not launch by double-click.  The 1998 release bundle never
solved this either: it links the *system* SoundKit (`-framework
SoundKit` in `Source/Makefile`; no `Frameworks` directory in the
1998 `Resound.app`), with the README warning "But the SoundKit is
going away!".

How the bundle-local framework mechanism actually works, per line:

- **The OpenStep lineage.**  An application bundle may carry a
  `Frameworks` subdirectory; frameworks there are *private* —
  revision-locked, they take precedence over any system copy.
  `NSBundle privateFrameworksPath` is an OpenStep API, and the
  versioned framework layout (`Versions/` plus symlinks) predates
  macOS.  On modern macOS the *loader* does not search the bundle
  generically (its fallback list is: the path recorded at link time,
  `/Library/Frameworks`, `/System/Library/Frameworks`): the bundle
  wins through the install name (`@executable_path` / `@rpath`),
  which is the documented private-framework pattern.
- **GNUstep.**  gnustep-base records a linked framework's bundle by
  walking the loaded shared object back to its `.framework`
  directory; if that fails (the class is linked into the main
  executable — the common case for a flat library) it falls back to
  the domain `Frameworks` directories *and to the main bundle's
  `Frameworks` subdirectory* (verified in the installed 1.31.1,
  `base-1_31_1`).  That is NSBundle bookkeeping only: the ELF
  linker still resolves the shared object itself (rpath,
  `LD_LIBRARY_PATH`), and GNUstep's own FAQ recommends flat
  libraries over framework bundles for portability.
- **macOS 10.6.**  dyld 132 (10.5+ `@rpath`, but `@executable_path`
  works back to 10.0) plus `install_name_tool` — the standard
  private-framework embedding is fully available.

## Decision

Self-containment is a per-OS property, decided per line:

- **macOS line (10.6, later 10.9, …).**  The app bundle is
  self-contained: a postbuild phase copies SndKit.framework and
  MKPerformSndMIDI.framework into `Contents/Frameworks/` and
  rewrites the install names — the app's references to
  `@executable_path/../Frameworks/…`, the SndKit reference to
  MKPerformSndMIDI to `@loader_path/../../…` (the two frameworks
  are siblings; `@loader_path` keeps any other consumer of the
  framework working).  `open` and double-click then work with no
  environment; the `DYLD_FRAMEWORK_PATH` recipe is the legacy
  fallback, not the way to run it.
- **GNUstep line.**  No bundle-local frameworks.  Self-containment
  is the installation prefix: everything (base, gui, SndKit,
  MKPerformSndMIDI) resolves inside one prefix through the normal
  linker path.  The main-bundle `Frameworks` fallback in
  gnustep-base is documented, not relied upon.
- **1998 OpenStep/Rhapsody line.**  Unchanged: frameworks stay
  outside the bundle (the 1998 release behaviour); the OpenStep
  `Frameworks`-in-bundle mechanism exists and would be the right
  tool if a 1998-line build ever needs a private framework.
- As with ADR 0022, no cross-OS assumption: each new per-OS project
  variant verifies its own loader behaviour (install names plus a
  no-environment launch) before it is accepted.

## Consequences

- The 10.6 project gains one postbuild phase (embed +
  `install_name_tool -change` / `-id`); the MusicKit build tree
  keeps its `/Library/Frameworks` install names, the rewriting
  happens on the *copied* bundle contents and on the app binary.
- The app no longer needs `DYLD_FRAMEWORK_PATH` on macOS; the
  `sndsmoke` / `resoundaudio` test tools do (they are not bundles),
  so the recipe stays in the documentation for them.
- ADR 0022's per-OS ladder and the prebuild's codec embed
  (`@loader_path/Resources/…` inside the SndKit framework) are
  orthogonal and unchanged.

## References

- OpenStep/macos bundle format: `Contents/Frameworks`, revision
  locking, `privateFrameworksPath`; the dyld fallback list (Apple
  "Bundle Programming Guide", "Framework Programming Guide").
- GNUstep: `libs-base` `Source/NSBundle.m`
  (`_addFrameworkFromClass`, installed 1.31.1), the Filesystem
  Hierarchy document (`Library/Frameworks`, "frameworks are
  discouraged"), the User FAQ "Why not use framework bundles?".
- `Source/Resound-on-10.4.xcodeproj/project.pbxproj` (the postbuild
  phase), `docs/GNUSTEP_BUILD.md` (10.6 section), the 1998
  `Source/Makefile` (`FRAMEWORKS = -framework SoundKit`).
