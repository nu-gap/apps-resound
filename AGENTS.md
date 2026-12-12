# AGENTS.md

Working guidance for OpenCode sessions in this repository.

## What this is

Resound 3.0 — Sean Luke's 1998 Rhapsody sound editor, preserved by the
New GNUstep Application Project (nu-gap).  On the `gnustep-port` branch
an active port is in progress: the defunct `SoundKit` framework is
replaced by SndKit, Project Builder by a gnustep-make `GNUmakefile`,
and the 1998 `.nib` interfaces by converted `.gorm` archives.

The repository root **is** the application directory (the canonical
GNUstep app layout):

- `Source/` — the ported 1998 code, plus the per-OS
  `Resound-on-10.x.xcodeproj` line and the 1998 `Build` script
- `Resources/` — the 14 `.nib`/`.gorm` pairs (the 13 of the 1998
  `GLOBAL_RESOURCES`, plus `error`, which the 1998 bundle shipped
  outside the Makefile), the 30 TIFFs, `Documentation/` and the
  1998-reference `Info-nextstep.plist`
- `Resound.app/`, `obj/` — in-tree build output (git-ignored)
- `original-archive/` — the 1998 source tarball: the ground truth
- `third_party/MusicKit/` — pinned git submodule (the SndKit source);
  `third_party/build-sndkit.sh` builds + installs it
- `patches/` — port patches for the pinned third-party code
- `test/` — the test tools (`sndsmoke`, `resoundio`, `resoundnib`,
  `resoundaudio`, `resoundmodule`, `resoundmenu`) + `Tone.wav`
- `docs/` — `RESOUND_SNDKIT_PLAN.md` (port checklist),
  `GNUSTEP_BUILD.md` (every build recipe), `UPSTREAM_PATCHES.md`
  (diagnosis per patch), `README_SCREENSHOT.md`, `adrs/`

## Invariants — do not break

- `original-archive/` stays byte-identical, and the 1998 files may
  deviate from it only through **documented mappings** (ADR 0003).
  Never "modernise" 1998 code; behavioural fixes go into new port
  code or into `patches/` against the pinned submodule.
- Never commit `opencode.json`, and never a `third_party/MusicKit`
  pointer change.  After building the submodule, its working tree shows
  the applied patches plus build artifacts — expected; keep it out of
  commits (pristine again: `git -C third_party/MusicKit checkout -- .
  && git -C third_party/MusicKit clean -fdx`).
- Never `git push`.  The user pushes from their own terminal; this box
  cannot (GitHub SSH key is rejected).
- Work in small units, each verified by build/tests before committing
  (ADR 0004): one commit per verified unit.

## Building locally (this aarch64 box)

`docs/GNUSTEP_BUILD.md` documents the reference environment (a Gershwin
`/System` install); on this box the same stack (gnustep-make, base
1.31.1, gui 0.32, libobjc2, plus installed SndKit/MKPerformSndMIDI)
lives in a hermetic prefix:

```sh
. /home/lars/opencode/gnustep/share/GNUstep/Makefiles/GNUstep.sh
export GNUSTEP_CONFIG_FILE=/home/lars/opencode/gnustep/etc/GNUstep/GNUstep.conf
make -f GNUmakefile            # in-tree: Resound.app + obj/
```

- Prerequisite: the SndKit chain in the prefix
  (`third_party/build-sndkit.sh`, idempotent).
- `make -C test` builds the tools; run them with
  `LD_LIBRARY_PATH=/home/lars/opencode/gnustep/lib`.
  `sndsmoke`, `resoundio`, `resoundmodule`, `resoundnib --check` run
  headless; `resoundaudio` and `resoundnib --load` need a display
  (xvfb).
- `./Resound.app/Resound` needs a display.

## CI (`.github/workflows/build.yml`)

- ubuntu-24.04, two jobs (clang + gcc/GNU-runtime), each building the
  GNUstep stack **from source** into a hermetic prefix — the apt
  GNUstep is built against GCC's libobjc and cannot be used.  Pins are
  cached via `GNUSTEP_STACK_REV`; bump it when the pinned commits or
  the `patches/GNUstep-*.diff` change.
