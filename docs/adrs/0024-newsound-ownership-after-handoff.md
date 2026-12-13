# 0024. Nil `newSound` after the recording handoff

**Date:** 2026-12-13
**Status:** accepted

## Context

The 10.6 machine crashed when a recording session ended: the stack
ended in a CoreFoundation trap, `CFRelease` inside
`__CFRunLoopTimerDeallocate`, reached from
`-[SoundManager _finishRecording]` (the capture timer's
`invalidate`/`release`).  (The standalone timer lifecycle — schedule →
fire → invalidate → release, no SndKit — runs clean on 10.6; read
hastily that looked like a cleared suspect, and the `newSound` over-
release below was the first one found.  The timer is **also** a
culprit: ADR 0025.  A clean no-pool run proves little, because both
defects only trap once the autorelease pool drains.)

A headless harness (`soundmangrace` on the 10.6 machine: the ported
`SoundManager`, real SndKit, real microphone; the console/file/view
UI half faked to mirror the app's wiring) reproduced the crash, and
CF-level probes localised it: the autorelease pool contained a pending
release of the **handed-off capture sound** (`objc: FREED(id): message
release sent to freed object`), and the crash site then wandered
between the pool drain, `SoundManager`'s dealloc, and the timer's
CF dealloc depending on heap state — the signature of one
over-release with cascading corruption.

The over-release: `_finishRecording` (unit 1b, ADR 0015) does
`[newSound release]; newSound = recorded;` and then
`[fileController newRecordedSound: [newSound autorelease]]`.  The
`recorded` Snd's only `+1` (the alloc) is consumed by the autorelease,
and the fileController's soundTable entry retains it — the real owner.
After the handoff, the SoundManager's `newSound` ivar is a
**non-owning pointer**.  The `dealloc` added in unit 1b (the 1998
`SoundManager` had **no** dealloc — verified against the archive; in
1998 the dangling pointer was never released, so the 1998 app stayed
refcount-correct) then releases that pointer a second time once the
soundTable has released the sound — a double-free that 1998 Rhapsody
tolerated and 10.6's objc/CF trap on.

## Decision

After the handoff, the SoundManager **cedes ownership and nils
`newSound`**: in `_finishRecording` and in the vestigial 1998
`didRecord:` (Snd never sends it, but it keeps the same ownership
semantics should it ever fire), `newSound = nil` follows the
`newRecordedSound:` handoff.  The existing `dealloc`
`[newSound release]` is unchanged and now always safe: it releases
either the capture token of a `record:` that never completed (which
the SoundManager still owns) or nil.

## Consequences

- The one line added to the 1998 `didRecord:` body is a documented
  mapping under ADR 0003; the `_finishRecording` change is port code.
- The app no longer double-frees the capture sound at teardown (or on
  the next handoff in a long session).  **Correction:** the
  `__CFRunLoopTimerDeallocate` trap the user saw was **not** this bug
  — the capture duration timer was a second, independent double
  release (ADR 0025).  Both fixes are required; each alone leaves the
  other's over-release to corrupt the heap.
- No behaviour change for the working flows: `newSound` is only read
  in the handoff paths and `dealloc` afterwards, and the console meter
  keeps its own pointer.

## References

- `Source/SoundManager.m` (`_finishRecording`, `didRecord:`, `dealloc`)
- The 1998 archive's `SoundManager.m` (no dealloc; the identical
  `didRecord:` handoff)
- `docs/adrs/0015-streamrecorder-app-driven-completion.md`
- `docs/adrs/0003-byte-identical-1998-sources.md`
