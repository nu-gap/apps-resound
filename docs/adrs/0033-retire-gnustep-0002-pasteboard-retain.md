# 0033. Retire GNUstep-0002: the pasteboard retain fixes a buggy
# reproducer, not Resound

**Date:** 2026-12-23
**Status:** accepted
**Supersedes:** ADR 0010's blanket rule that a patch whose upstream
issue was *closed without merging* stays in the build - that rule
now applies only where the port actually needs the change (its cited
example, the determinism case, stands: the port needs G3; a patch no
code path in the port triggers is retired, even with its issue still
closed).

## Context

`GNUstep-0002` retains the `NSPasteboard` wrapper in the name→
wrapper registry (one line in `+initialize`: `NSNonRetainedObject
MapValueCallBacks` → `NSObjectMapValueCallBacks`).  With the registry
non-retained, the wrapper's lifetime is the creating autorelease
pool's: a client that keeps the unretained reference across the drain
and re-uses it reads freed memory (the wrapper's `-dealloc` released
its DO `target` proxy with it, and the map slot is removed with the
wrapper).  Submitted as gnustep/libs-gui issue
[#1029](https://github.com/gnustep/libs-gui/issues/1029) on
2026-11-09 with the patch as its proposed fix, the thread ended on
2026-11-14 with the patch un-merged and the issue closed:

- rfm (2026-11-13), on the posted reproducer: *"Frankly no, I don't
  understand what it's saying. … Also, the example it gives is just
  buggy code, using pb after it was released at the end of the
  @autoreleasepool block."*
- fredkiefer (2026-11-14): *"I think, we should probably stop here.
  … The only way to protect from that would be full ARC support, in
  which case `pb` would be `nil` in the second usage. I cannot tell
  whether there is similar wrong code in Resound.app, then the right
  thing to do is fix that, or whether there is an actual unreleased
  issue in the GNUstep gui code. But your AI investigation is not
  helping, although it has improved from the original report."*

That open question - *does Resound itself contain the bad pattern?*
- is what this ADR settles.

## Decision

**No - and the patch is retired from the stack** (2026-12-23: the
patch file is removed, the CI stack build applies `GNUstep-0003`
only, `GNUSTEP_STACK_REV` → `"5"`/`"g5"`).  Three findings, all
against the pinned `8f804fd5` on the Debian-13 ARM64 build VM:

1. **Static audit of everything the build compiles** (the 1998
   `Source/` tree, SndKit, the test tools): no `NSPasteboard`
   reference survives an autorelease-pool drain.  Every fetch
   (`generalPasteboard`, `pasteboardWithUniqueName`,
   `pasteboardWithName:`) is a short-lived local used within one
   synchronous method call; no ivar stores a wrapper or its DO
   `target` proxy; the 1998 paste-bug machinery that *does* retain
   (the `ResoundMiscSoundView` `cut:`/`copy:`/
   `checkForCurrentDataOnPasteboard`/`pasteboardChangedOwner:` block,
   `invalidatePasteboard`, the `NSPasteboard(ChangeOwn)` category)
   sits inside `#ifdef PASTE_BUG`, which the port does not define.
   SndKit's `copy:`/`cut:`/`paste:`/`mouseDragged:`/`-dealloc` fetch
   fresh locals per call and cache only the sound data and the
   change count, never the wrapper.  Fred's first branch - "similar
   wrong code in Resound.app" - is false.
2. **The posted reproducer is exactly the bad pattern** (it holds
   the unretained wrapper across the pool boundary and re-uses it):
   against a pristine pinned gui it crashes 15/15 (a SIGSEGV in the
   post-pool dispatch - under gdb, `objc_msgSend_stret` called from
   the reproducer's post-drain line); against the one-line
   registry-retain gui 15/15 clean, the wrapper pointer identical
   in- and post-pool (`exit-0`).  rfm was right, and the patch
   demonstrably fixes that *client-side* UAF - it just protects code
   the port does not have.
3. **The real app is unaffected**: the full CI-equivalent gate
   against a hermetic prefix with *no* GNUstep patches at all is
   all-green - app build, the ten modules, `sndsmoke`,
   `resoundio`, `resoundnib --check`, `resoundmodule` 10/10 (the
   Mix cases run the *real* general pasteboard through the
   auto-launched `gpbs`: write, type check, paste, the 1998 DSP
   arithmetic), `bundlemini --check`, `resoundmenu` 3/3,
   `resoundwalk`, `resoundaudio` (the VM's virtual sound card - the
   with-device branch).  A bug-free client - which is what the
   compiled 1998 code is - never observes the too-early release.
   Fred's second branch - "an actual unreleased issue in the GNUstep
   gui" - is not established for anything this project ships.

## Consequences

- `patches/GNUstep-0002-nspasteboard-retained-wrapper-map.diff` is
  deleted; `.github/workflows/build.yml` applies `GNUstep-0003` only
  (both jobs); `GNUSTEP_STACK_REV` → `"5"` (clang job) / `"g5"`
  (gcc job), per ADR 0010's cache rule.
- `GNUstep-0003` stays (ADR 0011): it is the *write-side*
  determinism patch - the no-patch gate above shows it is not
  load-bearing at runtime either (nothing in the gate serializes a
  `.gorm`) - but its documented purpose (reproducible conversion of
  the pinned 1998 nibs) is a property the port still needs, and it
  is one file, one hunk, harmless.
- Nothing in the app, SndKit, or the test tools changes: the 1998
  sources stay byte-identical (ADR 0003) and no port-side fix is
  needed - there is no Resound-side bug to fix.
- The issue stays closed as found; no upstream follow-up is filed
  (the maintainers declined further work, and the port no longer
  depends on the change).  The reproducer program is recorded in
  `docs/UPSTREAM_PATCHES.md`'s G2 section as the record of what the
  thread was about - a demonstration of the client UAF the patch
  fixes, not a GNUstep regression test.
- The build VM's user-rebuilt prefix (`~/gnustep`, 2026-12-20/21)
  still carries the patch until it is rebuilt; that state passes the
  full gate (the extra retain is inert for a bug-free client), so
  the rebuild is a convenience, not a requirement.

## References

- gnustep/libs-gui issue [#1029](https://github.com/gnustep/libs-
  gui/issues/1029) (closed 2026-11-14)
- `docs/UPSTREAM_PATCHES.md` - G2 section (retirement record), G3
  section
- ADR 0010 (patch policy), ADR 0011 (G3 retention)
- VM run records, 2026-12-23 (Debian 13 ARM64 build VM):
  `~/vm-audit-nog2{,b,c}.log`, `~/vm-verify-g3only.log`,
  `~/exp/gate-nog2-*.log`, `~/exp/gate-g3only-*.log`,
  `~/gnustep-sources/repro-gdb-*.c.log`
