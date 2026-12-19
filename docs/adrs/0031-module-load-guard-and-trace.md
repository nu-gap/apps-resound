# 0031. Module load: the uninitialised `moduleController` ivar

**Date:** 2026-12-19 (the guard shipped and reverted the same day)
**Status:** accepted, the guard portion **reverted** (see the Revert
section): the 2026-12-19 CI run segfaulted at the module load with
the guard in force.  The investigation otherwise stands - the 1998
uninitialised-`moduleController` read is a real latent defect, the
load-sequence trace is rejected, the probe's final-state diagnostic
is the instrument, and the 2026-12-17 five-and-five corruption is
environmental - with the corruption's mechanism verdict open until
the diagnostic data lands (the follow-up).

## Context

The 2026-12-17 CI run (commit `61b8a49`, both the clang and the
gcc job) failed in the `resoundmenu` probe where it has never failed
before in the 85 runs since the probe landed: the after-launch
Modules submenu carried **five of the ten module groups twice and
the other five not at all** (adjacent pairs), while the Module Info
submenu stayed complete (ten entries, each once); no alert, no
hang, exit 0.  The last green run was `7fc6b2e`.

What the run pair and the agent-box reproduction established:

- The green-to-red commit diff touches only the 10.6 module line
  (per-module plists, the per-OS xcodeprojs, `ResoundNibs`, docs).
  Of that, the only file the GNUstep build compiles is
  `ResoundNibs.m`, and under `#ifdef GNUSTEP` the change is
  semantically a no-op (the new owner-taking helper returns the
  same name).  The module load path the probe exercises never
  calls the changed method.  Build output green and red is
  section-for-section identical (same 31 files, same 455
  warnings).  **The commit did not cause the failure; it is
  environmental.**
- On the agent box (the same hermetic prefix, a rebuilt, unstable
  trixie rootfs) the identical probe reproduced the corruption -
  twelve Modules items, the Module Info submenu twenty, the module
  array holding five classes twice as separate live objects with
  healthy node trees - while the raw `getdents` and Python
  `listdir` of the module directory both report exactly ten unique
  entries.  The same five-and-five shape as CI.  `MALLOC_PERTURB_`
  (which forces every fresh allocation to carry a pattern) changed
  nothing: the corruption is invariant to the contents of fresh
  chunks - a structural (container/queue-level) split, not "an
  unlucky stale value".
- The box rootfs (rebuilt 2026-12-15) is in a known-bad state
  (orphan directory entries, flapping permissions), and its
  corruption is **fluid**: over 2026-12-18/19 the box cycled
  between a healthy state (the eleven-item green of 12-18), a
  corrupted-menu state (the 12-item runs - the box's dominant
  regime), and a crash state, on hour-scale, with the outcome 100%
  consistent within each window.  The box cannot verify a green
  build any more; its value was the deterministic five-and-five
  reproduction and the A/B data below.

The 1998 code carries one genuine defect under a modern runtime,
found while narrowing the mechanism: `-[Module init]` initialises
`rootModuleMenuNode` but not `moduleController`, and the 1998
`-setModuleControllerTo:` (called for every loaded module, straight
after `-init`) reads the ivar before writing it.  On the 1998
runtime the read saw the zeroed storage and was a no-op; on a
malloc-backed runtime it can release a stale pointer - undefined
behaviour, in exactly the corner of the heap the corruption lives
in.  The perturbation invariance shows the 2026-12-17 signature is
not *driven* by this read, but the read is a latent defect either
way.

## Decision

> Item 1 (the guard) was later reverted - see the Revert section
> below; read it before relying on item 1 or on the first
> Consequence.  Items 2 (the trace rejection) and 3 (the diagnostic)
> stand.

A new port file, `Source/ModulePortFix.m`, linked into the app and
into `resoundmenu` (the two images that carry the module load; the
1998 files stay byte-identical, ADR 0003; the module bundles link
nothing of it - they take `Module`/`ModuleController` from the host
image at load time, the 1998 load-time contract, ADR 0030).  The
install is a `+load` method exchange, idempotent, degrading to a
no-op where the class or method is absent; the wrapper calls the
implementation captured at install time (before the swap).
`RESOUND_PORT_OFF=1` skips it (the A/B aid; never set in CI).  The
shipped builds read no other environment.

