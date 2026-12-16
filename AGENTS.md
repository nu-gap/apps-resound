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

## Building locally (this box: a NextBSD 27 ARM64 VM under UTM)

The agent box is a NextBSD 27 ARM64 VM (macOS-like userland, home
`/Local/Users/opencode`, no `/home`, no native compiler toolchain).
`opencode` runs natively in the userland (a linux ELF through the
Linuxulator — the v2 background-service futex bug was fixed upstream
in NextBSD, so the plain TUI works; no `--standalone` workaround).
Everything *built* — the GNUstep build, the test tools, the 8377
channel server, xvfb — runs in the Devuan 6 "excalibur" compat root
`/compat/linux` (glibc 2.41; the CI system-dependency set, see
`docs/GNUSTEP_BUILD.md`, is installed there; `opencode` is in
`wheel`/`admin`, root via `sudo -S`).

The working tree lives **inside the rootfs** (ADR 0028): the root
is a directory on the NextBSD disk, on the ZFS dataset the 12-15
box rebuild left intact (`/Local` and the rootfs both survived;
the `private/tmp` dataset — what `/tmp` is — went with the rebuild
and took the old `/tmp` tree with it).  Nothing the agent needs
is in `/tmp` any more (plain scratch space).  The paths:

- `/home/opencode/Development/apps-resound` — the repo (userland
  view: `/compat/linux/home/opencode/Development/apps-resound`)
- `/home/opencode/gnustep` — the GNUstep prefix (libobjc2,
  gnustep-make, base 1.31.1, gui 0.32, SndKit + MKPerformSndMIDI
  built with MusicKit-0010; its `GNUstep.conf` addresses
  `/home/opencode/gnustep`)
- `/home/opencode/tmp-mac` — the 10.6 channel files
- `/home/opencode/{build,gate,chan}-vm.sh`, `needs.sh`,
  `audio-node-shim.{c,so}` + `shim.map` — the in-root recipes, the
  prefix-closure checker and the gate shim

(The rootfs `opencode` user is the same uid 5002 as the userland
user, so files made on one side are usable on the other.  No home
symlinks exist any more — the tree is reached via `/compat/linux/...`.)

Disaster recovery (a full box rebuild, not a reboot): the home tars
`~/opencode/prefix-backup.tar.gz` + `channel-backup.tar.gz` plus a
fresh clone — a copy of both is kept on the Pi under
`~/opencode-backups/` (refresh them after big prefix/channel
changes).

In-root recipes (they source the prefix `GNUstep.sh`, export
`GNUSTEP_CONFIG_FILE` + `LD_LIBRARY_PATH` — the prefix libraries have
no rpath and resolve only through the environment — then work in the
repo), invoked from the NextBSD side:

    echo <pw> | sudo -S chroot /compat/linux \
      /bin/bash /home/opencode/build-vm.sh

- `build-vm.sh` — `make -f GNUmakefile`, in-tree: Resound.app + obj/.
  Prerequisite: the SndKit chain in the prefix
  (`third_party/build-sndkit.sh`, idempotent, in-root).
- `gate-vm.sh` — `make -C test` + the ten module builds, then the
  six tools: `sndsmoke`, `resoundio`, `resoundmodule` (all ten
  modules, fatal like CI), `resoundnib --check` headless;
  `resoundaudio`, `resoundnib --load` and the `resoundmenu` probe
  under xvfb, with the no-device isolation below.
- `chan-vm.sh` — the 8377 channel server (in-root python3, serving
  `/home/opencode/tmp-mac`).
- `./Resound.app/Resound` needs a display — the user-facing desktop
  path (NextBSD GNUstep via pkg) is separate work; the agent builds
  and gates headless in the root.

**No-device isolation for the gate.**  The UTM guest has a virtual
soundcard: its `/dev/dsp` + `/dev/mixer*` nodes live in the rootfs's
shared `/dev`, and the alsa config (`/etc/alsa/conf.d` symlinks the
`50-oss` fragment; a hand-written `/etc/asound.conf` routes the
default to it) would hand PortAudio a working device and switch
`resoundaudio` to the with-device branch CI (no runner device) never
exercises.  `gate-vm.sh` therefore neutralises both sides,
reversibly:

- `LD_PRELOAD=/home/opencode/audio-node-shim.so` (built from
  `audio-node-shim.c` + `shim.map` beside it) makes the gate
  processes see no audio nodes.  The version tags in `shim.map` must
  match the callers' references (libasound and PortAudio reference
  `open@GLIBC_2.17` / `fopen@GLIBC_2.17`): glibc versioned symbols
  only bind to definitions carrying the same tag, and callers built
  with LFS go through `open64`/`fopen` internally.
- `/etc/asound.conf` is renamed `.gate-disabled`, and
  `/etc/alsa/conf.d/50-oss.conf` (a `libasound2-plugins` symlink)
  replaced by an empty file — `pcm.oss` must not be openable, or the
  phantom survives (a missing fragment file kills the whole config
  load, which makes `Pa_Initialize` fail outright).
- If a process in the root should use the UTM card again (e.g. a
  user-facing app run), restore both; a PortAudio-only client still
  gets the card through the OSS hostapi either way.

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
  source changes go over the 8377 channel — an in-root
  `python3 -m http.server 8377` on the agent box serving
  `/home/opencode/tmp-mac` (start it with
  `/home/opencode/chan-vm.sh`), and the machine curls the files in.
  The ssh helpers (`macssh.py` text, `macbin.py` raw bytes — they
  carry the machine credentials, so never copy them into the
  repository) live in `/home/opencode/tmp-mac` (pending-work notes:
  `NOTES.md` there); if the server is not running (it is a process
  and dies with the box — the files do not need recovering), start
  it:

  ```sh
  nohup sh -c 'echo <pw> | sudo -S chroot /compat/linux \
    /bin/bash /home/opencode/chan-vm.sh' >/dev/null 2>&1 &
  ```

  (NextBSD has no bash binary, only /bin/sh — use sh on the
  userland side; /bin/bash is only inside the compat root.)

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
- The prefix was built on a Debian **bookworm** system, so its
  libraries NEED bookworm-versioned runtimes (ICU 72, ffmpeg 5.1:
  avcodec59/avutil57/avformat59/swresample4/swscale6, libao4).  The
  compat root is trixie (ICU 76, ffmpeg 7): the bookworm versions are
  installed side-by-side from the Debian bookworm archive, which stays
  in `/etc/apt/sources.list.d/bookworm-debian.list`.  Verify the
  closure with `/home/opencode/needs.sh`; a bare `ldd` additionally
  lists the prefix-internal libraries (base/gui/objc) — those resolve
  only through `LD_LIBRARY_PATH`, which is the intended no-rpath
  design, not a problem.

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
