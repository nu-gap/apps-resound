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
  `resoundaudio`, `resoundmodule`, `resoundmenu`, plus the
  module-load diagnostics `resoundwalk` and `bundlemini`) +
  `Tone.wav`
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

## Building locally (the agent box is read-only; the build machine is the VM)

The agent box is a NextBSD 27 ARM64 VM under UTM (macOS-like
userland, home `/Local/Users/opencode`, no `/home`, no native
compiler toolchain).  `opencode` runs natively in the userland (a
linux ELF through the Linuxulator — the v2 background-service futex
bug was fixed upstream in NextBSD, so the plain TUI works; no
`--standalone` workaround).  Its Devuan 6 compat root
`/compat/linux` is **dead** (2026-12-20: orphaned limbo directory
entries; the chroot no longer works and nothing gets built
there).  The working tree lives on the NextBSD disk (ADR 0028) and
is still *visible* from the userland through `/compat/linux/...` —
the repo is worked there, but every build and test runs on the
build VM below.

**The build VM** (user-provisioned 2026-12-20/21): a Debian 13
(trixie) ARM64 VM, `opencode@192.168.178.185`, home
`/home/opencode`:

- `~/resound` — the repository checkout (kept current from the
  agent-box tree by `git diff <base>..HEAD` + `git apply`, then
  rebuilt); its `third_party/MusicKit` working tree carries the
  applied `patches/MusicKit-*.diff` plus build artifacts after a
  SndKit build — expected, never committed (pristine again: `git -C
  third_party/MusicKit checkout -- . && git -C third_party/MusicKit
  clean -fdx`).
- `~/gnustep` — the GNUstep prefix, built from the
  `~/gnustep-sources/<name>-<ref>/` trees at the CI's pinned refs
  (tools-make `make-2_9_4`, libs-back `back-0_33_0`, libs-base
  `base-1_32_0`, libs-gui `gui-0_33_0` — the 2026-11-28/29 release
  tags; libobjc2 `c9f4002a…` stays a commit pin, its `v2.3` release
  predates it — ADR 0034) plus the SndKit + MKPerformSndMIDI chain
  (`third_party/build-sndkit.sh`, idempotent).  Its `GNUstep.conf`
  addresses `~/gnustep`.
- `~/exp/` — probe and gate logs.
- `~/vm-gate-full.sh` — the full CI-equivalent gate: app build,
  the ten modules + an installed-plist cleanliness check,
  `make -C test`, then `sndsmoke`, `resoundio`, `resoundnib
  --check`, `resoundmodule` ×10, `bundlemini --check` (ADR 0032),
  `resoundmenu` ×3, `resoundwalk` (non-fatal record) and
  `resoundaudio` — the display steps under `xvfb-run -a` +
  openbox.  Run it after any change that should be trusted:
  `ssh opencode@192.168.178.185 'bash ~/vm-gate-full.sh'`.
- The VM carries a virtual sound card (two ALSA devices):
  `resoundaudio` runs the **with-device** branch there — the
  branch CI (no runner device) never exercises — so the VM is
  also that branch's coverage.  No device shim needed.

The run boilerplate (what `vm-gate-full.sh` sources; the prefix
libraries have no rpath and resolve only through the environment):

    export HOME=/home/opencode
    export GNUSTEP_CONFIG_FILE=$HOME/gnustep/etc/GNUstep/GNUstep.conf
    . $HOME/gnustep/share/GNUstep/Makefiles/GNUstep.sh
    export LD_LIBRARY_PATH=$HOME/gnustep/lib
    export GNUSTEP_INSTALLATION_DOMAIN=SYSTEM
    cd $HOME/resound

(a fresh shell has no pre-existing `LD_LIBRARY_PATH`;
`vm-gate-full.sh` appends one if there is one).

`~/resound/Resound.app/Resound` needs a display (xvfb above);
the user-facing desktop path is separate work.  Access: plain
`ssh opencode@192.168.178.185` from the userland; root via `sudo`
(the password lives in `~/vm-pw` **on the VM** — never echo it,
never copy it into the repository).  **Never inline `$VAR` or `~`
in remote commands** — the ssh layer rewrites them; serve a
script file instead and run it.

The gate runs the device-present reality: the VM's virtual sound
card is *wanted* (the with-device branch is what the VM adds over
CI).  The agent-box no-device shim (`audio-node-shim.so`, the
`/etc/asound.conf` rename) was a recipe for the dead rootfs and is
gone with it.

## CI (`.github/workflows/build.yml`)

- ubuntu-24.04, two jobs (clang + gcc/GNU-runtime), each building the
  GNUstep stack **from source** into a hermetic prefix — the apt
  GNUstep is built against GCC's libobjc and cannot be used.  Pins are
  cached via `GNUSTEP_STACK_REV`; bump it when the pinned commits or
  the `patches/GNUstep-*.diff` change.
- Fatal gates: sndsmoke, resoundio, app build, all ten module builds +
  the `resoundmodule` contract, the bundle-identity probe
  (`bundlemini --check`, ADR 0032 — headless, no retry), the
  `resoundmenu` probes (3 retries each), `resoundaudio` (3 retries,
  xvfb + openbox), `resoundnib --check`.
- Non-fatal: the module-load walk (`resoundwalk` + `walkin`, the
  ADR 0031 standing instrument — the full layer record in every
  run's log), the 10 s launch check, and the screenshot capture,
  which publishes to the `screenshot` branch the README links
  (excluded from the push trigger).  A changed UI updates the
  published shot on the next CI run — never capture it by hand.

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
  source changes go over the 8377 channel — a `python3 -m
  http.server 8377` serving the channel files, and the machine
  curls the files in.  **Status: offline** (2026-12-21): the
  channel server ran in the dead compat root, so neither 10.6
  target is reachable from the agent box until the channel is
  re-provisioned (user); the in-repo xcodeproj/gorm work is
  unaffected and stays buildable on the 10.6 side.
  The ssh helpers (`macssh.py` text, `macbin.py` raw bytes — they
  carry the machine credentials, so never copy them into the
  repository) live in the channel tree (`/home/opencode/tmp-mac` in
  the dead rootfs; the channel files themselves are plain files and
  need no recovering) — the pending-work notes are `NOTES.md`
  there.  The former start recipe was an in-root
  `python3 -m http.server 8377` (`chan-vm.sh`); with the rootfs
  dead it cannot run, and the re-provisioned channel (wherever the
  server ends up) gets its recipe here.

  The channel clients hardcode the agent host — retarget it on a
  LAN change (192.168.2.171 while at home; it moves on travel).
- The 10.6.8 UTM VM: `opencode@192.168.2.130`
  (`VirtualSnowLeopard.local`), the same old-ssh login as the MBP;
  it is an OpenCore hackintosh that **crashes from time to time** —
  treat it as flaky hardware: re-check reachability before each
  session, retry transfers (the channel pulls are idempotent), and
  never park durable state on it.  The physical MBP stays in
  Hamburg until Friday, then the 10.6 work moves to this VM.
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
- The build-VM prefix was built on **trixie** (Debian 13), so its
  libraries NEED the trixie runtimes present there — and a prefix
  rebuilt on another release would move with the host, so any such
  rebuild gets an `ldd` closure check in the VM first.  A bare
  `ldd` additionally lists the prefix-internal libraries
  (base/gui/objc): those resolve only through `LD_LIBRARY_PATH`,
  the intended no-rpath design, not a problem.  (The
  bookworm-built agent-box prefix, which needed bookworm sonames
  side-by-side in the trixie root, is gone with the dead rootfs.)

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
