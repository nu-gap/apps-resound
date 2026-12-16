# 0029. Re-attach the gorm-dropped images at runtime

**Date:** 2026-12-16
**Status:** accepted

## Context

The 1998 NIBs reference their TIFFs through `NSCustomResource`
(`NSNibCustomResource`) objects.  When `gormtool` converted them to
`.gorm` (ADR 0008), the 1998 `.nib` folders carried no sibling
`Resources/` directory, so the converter could not materialise those
references and dropped them.  The four affected gorm twins are:

- `Console.gorm` — the four transport button cells in the control
  matrix (normal and alternate state images);
- `Module.gorm` — the 52×52 `Resound` icon on the loading panel;
- `error.gorm` — the 52×52 `Resound` icon on the error window;
- `Resound.gorm` — the 500×300 `ResoundInfo` image in the About
  panel.

At runtime the lost references surface as the GNUstep `"GNUstep"`
placeholder image: the console buttons draw placeholder blobs and the
About panel is empty.  The original TIFFs are in `Resources/` (and
the built app bundle), and the 1998 nibs (plus the `*.10.6.nib`
designable twins) carry the exact image names and placements.

Re-running `gormtool` is not an option on the agent box (the
`apps-gorm` branch tool is not built here, and a regenerated corpus
would also drag in the pending `Gorm-0002` re-conversion decision).
Editing the committed `.gorm` archives by hand would violate their
deterministic-generation lineage.

## Decision

Re-attach the images at runtime, in the port's own loader, leaving
the `.gorm` archives and the 1998 sources untouched:

- `Source/ResoundNibs.{h,m}` gains `+restoreNibImages` and
  `+placeholderImageCount`.  The restoration walks every window in
  `[NSApp windows]` and replaces `NSImage`s named `"GNUstep"` on the
  matched controls with the TIFF-derived images the 1998 nibs
  referenced:
  - `Console`: `NSButtonCell`s of the `NSMatrix`, by cell tag:
    `0` = `NotRecording`/`Recording`, `1` = `NotPlaying`/`Playing`,
    `2` = `NotStopped`/`Stopped`, `3` = `PauseOff`/`PauseOn`
    (image / alternate image);
  - `NSImageView` with a 52×52 frame = `Resound` (`Module` and
    `error`);
  - `NSImageView` with a 500×300 frame = `ResoundInfo` (`Resound`
    About panel).
  It is idempotent (already-restored images are not placeholders) and
  compiled only under `GNUSTEP`; native builds keep their nib-carried
  images and see no-ops.
- Image lookup tries `[NSImage imageNamed:]` first, then walks
  `[NSBundle allBundles]` with `pathForImageResource:` and loads the
  TIFF through `initByReferencingFile:` + `setName:` (the app's main
  bundle is `Resound.app`; test tools register the repo's `Resources`
  directory or the app bundle explicitly).
- The restoration runs automatically after every successful
  `+loadNibNamed:owner:` (`Console`, `Module`, `error` all load
  through it) and from `FileController`'s
  `applicationDidFinishLaunching:` for the main model, which
  `NSApplicationMain` loads directly without `ResoundNibs`.
- `test/resoundnib --load` runs the same restoration step and asserts
  that no placeholder remains and the expected named images sit on the
  expected geometry for those four gorms; `test/resoundmenu` asserts
  after the launch path that no placeholder remains anywhere.

## Consequences

- The four affected UIs render the 1998 TIFFs: the console transport
  buttons show their real play/record/stop/pause states, the Module
  loading and error windows carry the `Resound` icon, and the About
  panel shows `ResoundInfo`.
- The `.gorm` corpus stays byte-identical; the fix is a small
  GNUstep-only compensation in the port loader, retired if the nibs
  are ever re-saved with embedded image resources (the lookup simply
  finds no placeholders then).
- The mapping is keyed by the 1998 nib's own geometry, tags and image
  names; the 10.6 nibs remain the reference for the same references.
- `resoundnib --load` (local, display) changed from a crash-only load
  gate into an image-restoration assertion; `--check` stays headless
  and unchanged.
- Resolves the "known cosmetic gap" recorded in ADR 0008's
  consequences and in `docs/RESOUND_SNDKIT_PLAN.md` (NIB migration
  notes).

## References

- `docs/adrs/0008-convert-nibs-to-gorm.md`
- `Source/ResoundNibs.{h,m}`, `Source/FileController.m`
- `Source/Console.10.6.nib/designable.nib`,
  `Source/Module.10.6.nib/designable.nib`,
  `Source/Resound.10.6.nib/designable.nib`,
  `Source/FileType.subproj/error.nib/Resound.tiff`
- `test/resoundnib.m`, `test/resoundmenu.m`
