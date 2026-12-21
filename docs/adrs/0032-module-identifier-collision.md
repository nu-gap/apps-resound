# 0032. Module bundles: suppress the 10.6 `-Info.plist` merge from
# the GNUstep build

**Date:** 2026-12-21
**Status:** accepted
**Supersedes:** the mechanism verdict of ADR 0031 (the "branch 1:
the base `NSDirectoryEnumerator` split"; that measurement was taken
on the agent box in its known-bad, fluid state - see ADR 0031's own
caveat - and is explained without it, below).

## Context

The 2026-12-17-onward CI red (ADR 0031's Context: the after-launch
Modules submenu with five of the ten module groups twice and the
other five missing, the Module Info submenu complete, exit 0; the
last green `7fc6b2e`) was settled on the clean Debian-13 ARM64
build VM the user provisioned (stack 1:1 with the workflow) on
2026-12-21, in five steps:

1. **The clean-machine record.**  The app-level probe (`resoundwalk`,
   the `resoundmenu` sequence plus in-process instrumentation,
   `test/walkin.m`) reproduced the corruption 3 of 3, invariant
   across `MALLOC_PERTURB_` values, with every layer around it
   healthy: the installed module tree is ten real directories with
   correct on-disk plists (raw `getdents` and the base
   `NSDirectoryEnumerator` in the app process both yield all ten
   names once, 108 entries); each module dylib defines exactly its
   own class (nothing else); ten `loadAModule:` calls, ten module
   inits.  But the inits for five of the ten bundles (every second
   in the directory order) produced the **previously loaded
   module's class**: `WaveBuilder.rmod` → `MathModule`,
   `Channel.rmod` → `GateModule`, `Filter.rmod` →
   `EnvelopeModule`, `EchoChamber.rmod` → `ZeroModule`,
   `Mix.rmod` → `FFTModule`.  The module array then holds five
   classes twice (ten live instances, healthy node trees each), the
   Module Info submenu names all ten (it is named from the file
   name, not the class), and the Modules submenu shows five groups
   twice.
