# 0034. Move the GNUstep stack pin to the 2026-11-28/29 coordinated
# release tags

**Date:** 2026-12-23
**Status:** accepted
**Supersedes:** nothing wholesale - it replaces the five bare-commit
stack pins with four release tags plus one kept commit pin, and bumps
the `GNUSTEP_STACK_REV` counter ADR 0010 introduced.

## Context

The CI builds its hermetic GNUstep stack from five pinned refs
(`.github/workflows/build.yml`).  When the port's CI was set up, the
refs were the bare commits of the then-current GNUstep trees; the four
gnustep components (tools-make, libs-base, libs-gui, libs-back) were
pinned to commits from late July 2026, and libobjc2 to a commit from
the same period.  Nothing in this project *requires* any particular
commit of the GNUstep stack - the app, SndKit and the test tools
compile and run against whatever the gate accepts - so the pins are a
choice of *which* state to build, and the choice has two properties
worth keeping:

- **Reproducibility.**  The build must land on the same tree on every
  run, whatever the current upstream `HEAD` is.  This rules out
  building against `HEAD` (a moving target: an unrelated upstream
  commit would turn the fatal gate red with nothing in this repo to
  change).  A pinned ref - commit or tag - is what makes the stack
  deterministic, and it is what the `actions/cache` key
  (`GNUSTEP_STACK_REV`) is designed around.
- **Traceability / reviewability.**  A *named release tag* is a state
  the maintainers cut and shipped; a bare commit is a snapshot nobody
  named.  Where a release exists at or after our pin, preferring the
  tag means we build on a reviewed, shipped state (and inherit every
  fix the release contains) rather than on some anonymous point of the
  history.

On 2026-11-28/29 the gnustep organization cut a coordinated release of
its significant components, each marked by a tag in its own
repository:

| component    | tag             | commit              | date       |
|--------------|-----------------|---------------------|------------|
| tools-make   | `make-2_9_4`    | `14b3387a` | 2026-11-28 |
| libs-base    | `base-1_32_0`   | `15dd3752e` | 2026-11-29 |
| libs-gui     | `gui-0_33_0`    | `0f05c42f4` | 2026-11-29 |
| libs-back    | `back-0_33_0`   | `6e815e92`  | 2026-11-29 |

On the build VM I compared each tag against the commit it currently
replaces:

- All four release tags are **newer** than the commits they replace
  (each released commit is an ancestor of the respective tag), so
  moving to the tag is a forward move that keeps everything we had and
  adds the release's contents.  The tags are a little under two months
  ahead of the commits (the commits are from late July 2026, the tags
  from late November 2026).
- **libobjc2** is the exception: its latest release, `v2.3`
  (`e877e782`), is from **2025-09-16** and *predates* the commit we
  pin (`c9f4002a`, 2026-07-26), which sits **44 commits past the
  release**.  Moving libobjc2 to `v2.3` would be a *backwards* move
  (dropping a year of runtime development), so libobjc2 keeps its
  commit pin.

The determinism patch `GNUstep-0003` (the `.gorm` serialization
fix, ADR 0011) was re-verified against the `gui-0_33_0` tree: it
applies cleanly, so no patch rework is needed for the move.

## Decision

Pin the four gnustep components to their **2026-11-28/29 release
tags** and keep libobjc2 at its current **commit**.  Bump
`GNUSTEP_STACK_REV` to `"6"` (clang job) / `"g6"` (gcc job) so the
`actions/cache` key changes and CI rebuilds the stack from the new
refs.  Continue to refuse a bare-`HEAD` build: the pin is what makes
the stack reproducible, and a release tag is the best *kind* of pin
where one exists at or after the commit we already use.

Concretely:

- `.github/workflows/build.yml`: `fetch`/`cd` for tools-make,
  libs-base, libs-gui and libs-back move to `make-2_9_4`,
  `base-1_32_0`, `gui-0_33_0` and `back-0_33_0` in **both** jobs;
  libobjc2 is unchanged; `GNUSTEP_STACK_REV` becomes `"6"`/`"g6"`; the
  `fetch` comment now says the ref may be a tag.
- `docs/GNUSTEP_BUILD.md`, `docs/UPSTREAM_PATCHES.md` and `AGENTS.md`
  describe the new refs.
- No change to the app, SndKit, or the test tools; no new or reworked
  port patch.

## Verification

The full CI-equivalent gate was run against a prefix built from the
new refs on the Debian-13 ARM64 build VM (2026-12-23): the whole stack
built from the four release tags plus the libobjc2 commit, the SndKit
chain rebuilt on top, and the app / ten modules / test tools
recompiled, then the complete gate - **all green**: app build, the ten
modules plus the installed-plist cleanliness check, `sndsmoke`,
`resoundio`, `resoundnib --check`, `resoundmodule` 10/10 (including
the Mix pasteboard/DSP case), `bundlemini --check` (10 bundles, 0
violations), `resoundmenu` 3/3, `resoundwalk` (rc=0, 11 groups), and
`resoundaudio` (0 failures, the with-device branch).  This is exactly
the stack the CI will build at `GNUSTEP_STACK_REV=6`.

## Consequences

- The next CI run rebuilds the hermetic stack from the release tags
  (~20-30 min, uncached at the new rev); the SndKit frameworks and the
  app are rebuilt against it.
- We now build on the maintainers' shipped 1.32/0.33 base/gui rather
  than on anonymous mid-history commits, which is easier to reason
  about and to cite, and picks up every fix the release contains.
- libobjc2 remains deliberately at a commit, with a comment in the
  workflow explaining that its release predates the pin.