1. **The guard** (unconditional).  In front of the 1998
   `-setModuleControllerTo:`: the `moduleController` ivar is zeroed
   before the 1998 code reads it - the 1998 zeroed-allocation
   guarantee, restored.  The unmodified original runs afterwards.
   `RESOUND_PORT_DIAG=1` prints the pre-write value (the
   stale-pointer signature, for the record).  The guard can only
   convert a bad release into a no-op: a freshly initialised module
   has by definition never held a controller.  This is the fix for
   that defect - the one piece of the 1998 module load that a
   modern runtime does not forgive.
2. **The load instrument (trace, counters): built, tested,
   rejected.**  Two trace designs (`RESOUND_PORT_TRACE=1`: per-call
   logging, a second throwaway walk of every directory
   enumeration, a per-step controller-state dump; then a
   red-state-safened rewrite: zero allocations, no double-walk, no
   dereference of anything read, per-line flush) plus a plain-C
   call counter with one line at load end were all built and run
   against the box reproduction, in every regime it cycled through
   (2026-12-19, the same binary, minutes apart):
   - every run that carried the trace (20 of 20 across both
     designs) died before its first line, 15-of-15 and 5-of-15
     deterministic; every run without it (15 of 15) completed;
   - with the trace environment variable set but the file disabled
     by `RESOUND_PORT_OFF`, the runs completed - the variable's
     bytes in `environ` are innocent; the trace's own contact with
     the corrupted state is what a run cannot survive (with no
     debugger in the root the exact operation could not be
     pinned);
   - the counter design and the guard-only design ran identically
     (15 of 15, same window): the counter is neutral - it was
     dropped anyway, with the trace, on the minimisation principle
     below.
   The principle: in a corrupted-heap state, **no added per-call
   work anywhere in the module load survives** - the state
   converts extra work (an allocation, a message send, a word
   write, an extra frame) into a crash, because that work moves
   exactly the layout the state's stale pointers watch.  A
   diagnostic that dies before its first line in the very state it
   is built to observe records nothing; it is not shipped.  The
   standing lesson for instrument work in this tree: measure at
   the state, not in the flow - the probe's own end-of-run dumps
   survive the states the in-flow work does not.
3. **The CI is unchanged.**  The probe runs as before; the
   committed `resoundmenu` final-state diagnostic (the
   previous commit, `cbaf352`) - the module array with one
   class@pointer line per entry, each node's
   submenu-array pointer, the duplicate / shared-array /
   module-duplicate flags, exception-guarded - is the new data the
   next CI run, green or red, will record.

## Consequences

- The 1998 read of the uninitialised ivar is undefined behaviour
  again (the guard is reverted - see the Revert section): the
  stale-pointer failure mode is open once more.  The guard's
  healthy-state argument (a word write on zeroed-or-negligible
  storage plus one inert method exchange - nothing to corrupt; the
  85-green CI history the platform's record that its state is the
  healthy one) was the basis for shipping it, and the 2026-12-19
  CI segfault is what falsified it.
- Box A/B, all regimes observed over 2026-12-19.  The box is a
  broken, fluid rootfs: the same binary ran the twelve-item
  corrupted menu in one window and a segfault in the next.  Within
  a window the discriminating variable is the *install* (the
  `+load` method exchange, enabled vs `RESOUND_PORT_OFF=1`): with
  it on and off in the corrupted-menu window the runs were
  identical (twelve Modules items, no crash); in the crash window,
  with it on, the runs tipped a segfault (15 of 15) where, with it
  off - the same file with the 1998 code unassisted - they
  completed (3 of 3, the twelve-item corrupted menu).  The install
  work is heap-layout-dependent (it converts the window's stale
  pointers into a crash); with no debugger the operative piece (the
  swap versus the zeroed-ivar write) could not be isolated, but the
  1998 code unassisted survived every window.  The record stands
  that no code change around the module load can be *verified*
  there, in either direction; the guard was shipped on its
  healthy-state argument, not on the box - and the 2026-12-19 CI
  segfault (the Revert section) is that argument failing.
