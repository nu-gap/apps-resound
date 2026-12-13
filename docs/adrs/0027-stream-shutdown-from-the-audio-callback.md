# 0027. Shut the stream down from the start/stop thread, never from the audio callback

**Date:** 2026-12-13
**Status:** accepted

## Context

The ten-iteration verification matrix (the `soundmangrace` harness,
run on the 10.6 machine and the GNUstep box) hung deterministically
at the *second* capture: the first record→stop completed, the second
`record:` never returned.  The local gdb backtrace of the hung
process made the mechanism unambiguous:

- the stream's **portaudio callback thread** sat in
  `SndStreamManager processStreamAtTime` → `stopStreaming`, blocked
  on `lockWhenCondition: BG_threadStopped` (the line that waits for
  the start/stop thread to finish);
- the **start/stop thread** sat in `SNDStreamStop` →
  `Pa_CloseStream`, which blocks until the in-flight callback
  returns — i.e. until the thread above does;
- the **main thread** sat in `startStreaming` →
  `lockWhenCondition: BG_hasStarted`: the wedged start/stop thread
  left `bg_active` stuck at `TRUE`, so the next `startStreaming`
  spawned no new thread and waited on a signal that never comes.

The trigger is SndKit's auto-stop: `processStreamAtTime` (itself the
callback) calls `[self stopStreaming]` the moment the last client
leaves the mixer — the exact moment of a capture that ends.  That is
an AB-BA deadlock between the callback thread and the start/stop
thread, on every platform, the first time the last client goes away.

A second, latent defect in the same shutdown path: the delegate
message thread is **one-shot** (`-init` spawns it; it exits after
the first abort).  The start/stop thread's `BG_stopNow` branch
unconditionally runs the abort exchange with that thread and waits
for `BGDM_threadStopped` — after the first stream stop the delegate
thread is gone, so the *second* stop would wedge the start/stop
thread there (leaving `bg_active` stuck for the *third* capture).

The author's own comments state the intended design — the start/stop
thread "watches for a semaphore from the processing thread that it
should be stopped"; the code then bypassed it.  The fix is
`patches/MusicKit-0010-sndstreammanager-callback-stop.diff` (see
`docs/UPSTREAM_PATCHES.md`): the count-0 branch signals `BG_stopNow`
via a `tryLock` and returns; the start/stop thread runs
`Pa_CloseStream` from its own thread, where it is safe; and the
abort exchange with the one-shot delegate thread runs only while
that thread is alive (lock state `BGDM_ready` /
`BGDM_delegateMessageReady`; `-init` marks the lock
`BGDM_threadInactive` when no thread was spawned).  The client-side
shutdown handshake (the per-cycle `SC_disconnecting` check that
removes the client and acks its exit path) is untouched.

## Consequences

- The stream shuts down when the last client leaves and re-arms on
  the next capture: the matrix's ten back-to-back captures all
  complete (no hang, no double stream), on both the 10.6 machine
  and the GNUstep box.  The matrix simultaneously exposed an
  independent app-code double release of the capture timer (10.6
  and the GNUstep base autorelease the `NSTimer` factory; the
  `Source/SoundManager.m` retain, ADR 0025); with that in place
  every one of the four 10-iteration matrix runs exits 0 through
  the final pool drain on 10.6, and the same runs are clean on
  the GNUstep box.
- The `SndStreamManager` state (`bg_active`, `isStopping`, the
  delegate-thread liveness) is consistent across any number of
  stop/start cycles; a third and later recording cannot wedge the
  start/stop thread on the dead delegate thread.
- The `tryLock` (not `lock`) in the callback: if the start/stop
  thread already holds the lock it is mid-stop, so there is nothing
  to signal — and a blocking lock from the callback could wait on
  the very thread that is waiting for the callback.
- Documented, not changed: the client exit path releases
  `managerConnectionLock` without holding it (1998-era quirk); the
  per-cycle ack makes it work, and touching it risks the other
  paths that share the lock.

## References

- `third_party/MusicKit` `SndKit/SndStreamManager.m`
  (`processStreamAtTime`, `streamStartStopThread`,
  `delegateMessageThread:`, `-init`), via
  `patches/MusicKit-0010-sndstreammanager-callback-stop.diff`
- `docs/UPSTREAM_PATCHES.md` (entry 10)
- `docs/adrs/0026-capture-completion-gated-on-capture.md`