- Fatal gates: sndsmoke, resoundio, app build, all ten module builds +
  the `resoundmodule` contract, the `resoundmenu` probes (3 retries
  each), `resoundaudio` (3 retries, xvfb + openbox), `resoundnib
  --check`.
- Non-fatal: the 10 s launch check, and the screenshot capture, which
  publishes to the `screenshot` branch the README links (excluded from
  the push trigger).  A changed UI updates the published shot on the
  next CI run — never capture it by hand.

## The macOS 10.6 line

- `Source/Resound-on-10.4.xcodeproj` (per-OS variants) builds the same
  ObjC tree; the 10.6 Interface-Builder re-saves (`Source/*.10.6.nib`)
  are chosen at compile time by `RESOUND_NIB_VERSION`, with the 1998
  nib name as runtime fallback (ADR 0022).  The app bundle is
  self-contained — frameworks embedded, `@executable_path`-anchored
  install names (ADR 0023) — so the launch recipe is simply:

  ```sh
  open Source/.build/Deployment/Resound.app
  ```

- The 10.6.8 machine: `opencode@192.168.2.180`, a late-2011
  MacBook (its `uname -m` says x86_64 and that is normal — do
  not doubt it).  Xcode 3.2.6 / gcc 4.2.1; the checkout is
  `~/work/resound-1998`.  **The machine has no git binary**:
  source changes go over the 8377 channel — a
  `python3 -m http.server 8377` serving `/home/lars/tmp-mac/`,
  and the Mac curls the files in.  The ssh helpers (`macssh.py`
  text, `macbin.py` raw bytes — they carry the machine
  credentials, so never copy them into the repository) live in
  `/home/lars/tmp-mac/` (pending-work notes: `NOTES.md` there);
  after a reboot of this box, restart the server:

  ```sh
  cd /home/lars/tmp-mac && nohup python3 -m http.server 8377 \
    --bind 0.0.0.0 >/dev/null 2>&1 &
  ```
- **Never inline `$VAR` or `~` in remote commands** — the ssh layer
  rewrites them; serve a script file instead and run it.
- gcc 4.2 ObjC is C89: no in-`for` declarations, no `+new`, no
  `objc_setInstanceVariable` (write through
  `class_getInstanceVariable` + `ivar_getOffset`).  The frameworks are
  i386-only, so a bare `gcc` compile needs `-arch i386`.
- The build line `error: '…/Source/build' is not a directory` is a
  known cosmetic quirk, not a failure — do not chase it (it cannot be
  silenced without renaming the 1998 `Build` script, ADR 0003).
- After a build, LaunchServices may have cached the bundle in its
  mid-build state (xcodebuild empties the bundle during the build, and
  the bundle root's mtime never changes afterwards): the symptom is
  "executable missing / cannot be opened" although the binary is
  fine.  The embed postbuild phase re-registers the bundle
  (`lsregister -f`) for exactly this reason.

## Gotchas

- The 1998 multi-argument declaration style compiles to selectors that
  do not look like their spelling (the recorded-record selector is
  `record:::::`).  When new code must call one of these, resolve the
  method via `class_copyMethodList` and call it through the IMP — do
  not re-derive the spelling by hand.
- The 1998 idioms emit `-Wmissing-selector-name` under modern clang;
  this is deliberate (the runtime selectors are preserved exactly) —
  do not "fix" the warning by renaming.
- The 30 TIFFs are looked up by extensionless name at runtime; a
  missing copy in the bundle's `Resources/` fails **silently** —
  invisible icons, no error.
- The xcodeproj prebuild skips the SndKit rebuild when the
  materialized `SndKitConfig.h` is unchanged (`.built` sentinel).  A
  source-only MusicKit change (a new `patches/MusicKit-*.diff`, a
  submodule bump) therefore keeps the stale frameworks — rebuild them
  explicitly after touching MusicKit.

## Documentation and ADRs

- Docs stay within 80 columns.
- Important decisions become a new ADR in `docs/adrs/` (the number
  continues the chronological sequence; supersede, never delete — the
  shape and index live in `docs/adrs/README.md`).
- Every patch in `patches/` has a diagnosis section in
  `docs/UPSTREAM_PATCHES.md`; new patches get one.

## Reporting to the user

- The user works in German; report in informal „du", in short
  responses, and verify claims against the machine/CI rather than
  re-asserting earlier conclusions.