2. **The minimal repro.**  `test/bundlemini` runs the 1998
   `loadAModule:` bundle sequence (`initWithPath:` +
   `principalClass`) with none of the app's state - no
   `NSApplication`, no nibs, no audio.  Ten bundles in directory
   order, it returns **the previous bundle's object** for every
   second path: identical object pointer, the previous bundle's
   executable path, the previous bundle's Info dictionary.
   (Its `load` returns `NO` there only because the minimal host
   does not provide the `Module` base class and the app's `fft` -
   the `._OBJC_REF_CLASS_Module` undefined-symbol check; that is
   the app's load-time contract, ADR 0030, and is unrelated.)
3. **The shared key.**  All ten installed plists carry
   `CFBundleIdentifier = ""` - the same empty string (non-nil).
   The NSMapTable alone is innocent (a self-test of
   `NSCreateMapTable(NSObjectMapKeyCallBacks, …)` over twelve
   `@""` keys: stable hash, always hits, one entry) - so the entry
   must be *removed* between cycles.
4. **The base mechanism.**  In the pinned libs-base (`5bda5222`),
   `-[NSBundle initWithPath:]` keeps two caches: `_bundles` by
   path, and `_byIdentifier` by `CFBundleIdentifier` - and the
   latter deduplicates: a new bundle whose identifier is already
   registered returns the existing bundle and deallocates the new
   one.  `-[NSBundle dealloc]` then removes
   `_byIdentifier[identifier]` **without checking that the stored
   value is itself**.  With one shared empty identifier: each
   second module's `initWithPath:` finds the first's entry, the
   discarded copy's dealloc deletes the first's entry, the next
   module misses and re-inserts its own - a perfect alternating
   five-pair object sharing, exactly the measured shape.  In the
   app the shared object's `principalClass` is the previous
   module's class (the one whose image the bundle loaded), so the
   previous module is what gets instantiated - the five-and-five.
   (The doubled set varies with the directory order - the CI
   fluidity between the 2026-12-17 and -12-20 runs is the same
   mechanism under two orderings.)
5. **The flip.**  `61b8a49` (2026-12-17, ADR 0030) added
   `Source/Modules/<Mod>/<Mod>-Info.plist` for the 10.6
   xcodebuild line (`INFOPLIST_FILE`).  gnustep-make auto-detects
   the plist source (`Instance/rules.make`:
   `<x>Info.plist`, `Info-<x>.plist`, `<x>-Info.plist`, in that
   order) and `plmerge`s whatever it finds into the generated
   `Info-gnustep.plist`; the `Math-Info.plist` form is third in
   that ladder, so the GNUstep module build picked up the 10.6
   file from the moment it existed, bringing its keys - in
   particular the empty `CFBundleIdentifier` - into the installed
   bundle.  Before it, the generated plist was the four
   `NOTE`/`NSExecutable`/`NSMainNibFile`/`NSPrincipalClass` keys
   with no identifier at all (`bundleIdentifier` → `nil` → no
   `_byIdentifier` entry → nothing to collide): the state of the
   85 green runs.  The 1998 Jam bundles had no Info file of any
   kind (ADR 0030); the GNUstep line never needed one.

## Decision

The ten module `GNUmakefile`s (port files; the 1998 `Makefile`
pair stays untouched, ADR 0003) suppress the auto-detected
dependency after the `bundle.make` include:

    GNUSTEP_PLIST_DEPEND =
    GNUSTEP_STAMP_STRING = $(PRINCIPAL_CLASS)-$(MAIN_MODEL_FILE)-\
$(GNUSTEP_PLIST_DEPEND)

- `GNUSTEP_PLIST_DEPEND =` restores the pre-ADR-0030 generated
  `Info-gnustep.plist` (the four keys, no
  `CFBundleIdentifier`): no identifier, no deduplication partner,
  no collision - the state the 85 green CI runs had.  It also
  stands as the guard against any future plist file landing in
  those directories (all three wildcard forms are suppressed).
- The stamp string tracks the dependency, so a tree that already
  built the merged plist regenerates the clean one on the next
  build without a manual clean.
- The 10.6 line is unaffected: xcodebuild uses the file through
  its explicit `INFOPLIST_FILE` (no wildcard), and the file
  stays in the tree.

The base defect itself (the unguarded `NSMapRemove` in
`-dealloc`) is **recorded, not patched**: the project-level fix
removes the only trigger in this tree, while a libs-base change
meant a pin change / `GNUSTEP_STACK_REV` bump and a full
stack rebuild in CI for a defect the port no longer provokes.
The pinned base predates the incident and stays.

## Consequences

- The module `Info-gnustep.plist` is the four-key file again;
  `resoundmodule` reads the principal class from it as before
  (`NSPrincipalClass` is generated from `*_PRINCIPAL_CLASS`,
  independent of the merge).  Verified on the VM after the fix:
  ten distinct bundle objects, ten inits of the ten correct
  classes, the eleven-item Modules menu complete, the probe
  3 of 3 `rc=0` with the Envelope panel open - the CI record is
  the final call.
- Any two *bundles in one process* with equal
  `CFBundleIdentifier` values can again corrupt each other under
  the pinned base (one returns the other's object; the discarded
  one's dealloc deletes the survivor's entry): the defect stays
  latent for the rest of the fleet's bundle population.  If the
  GNUstep module line ever wants identifiers again, they must be
  unique per module; the same caution applies to any other
  bundle population this app hosts.  For the record upstream,
  the pair is `NSMapRemove(_byIdentifier, identifier)` without a
  stored-value identity check in
  `libs-base@5bda5222:Source/NSBundle.m -dealloc`, reached from
  the `initWithPath:` deduplication.
- The 10.6 `*-Info.plist` files now live in a directory where the
  GNUstep build deliberately ignores them; a contributor who
  later adds a GNUstep-side plist for a module (any of the three
  wildcard names) will find it silently unmerged - by design.
