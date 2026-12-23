# Architecture decision records

The decisions behind the GNUstep port, one record each.  Every ADR follows
the same shape: the context that forced the choice, the decision made, the
consequences the project now lives with, and pointers to where the full
evidence sits in the rest of the documentation.

The numbers are the **order the decisions were made**, not a ranking.
Statuses: **accepted** (in force) and **proposed** (documented intent; the
decision is still open).  Superseded records would be marked **superseded
by NNNN** rather than deleted.

| ADR | Decision | Status |
|---|---|---|
| [0001](0001-replace-soundkit-with-sndkit.md) | Replace the defunct SoundKit with SndKit (Option B, full migration) | accepted |
| [0002](0002-pin-sndkit-to-git-tip.md) | Pin SndKit to the recent git tip, as the `third_party/MusicKit` submodule | accepted |
| [0003](0003-byte-identical-1998-sources.md) | Keep the 1998 sources byte-identical except for documented mappings | accepted |
| [0004](0004-unit-based-port.md) | Port unit by unit, each unit small and build-verified | accepted |
| [0005](0005-gnustep-make-gnumakefile.md) | Build with a gnustep-make `GNUmakefile`; the repository root is the application directory | accepted |
| [0006](0006-hermetic-ci-gnustep-stack.md) | CI builds a hermetic GNUstep stack from source (the Gershwin reference commits) | accepted |
| [0007](0007-fatal-headless-gates.md) | Three fatal headless gates in CI (`sndsmoke`, `resoundio`, `resoundnib --check`) | accepted |
| [0008](0008-convert-nibs-to-gorm.md) | Convert every NIB to `.gorm`; keep the 1998 folders side by side | accepted |
| [0009](0009-platform-aware-nib-loading.md) | Load nibs by logical name, resolving per platform (`ResoundNibs`) | accepted |
| [0010](0010-port-patches-for-pinned-deps.md) | Carry small port patches against the pinned dependencies (the closed-without-merging rule is refined by 0033: it applies where the port needs the change - G3; a patch nothing in the port triggers is retired) | accepted (refined by 0033) |
| [0011](0011-deterministic-gorm-conversion.md) | Make the `.gorm` conversion deterministic (runtime serialization + converter walk) | accepted |
| [0012](0012-main-menu-renamed-to-nsmenu.md) | Rename the legacy main menu to `NSMenu` on conversion | accepted |
| [0013](0013-native-soundfile-readers.md) | Read sound files with the native SndKit/libsndfile readers, not the legacy readers | accepted |
| [0014](0014-writer-format-guard.md) | Normalize to 16-bit before writing (the writer-format guard) | accepted |
| [0015](0015-streamrecorder-app-driven-completion.md) | Record through `SndStreamRecorder`, with app-driven completion | accepted |
| [0016](0016-stub-unknown-model-classes.md) | Stub the classes the 1998 main model instantiates | accepted |
| [0017](0017-apache2-for-project-content.md) | Apache-2.0 for the project's own content; the 1998 components keep their notices | accepted |
| [0018](0018-ci-screenshot-scene-and-publish.md) | The README screenshot: a staged whole-screen CI scene, published to a `screenshot` branch | accepted |
| [0019](0019-module-dsp-architecture.md) | Module DSP architecture: real-time Audio Units, retained offline processing | **proposed** |
| [0020](0020-module-bundle-build.md) | Module builds: gnustep-make bundles with an explicit `NSPrincipalClass`; the 1998 no-modules switch restored to its shipped state | accepted |
| [0021](0021-openstep-string-encoding-per-system-version.md) | Decode the reader's strings per the archive's system version (1000+: UTF-8 with per-string NEXTSTEP fallback; below: NEXTSTEP only) | accepted |
| [0022](0022-per-os-nib-version-ladder.md) | Per-OS NIB selection: one shared source tree, per-OS xcodeproj variants, the NIB version a build uses chosen at compile time (`RESOUND_NIB_VERSION`) | accepted |
| [0023](0023-frameworks-in-the-app-bundle.md) | Frameworks in the app bundle, per OS line: macOS embeds them in `Contents/Frameworks` with rewritten install names (double-click works); GNUstep keeps the single-prefix story; 1998 unchanged | accepted |
| [0024](0024-newsound-ownership-after-handoff.md) | Nil `SoundManager`'s `newSound` after the recording handoff (the port's new dealloc double-released the handed-off sound; 1998 had no dealloc) | accepted |
| [0025](0025-record-timer-scheduling-on-106.md) | Retain the capture timer: 10.6 *and* GNUstep base autorelease every `timerWithTimeInterval:` variant (scheduled or not) — without the retain the pool's pending release double-frees the timer after `_finishRecording` (the user's exact end-of-recording trap) | accepted |
| [0026](0026-capture-completion-gated-on-capture.md) | Gate capture completion on the recorder, not the `recording` flag (the 1998 `didPlay:` clears the flag mid-capture; 1998's buffer-full auto-stop never consulted it — the capture was silently lost) | accepted |
| [0027](0027-stream-shutdown-from-the-audio-callback.md) | Shut the stream down from the start/stop thread, never from the audio callback (SndKit's count-0 auto-stop called `stopStreaming` from its own callback — a guaranteed AB-BA deadlock that wedged every later capture; upstream patch MusicKit-0010) | accepted |
| [0028](0028-agent-tree-in-the-compat-rootfs.md) | The agent working tree lives in the compat rootfs (`/home/opencode`), not in `/tmp` (a 12-15 rebuild wiped the `private/tmp` dataset and the whole working set with it; the rootfs home is on the NextBSD disk and persists) | accepted |
| [0029](0029-runtime-re-attach-gorm-images.md) | Re-attach the gorm-dropped images at runtime in `ResoundNibs` (Console transport states, Module/error `Resound`, About `ResoundInfo`); the `.gorm` archives stay untouched | accepted |
| [0030](0030-module-106-native-bundle-targets.md) | The 10.6 module line: ten native bundle targets (`rmod`, explicit `NSPrincipalClass` via a per-module `Info.plist`); the 1998 pre-IB-2 NIBs stay in the tree but out of the 10.6 bundle; host-provided classes stay a load-time contract; the module NIB ladder resolves at runtime (supersedes ADR 0022's compile-time selection for the module line) | accepted |
| [0031](0031-module-load-guard-and-trace.md) | Module load: the 1998 uninitialised `moduleController` read (a real latent defect); the guard was tried and is **reverted** (the 2026-12-19 CI segfault - the install tips the crash in the corrupted-heap windows where the unassisted 1998 code completes), the load-sequence trace was built, tested and rejected, and the 2026-12-17 five-and-five corruption is settled as the base `NSDirectoryEnumerator` (branch 1: the enumeration split - the fix, a GNUstep Base change, is in progress) | accepted (guard reverted; the mechanism verdict is superseded by ADR 0032) |
| [0032](0032-module-identifier-collision.md) | Module bundles: the 2026-12-17 red was the 10.6 `-Info.plist` files (ADR 0030) picked up by gnustep-make's plist auto-detection and plmerge'd into the GNUstep `Info-gnustep.plist` with their shared empty `CFBundleIdentifier`, which the pinned base's `NSBundle` deduplicates into five-pair object sharing (the base's unguarded dealloc removal is the enabler, recorded not patched); the ten module GNUmakefiles suppress the auto-detected dependency, restoring the 85-green four-key plist | accepted |
| [0033](0033-retire-gnustep-0002-pasteboard-retain.md) | GNUstep-0002 (libs-gui #1029, the pasteboard wrapper retain) is retired: the thread's reproducer was buggy client code (rfm), the audit found no compiled path that holds a wrapper across a pool drain (Fred's first branch is false), and the full gate against a no-patch stack is green (his second branch not established) - the patch protects code the port does not have; GNUstep-0003 stays (ADR 0011) | accepted |
| [0034](0034-gnustep-stack-release-tags.md) | Move the GNUstep stack pin to the 2026-11-28/29 coordinated release tags (`make-2_9_4`, `base-1_32_0`, `gui-0_33_0`, `back-0_33_0`) - a forward move that keeps everything the old commits had and adds the release's contents; libobjc2 keeps its commit pin (its `v2.3` release predates the pin); never bare `HEAD` (a moving target would turn the fatal gate red with nothing in-repo to change) | accepted |

## How the ADRs relate to the other documents

- `../RESOUND_SNDKIT_PLAN.md` — the audio-migration plan: the context and
  the phase structure ADRs 0001, 0002, 0013, 0014, 0015, and 0019 were
  made in; its NIB section is the home of ADRs 0008, 0009, 0022, and
  0029; it keeps the granular status, the ADRs keep the decisions.
- `../GNUSTEP_BUILD.md` — the build system, the CI, and the file-by-file
  source classification behind ADRs 0003, 0005, 0006, and 0007.
- `../UPSTREAM_PATCHES.md` — the full patch records (symptom, explanation,
  diff, upstream status) behind ADRs 0010, 0011, and 0012.
- `../README_SCREENSHOT.md` — the screenshot pipeline behind ADR 0018.
- `../AGENTS.md` — the agent-box layout and in-root recipes behind
  ADR 0028.

A new ADR gets the next number whenever a new decision of this kind is
made — a replacement framework, a build-system change, a CI gate, a
forced mapping admitted into the 1998 sources, or an open question that
blocks a phase (and gets its status updated when it resolves).
