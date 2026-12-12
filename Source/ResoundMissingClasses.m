/*
 ResoundMissingClasses
 The GNUstep port (see docs/RESOUND_SNDKIT_PLAN.md): placeholder
 classes for the classes the converted 1998 main model (Resound.gorm,
 the NSMainNibFile) references that are not linked into the app yet.

 The 1998 main nib instantiates the FileController, the ConsoleManager
  and the SoundManager (all ported), the EditController, the
 InspectorManager, the five inspectors (InfoString/Attributes/Marks/
 Selection/Zoom), the VolumeController and the ModuleController
 (all ported 2026-11-14, the SndKit-leftovers unit - their nine stubs
 were deleted with it), and the PreferencesManager (the
 preferences unit, same day) - with it, every 1998 app class the
 main model instantiates is real, and the five nib-internal names
 below are the only stubs left.  The 1998 Rhapsody nib loader skipped unknown classes: the
 object came up nil, the rest of the model loaded, and the 1998 code
 nil-guards every use.  The GNUstep gorm loader is strict: a class it
 cannot resolve raises and the whole main model fails to load
 (verified: "Unable to find class 'InfoStringInspector'" at first
 launch with NSMainNibFile set).

 These stubs reproduce the 1998 semantics under GNUstep: each blocked
 class name resolves to an inert object, so the main model loads and
 the app comes up with its 1998 main window.  Every send the live
 (ported) code or the 1998 nib wiring makes to a stubbed object is
 swallowed by the resolver below and returns zero - the 1998 code's
 own nil-guards were written for exactly this (a nil object answers
 zero to everything), so the behaviour matches the 1998 no-classes
 variant instead of crashing.  Inherited NSObject behaviour
 (retain/release/dealloc, isKindOfClass:, ...) is untouched: the
 resolver only answers selectors the runtime cannot find.

 The stubs are the nib-level form of the port's standing bridges
 (the id-bridges and protocol bridges the other units use until a
 neighbour lands).  Each stub is deleted with the unit that ports its
 real class - never keep a stub and its real class in the build at
 the same time.  FileController.m imports the 1998
 EditController/PreferencesManager/InspectorManager headers (the 1998
 import block, restored by the file unit); all three are real classes
 in the build now.
*/

#import <Foundation/Foundation.h>

/* The swallow: x0 = 0 reads as nil / NO / 0 / 0.0 for every return
   type, so one IMP serves all.  (Verified on the gnustep-2.2 runtime
   by probe: object returns nil, a BOOL-typed read of the same send
   sees 0, inherited methods are not swallowed.) */
static id ResoundStubSwallow(id self, SEL _cmd)
{
    return nil;
}

/* Register a swallow for any selector the class does not otherwise
   respond to.  Returns NO for selectors the class already implements,
   so normal (inherited) behaviour wins.

   The check is guarded against re-entrancy: the GNU runtime
   resolves a lookup miss inside class_getInstanceMethod by
   invoking +resolveInstanceMethod: again, so the check would
   re-enter this very method and recurse until the stack
   overflows - the app segfaulted at first launch under that
   runtime (a 28,000-frame loop of this check), while the
   identical build runs fine on libobjc2, whose
   class_getInstanceMethod is a plain lookup that never calls
   the resolver.  The nested call answers YES at once, the
   check settles, and the outer call adds the swallow, which
   the runtime's re-lookup after the resolution finds.  Only
   the miss path nests - inherited methods resolve directly -
   so the guard never changes the found / missing decision.
   (The flag is process-wide on purpose: the 1998 nib wiring
   and the module load that hit the stubs are single-threaded
   at startup, and a per-class guard would not shorten the
   code enough to earn its own state.) */
static int resoundStubResolving = 0;
static BOOL ResoundStubResolve(Class theClass, SEL sel)
{
    BOOL found;
    if (resoundStubResolving)
	return YES;
    resoundStubResolving = 1;
    found = class_getInstanceMethod(theClass, sel) != NULL;
    resoundStubResolving = 0;
    if (found)
	return NO;
    class_addMethod(theClass, sel, (IMP) ResoundStubSwallow, "@@:");
    return YES;
}

/* ------------------------------------------------------------------ */

/* Retired with the module unit (Phase 3).  A nib-internal 1998 class
   with no source file in the tree (it appears only in Resound.nib /
   Resound.gorm); the stub stands in for it. */
@interface ModuleControllerInstance : NSObject
@end
@implementation ModuleControllerInstance
+ (BOOL) resolveInstanceMethod:(SEL) sel
{
    return ResoundStubResolve(self, sel);
}
@end

/* The 1998 FileType.subproj error handler (Source/FileType.subproj,
   the defunct legacy file readers).  Its readers were dropped in
   Phase 1 (SndKit's libsndfile readers replaced them), which left the
   main model's ErrorHandler object unresolved in the GNUstep build
   (the GNUmakefile source list deliberately excludes FileType.subproj);
   the stub keeps the model loadable.  The 10.6 xcodeproj compiles the
   real 1998 ErrorHandler.m instead (2026-12-12), so this stub is
   needed by the GNUstep build only. */
@interface ErrorHandler : NSObject
@end
@implementation ErrorHandler
+ (BOOL) resolveInstanceMethod:(SEL) sel
{
    return ResoundStubResolve(self, sel);
}
@end

/* The 1998 Inspector base class: nib-internal (no source file in the
   tree; the 1998 inspectors are listed under it in the nib's class
   table, so the main model's class chain references the name).  The
   five real inspectors landed 2026-11-14 (SndKit-leftovers unit) with
   their 1998 NSObject superclass - the names in the chain resolve to
   the real classes now, but this chain name still must resolve, so the
   stub stays until the main model is re-nibbed without it (as with
   the ErrorHandler below). */
@interface Inspector : NSObject
@end
@implementation Inspector
+ (BOOL) resolveInstanceMethod:(SEL) sel
{
    return ResoundStubResolve(self, sel);
}
@end

/* Nib-internal 1998 instance wrappers (no source file in the tree);
   they appear only in the main model.  Retired with the owning unit
   (the preferences / audio-engine re-nib). */
@interface PreferencesManagerInstance : NSObject
@end
@implementation PreferencesManagerInstance
+ (BOOL) resolveInstanceMethod:(SEL) sel
{
    return ResoundStubResolve(self, sel);
}
@end

@interface SoundManagerInstance : NSObject
@end
@implementation SoundManagerInstance
+ (BOOL) resolveInstanceMethod:(SEL) sel
{
    return ResoundStubResolve(self, sel);
}
@end
