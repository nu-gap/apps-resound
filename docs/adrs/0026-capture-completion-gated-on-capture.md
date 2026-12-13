# 0026. Complete a running capture when playback finishes: gate on the capture, not the flag

**Date:** 2026-12-13
**Status:** accepted

## Context

The 10.6 verification matrix (the `soundmangrace` harness, ten
iterations, alternating variant A — the tone finishes *before* the
recording — and variant C — the tone finishes *during* it, the user's
real flow — open a sound, then record) showed the third facet of the
end-of-recording behaviour:

- In variant C the tone's `didPlay:` (the 1998 body, kept verbatim:
  it resets `playing`/`recording`/`paused`) fires while the three-
  second capture is still running.  The port's `_finishRecording`
  (unit 1b, ADR 0015) gates on that user-facing flag:
  `if (!recording) return;` — so when the duration timer fires a
  second later it is a **no-op**: the capture is never read back,
  never handed off, the temp file is never removed, the recorder
  keeps capturing, and the `recorder`/`recordTimer`/`newSound` ivars
  stay live (the matrix log: five `capture handed off: 0` iterations,
  all of them C; the exit state with all three ivars non-nil).
- 1998 had the same `didPlay:` (byte-identical in the archive) and
  the same flag-clearing, but its completion was the SoundKit
  buffer-full **auto-stop** — an event that never consulted the flag;
  its `didRecord:` handoff ran unconditionally, so the capture was
  never lost there.  The flag gate is a port invention (ADR 0015's
  idempotency) that silently changed the 1998 outcome for exactly the
  flow the user runs.
- SndKit has no buffer-full auto-stop (ADR 0015), so an unfinished
  capture runs **forever**: it also poisons a follow-up `record:`
  (the new capture runs alongside the stale one, whose late timer
  then completes *it* early).

## Decision

The completion gate is the **capture itself**, not the flag, in two
places (both in the ADR 0015 ported body — no 1998 mapping; the
1998 `didPlay:` stays byte-identical):

- `_finishRecording` gates on `recorder != nil` (a capture in
  progress) instead of `recording`: the timer completes the capture
  even when `didPlay:` cleared the flag (the 1998 outcome), and a
  late one-shot timer or a second `stop:` after a completed capture
  finds no recorder and is still a no-op (the ADR 0015 idempotency).
- `record:` completes any in-progress capture (`_finishRecording`)
  before starting the new one — in 1998 the flag guard was enough
  because the legacy SoundKit stopped its capture on its own; here
  the stale capture would otherwise keep running alongside the new
  one.  (`stopRecording` can block up to 30 s flushing, so this costs
  at most that in the rare re-record-during-flush case; with the
  three-second duration the window is seconds, not minutes.)

## Consequences

- Variant C behaves like 1998 again: the capture completes on the
  duration timer and lands in the sound table even though the tone
  ended first; nothing keeps capturing silently.
- The harness' final-mode runs (one pool for the whole ten-iteration
  run — a stress the app's per-cycle pool draining never imposes) no
  longer accumulate abandoned-capture state, which is what kept
  landing stale entries on the final drain.
- Together with ADR 0024 (the `newSound` double release) and ADR
  0025 (the timer's 10.6 autorelease double release), the recording
  end of life is refcount-clean in every drain order and no capture
  is lost; the 10.6 matrix is the verification of the whole set.

## References

- `Source/SoundManager.m` (`record:`, `_finishRecording`; the 1998
  `didPlay:` unchanged)
- The 1998 archive's `SoundManager.m` (`didPlay:` byte-identical;
  `didRecord:`'s unconditional handoff)
- `docs/adrs/0025-record-timer-scheduling-on-106.md`
- `docs/adrs/0024-newsound-ownership-after-handoff.md`
- `docs/adrs/0015-streamrecorder-app-driven-completion.md`
