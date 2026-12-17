# 0030. The 10.6 module line: native bundle targets and a runtime NIB ladder

**Date:** 2026-12-17
**Status:** accepted

## Context

The module line of the 10.6 port (ADR 0020 on the GNUstep side; ADR 0022
for the app) had to adapt the ten module projects in
`Source/Modules/<Mod>/<Mod>-on-10.4.xcodeproj` (the 2004 conversions of
the 1998 `.pbproj`s).  Three properties of the 1998 artifacts forced the
design:

- The 1998 modules were Jam builds (`Makefile`, `bundle.make`):
  `PBXBundleTarget` with a Rez phase, `BUNDLE_EXTENSION = rmod` (the
  app's `loadModules` filters on `.rmod`), no Info file of any kind in
  the module directory or the built bundle (the shipped `Channel.rmod`
  is `Channel`, `Resources`, `stamp.make`).
- The module was never self-contained: its Jam link allowed undefined
  symbols, resolved at load time from the host's flat namespace — the
  `Module`/`ModuleController`/`ModuleSound` base classes compiled into
  the app, SndKit, and the nib loader.
- The 1998 panel load is the legacy *class* method
  `+[NSBundle loadNibNamed:owner:]`, which 10.6.8 resolves against the
  owner's class's bundle (probe-verified: there is no instance method;
  lproj-placed and root-placed NIBs load identically).

On xcodebuild 3.2.6 this surfaced, step by step: "Jam is deprecated and
has been removed; targets that use Jam must be upgraded to native
targets"; then native targets without a `productType` refuse to build;
then the module compile could not resolve `<SndKit/SndKit.h>` although
the identical Frameworks-phase configuration resolves it for the
application target (3.2.6 does not propagate a bundle target's
Frameworks phase to the compiler's or the linker's search paths); then
the module's port-added `#import "ResoundNibs.h"` had no search path;
and finally `[NSBundle principalClass]` returns nil without an
`Info.plist`.

## Decision

- Convert all ten targets to `PBXNativeTarget` with
  `productType = com.apple.product-type.bundle`; remove the (empty)
  Rez phase.  The 1998 target display name (`FFT (Bundle)`) and
  `PRODUCT_NAME` stay, so the product is still `<Mod>.rmod` with
  executable `<Mod>`, matching `CFBundleExecutable`.
- Each module gains an `Info.plist` file
  (`<Mod>-Info.plist`) selected via `INFOPLIST_FILE`, holding the
  1998 `productSettingsXML` keys plus the module class as
  `NSPrincipalClass` (nine are `<Mod>Module`; the EchoChamber class
  carries no suffix) — what the 1998 Info lacked and 10.6 does not
  infer (the app precedent: `Resound.app-Info.plist`; the build log
  shows the file through `builtin-infoPlistUtility`, renamed into
  `Contents/`).  The `productSettingsXML` stays in the project file;
  with `INFOPLIST_FILE` set it is not used.
- The seven panel modules bundle their `.10.6.nib` re-saves and drop
  the 1998 NIB from the `Resources` phase.  The 1998 container
  (`classes.nib`/`objects.nib` directory) predates Interface Builder
  2.0, and xcodebuild's `StripNIB` step runs `ibtool --strip` over it,
  failing the build ("please upgrade this document to at least
  Interface Builder 2.0"); IB 2.0 keyed archives are copied without a
  strip step.  The 1998 file stays byte-identical in the source tree
  and the project navigator (ADR 0003) and is simply not shipped in
  the 10.6 bundle — the app bundle already makes exactly this choice
  (its `Resources` phase carries only the 13 `.10.6` re-saves), which
  ADR 0022 anticipates for the module NIBs.
- SndKit and MKPerformSndMIDI: file references to the in-tree MusicKit
  builds (the same sources the app links) plus explicit
  `FRAMEWORK_SEARCH_PATHS` for the in-tree `build/Deployment`
  directory (the 1998 implicit framework search, made explicit where
  3.2.6 does not derive it) - for the *compile* only.
  `OTHER_LDFLAGS = "-undefined dynamic_lookup"` and nothing else: the
  1998 module Makefiles carry a `FRAMEWORK_PATHS` search line but no
  framework linkage of their own, Jam linked in the flat namespace,
  and every symbol (SndKit, the host base classes) resolved at load
  time from the host.  3.2.6's `-undefined dynamic_lookup` is the
  direct mapping of that contract, and the built rmod references
  `libSystem` only.  Linking the frameworks would be wrong, not just
  redundant: the in-tree framework binaries carry the 2005 MusicKit
  `INSTALL_PATH` as install name (`/Library/Frameworks/.../Versions/
  5.6`), a location this machine never had, so dyld refuses the rmod
  at `dlopen`; and even a satisfiable install name would load a
  second `Snd` class into a process that already runs the host's
  embedded copy (the class duplication the flat namespace exists to
  prevent; the app links both frameworks, so a loadable module must
  take them from the host, 1998 style).
- `HEADER_SEARCH_PATHS = "$(SRCROOT)/../.."` so the port-added
  `#import "ResoundNibs.h"` resolves against the app's `Source/`
  (1998 imported nothing of the app's; the mapping is documented,
  ADR 0003).
- The module projects set no `RESOUND_NIB_VERSION` (they do not compile
  `ResoundNibs.m`).  The version ladder of ADR 0022 is therefore
  resolved at *runtime* for the module line: the app's `ResoundNibs`
  (built with the define) checks the owner's bundle —
  `bundleForClass:` of the owner's class, i.e. the module bundle — for
  the `<name>.10.6` variant and falls back to the 1998 name.  This
  supersedes ADR 0022's compile-time selection for the 10.6 module
  line only; the app keeps the compile-time mechanism.

## Consequences

- All ten modules build clean on 10.6.8 after a full `rm -rf` of the
  module `build` dirs: ten `BUILD SUCCEEDED` (verified 2026-12-17).
  The rmod carries the modern `Contents/MacOS|Resources` layout with
  the `Info.plist` in `Contents/`, the seven panel NIBs in
  `Resources/` (the 1998 NIBs absent), and no framework references
  (`otool -L` = `libSystem` only); `NSBundle`
  `initWithPath`/`principalClass`/`pathForResource` all resolve it
  (the lprobe precedent).  The `modprobe` run over all ten: every
  bundle loads, every `principalClass` resolves and instantiates, the
  menu-node tree walks (Channel 7, Math 7, Filter 4, WaveBuilder 4,
  the rest 2 nodes), and the seven panel NIBs all resolve to the
  `.10.6` variant and load - `MODPROBE RUN DONE fails=0` (the three
  panel-less modules exercise the node tree only; the only stderr is
  the harmless headless `NSAutoreleaseNoPool` noise).
- 10.6 verification of the module contract is a headless `modprobe`
  (a minimal host: the SndKit + MKPerformSndMIDI frameworks, the
  `Module*` base classes, `ResoundNibs`, the 1998 `fft.c`): bundle →
  `principalClass` → `init` → `getModuleMenuNode` walk → `ResoundNibs`
  load of the panel NIB, per rmod.  The frameworks' 1998 install
  names point at a `/Library/Frameworks` location the machine does
  not have, so the probe works on copies (`/tmp`): the install names
  and SndKit's own reference to MKPerformSndMIDI (MusicKit's SndKit
  links it; the other direction does not exist) are rewritten with
  `install_name_tool` in the copies; the in-tree originals stay
  untouched - they are what the app's embed phase (ADR 0023) rewrites
  into the app bundle.
- The rmod only loads into a host providing the module base classes
  (the app; `modprobe`), exactly the 1998 flat-namespace contract.
- Until a second module project variant lands, the projects keep their
  1998 names (`-on-10.4.xcodeproj`), per ADR 0022's naming rule.
