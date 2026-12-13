# 0025. Retain the capture timer: every `timerWithTimeInterval:` variant is autoreleased on 10.6 and on GNUstep base

**Date:** 2026-12-13
**Status:** accepted

## Context

After ADR 0024, the 10.6 machine still trapped at the end of a
recording with the user's crash signature, byte for byte:
`CFRelease` inside `__CFRunLoopTimerDeallocate`, reached from
`-[SoundManager _finishRecording]` via `stop:`.  CF-level probes in
the harness (`CFGetRetainCount` / `CFGetTypeID` on the timer and the
main run loop) found the double release:

- 10.6's `+[NSTimer scheduledTimerWithTimeInterval:...]`
  **autoreleases its result**.  The probe read the capture timer
  after a pool drain and found refcount **1** instead of 2: the
  pool, not the `recordTimer` ivar, owned the alloc.  (In the
  no-drain mode the probe read 2 — the pool entry still pending.)
- So the `recordTimer` ivar was a **non-owning pointer**.  In the
  app, whose run loop drains the pool every cycle, the alloc's +1 is
  consumed almost as soon as `record:` returns.  When the capture
  ends, `_finishRecording` runs `[recordTimer invalidate]` (the run
  loop drops its own retain: refcount 0 → dealloc) and then
  `[recordTimer release]` — a release of an **already deallocated**
  timer.  10.6's objc/CF sanity checks trap exactly that
  (`EXC_BREAKPOINT` in `CFRelease`, `KERN_PROTECTION_FAILURE` at
  `0x0`) — the user's stack, and the user's timing (manual stop, or
  the timer firing, a few seconds after `record:`).
- 1998 had no such timer at all (SoundKit auto-stopped on buffer
  full; ADR 0015) — the three-second duration timer is a port
  invention.  And 1998-era SndKit already knew this regime: its
  `SndView` explicitly `retain`s its `scheduledTimer` result.  The
  port code here, written against modern Foundation, did not.

The first fix (this ADR, as originally written) switched
`record:` to `timerWithTimeInterval:` + `addTimer:forMode:`, on the
assumption that the *unscheduled* factory is "never autoreleased on
any Foundation" (the modern Apple documentation).  The assumption is
**false**:

- the 10.6 matrix (unblocked only once the SndKit stream-stop
  deadlock was fixed, ADR 0027) showed the same refcount pattern for
  the *unscheduled* factory: **2** without a drain, **1** after one —
  the pool owns the alloc in both variants, scheduled or not;
- the GNUstep base 1.31.1 source confirms the regime, not just on
  10.6: all three `+timerWithTimeInterval:…` variants are
  `AUTORELEASE(alloc/init)`.  The local harness died with exactly the
  double-release signature there too (segfault in the ARC pool's
  `emptyPool` at the exit drain).

With no retain, *every* Foundation that autoreleases the factory
(10.6, GNUstep 1.31.1) leaves the pool's reference dangling after
`_finishRecording`'s invalidate-then-release: the next pool drain
releases the dead timer — 10.6 traps the smashed CF run loop timer
lock mid-run (the `phases` mode drains every cycle), the no-drain
mode defers the same double free to the exit drain, and GNUstep's
ARC pool segfaults in `emptyPool`.  One bug, three landing sites.

## Decision

`record:` creates the timer with `+[NSTimer
timerWithTimeInterval:...]`, **retains the factory's result
explicitly**, and schedules it with `-[NSRunLoop addTimer:forMode:
NSDefaultRunLoopMode]`.  The `recordTimer` ivar is a true owner in
every Foundation variant:

| factory | addTimer | after create (pool/ivar/run loop) | after invalidate+release | pool drain |
| --- | --- | --- | --- | --- |
| autoreleased | retains | 1/1/1 | pool only | final clean release |
| autoreleased | no retain | 1/1/0 | pool only | final clean release |
| clean | retains | 0/1/1 | 0 | nothing pending |
| clean | no retain | 0/1/0 | 0 | nothing pending |

In each world the pool drain — whenever it happens, every cycle or
only at exit — performs the final, clean release (or releases
nothing); the explicit retain is what makes the pool's pending
release land on a *live* object instead of a dead one.  It is the
1998 house pattern: every other timer site in the tree
(`MiscTapper`, `MiscSoundTracker`, `MiscVolumeMeter`, SndKit's
`SndView`) creates with `[…timerWithTimeInterval:…] retain` +
`addTimer:forMode:` — the unit 1b port code was the one place that
dropped the retain.

`timerWithTimeInterval:` + one `addTimer:` instead of
`scheduledTimerWithTimeInterval:` is kept only for the mode
question: one `addTimer:` in `NSDefaultRunLoopMode` is one run loop
reference and one `invalidate` releases it exactly once; the
`scheduled` variant would bookkeep `kCFRunLoopCommonModes` (firing
during mouse tracking) for a three-second one-shot, and a manual
`stop:` completes the capture regardless.

## Consequences

- Together with ADR 0024 this closes both independent double
  releases the unit 1b recording flow left behind; the
  end-of-recording trap on 10.6 is expected to be gone (both fixes
  are needed — each alone leaves the other's over-release).
- The change sits in the ADR 0015 ported `record:` body — no 1998
  mapping.
- SndKit's `SndStreamArchitectureView` carries the same latent shape
  (a `scheduledTimer` ivar, no `retain`); it is never instantiated by
  the Resound app, so no upstream patch.  Its `dealloc` never
  releases the repeating timer (a leak — refcount-safe); the risk
  would be the timer firing at a dead view, which the app never
  reaches.
- The harness' own probe timer was written with the same broken
  shape (the final-drain confounder of the no-drain runs); it uses
  the same retained pattern.
- Verified on the 10.6 machine once the stream-stop deadlock was
  gone (ADR 0027): the full harness matrix, 10 iterations ×
  {final, phases} × {tone, notone}, all four runs clean; plus the
  local GNUstep gate and the in-app audio test.

## References

- `Source/SoundManager.m` (`record:`)
- `docs/adrs/0024-newsound-ownership-after-handoff.md`
- `docs/adrs/0015-streamrecorder-app-driven-completion.md`
- the 1998 `MiscTapper.m` / `MiscSoundTracker.m` /
  `MiscVolumeMeter.m`: all three timer sites create with
  `[[NSTimer timerWithTimeInterval:…] retain]` +
  `addTimer:forMode:` — the retained factory result is the 1998
  house pattern, which the unit 1b port code was the one place to
  drop (SndKit's `SndView` does the same for its cursor timer)
- GNUstep base 1.31.1 `NSTimer.m` (the `AUTORELEASE`ed factories)
- The 10.6 harness crash report of 2026-12-13 (exact user stack)