- The uninitialised-ivar defect exists in the 10.6 line too (the
  same `-[Module init]` / `-setModuleControllerTo:` pair); with the
  guard reverted there is nothing to port, but the defect is noted
  for when the 10.6 module line resumes.

## Revert (2026-12-19)

The 2026-12-19 CI run (commit `5a88ed4`, the guard; both the clang
and the gcc job) failed in the `resoundmenu` probe with a
**segmentation fault** where the 2026-12-17 run (the first red, the
1998 code unassisted) had failed with a count mismatch: the probe
loaded the main model, dumped the pre-launch main menu (the Modules
submenu still empty), posted `NSApplicationDidFinishLaunching`, and
died - `Segmentation fault (core dumped)`, return 139, on all three
retries, in both jobs.  The crash is at the module load, straight
after the launch notification - exactly the corner the guard's
install lives in.

The box A/B (Consequences) is the controlled corroboration: in the
corrupted-heap crash window the guard **on** tipped a segfault, 15
of 15, where the same build with the 1998 code **unassisted**
(`RESOUND_PORT_OFF=1`, the install skipped) completed, 3 of 3, the
twelve-item corrupted menu, exit 0.  The guard's `+load` install
(the method exchange) is heap-layout-dependent work; in a corrupted
window it converts the state's stale pointers into a crash.  The CI
run is the same phenomenon at the platform scale: the 1998 code,
unassisted, *survives* the 2026-12-17 corruption (it completes, exit
0, the twelve-item menu - the 2026-12-17 red), and the guard
converted that survivable corruption into a crash.  A crash is
*strictly less* data than a completion: it kills the probe before
its final-state diagnostic runs, so the guard in force hides the
very record the diagnosis needs.

Decision: **revert the guard** - `Source/ModulePortFix.m` deleted,
the two GNUmakefile wirings and the `GNUSTEP_BUILD.md` row undone
(the code returns to the `cbaf352` state); the `resoundmenu`
final-state diagnostic **stays** (it is the data the next run
records, and the unassisted 1998 code reaches it because it
survives the state).  The 1998 uninitialised-ivar read is a real
latent defect (Context) and it is open again with the guard gone;
it is not, however, the 2026-12-17 corruption's driver (the
perturbation invariance and the 2026-12-17 unassisted completion
both show the corruption stands without it), so reverting the guard
costs the corruption nothing.

The revert is also the disambiguator the 2026-12-19 run leaves
open.  If the diagnostic-only run now *completes* (the twelve-item
menu, exit 0, the diagnostic dump) the 2026-12-19 segfault was the
guard tipping a survivable window - the environment is in the
corrupted-menu regime and the data is coming.  If it *segfaults*
unassisted, the environment has moved to the crash regime and the
failure is the runner state itself, not the guard - a different
problem, answered by the base pin (the `GNUstep-*` record in
`../UPSTREAM_PATCHES.md`), not by any code around the module load.

## Follow-up (open)

The next CI run (the guard reverted, the diagnostic in force)
records, green or red: the final-state diagnostic (the modules
array, the node trees, the flags) against the 2026-12-17 log's
five-and-five menus - and, per the Revert's disambiguation, whether
the unassisted run completes at all.  The array content is the
discriminator: **five classes twice** (the box's shape) means the
load itself split - the duplication is at the enumeration /
directory level, the fix class being a base pin bump (the
`GNUstep-*` patch record in `../UPSTREAM_PATCHES.md`, the
`GNUSTEP_STACK_REV` bump in `../GNUSTEP_BUILD.md`); **ten unique
modules** with doubled menus means the split is in the menu
storage layer, the same fix class aimed at the base NSMenu/array
storage.  When it lands, record the verdict here and supersede this
record's open part.  The guard is not part of the fix either way
(it is reverted): the mechanism, whatever it proves to be, is
environmental, and the 1998 load, unassisted, is what the platform
runs.
