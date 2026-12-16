# 0028. The agent working tree lives in the compat rootfs, not in /tmp

**Date:** 2026-12-16
**Status:** accepted

## Context

The agent box is a NextBSD 27 ARM64 VM under UTM, with the Devuan
"excalibur" compat root at `/compat/linux` (chrooted; everything
built runs in it, because the userland has no compiler toolchain).
The rootfs is a plain directory on the NextBSD disk, and the
userland home (`/Local/Users/opencode`) and the rootfs home
(`/home/opencode`) are two different directories.

The agent working tree had lived in `/tmp` (the userland
`/private/tmp`, which the rootfs sees through nullfs as its own
`/tmp` — the one directory both sides share), bridged into the
userland home through three symlinks (`opencode`, `tmp-mac`,
`Development`).

On 2026-12-15 a box rebuild wiped the NextBSD `private/tmp` dataset
while leaving the rest of the disk alone: home under `/Local` and
the rootfs sit on separate ZFS datasets (verified: `df` shows
`NextBSD/private/tmp` distinct from `NextBSD/Local` and the ROOT
dataset that holds `/compat/linux`) and both survived intact.  The
agent's entire working set died with the dataset: the GNUstep
prefix (hours of source rebuild), the built repository, the 8377
channel files, the in-root recipes, the gate shim.  Recovery that
morning ran from the Pi backup tars and re-verified build + gate
before any port work could resume.  The dataset separation is
precisely what let `/tmp` die while the box kept running — and
what makes the rootfs home the durable home for the tree.

Two secondary costs of the same layout: the symlinks made the
agent session and a user-facing `opencode` session in `/tmp`
silently share one tree, one `opencode.json`, and one 8377 port;
and every absolute path in the documentation carried `/tmp`,
hiding the volatility.  (This supersedes the layout AGENTS.md
documented in `c1b9087` — the `/tmp` bridge; that record was never
an ADR, only build guidance.)

The box also wedged opencode's linuxulator futex that day;
Joe Maloney fixed it upstream in NextBSD and the rebuild picked
up the fix, so the plain TUI works again.  That is a separate
matter and not part of this decision.

## Decision

Move the whole agent working tree into the rootfs home
`/home/opencode`, and remove the three home symlinks:

- `Development/apps-resound` — the repository clone (built
  in-tree, as before);
- `gnustep` — the GNUstep prefix; its `GNUstep.conf` and the
  in-root recipes address the new path (the prefix libraries
  carry no rpath, so only the exported environment variables
  changed);
- `tmp-mac` — the 10.6 channel files;
- `build-vm.sh`, `gate-vm.sh`, `chan-vm.sh`, `needs.sh`,
  `audio-node-shim.{c,so}` + `shim.map` — the in-root recipes,
  the prefix-closure checker, and the no-device gate shim.

`/tmp` returns to plain scratch space.  The rootfs `opencode`
account has the same uid (5002) as the userland user, so files
cross the boundary without chown.  The 8377 channel clients are
unaffected (they pull by host:port; only the served directory
moved).  AGENTS.md documents the layout; a user-facing
`opencode` session can keep a familiar path with a single
`.zshrc` alias.

## Consequences

- The agent world now sits where the 12-15 rebuild did not
  reach: the tree, the prefix, the channel files, and the
  gate-isolation edits in `/etc` persist, and a plain reboot is
  a no-op for the agent.
- A full box rebuild (a fresh image) still wipes the whole
  disk.  The disaster-recovery source is therefore unchanged:
  the tar pair on the Pi
  (`~/opencode-backups/vm-nextbsd-20261215/`) plus a fresh
  clone.  After the flip the home tars are re-cut at the new
  paths, so a restore is a plain untar, one `needs.sh` closure
  check, and one SndKit rebuild; the pre-move copies still work
  with a single `GNUstep.conf` sed.
- The tree no longer appears under the userland home: a
  user-facing `opencode` session starts from the
  `/compat/linux/...` path (or the alias).  Accepted trade:
  durability over a familiar layout.
- The user's own recovery of a user-facing desktop in `/tmp`
  (the `lars` account, the X server, the GNUstepSecure5001
  runtime, and its own copy of the tree) deliberately stays
  where it is.  The flip — removing the symlinks, moving the
  8377 serve directory, cleaning `/tmp` — is a single
  user-approved step and waits for the user's live session to
  end.
- Gate isolation is unchanged in principle (only the shim path
  moved); the alsa edits in `/etc` already persist across
  reboots, a property the gate now relies on.

## References

- `AGENTS.md` (Building locally; The macOS 10.6 line; Gotchas)
- `docs/GNUSTEP_BUILD.md` (in-root recipes, no-device isolation)
- Pi: `~/opencode-backups/vm-nextbsd-20261215/` (the recovery
  tars)
