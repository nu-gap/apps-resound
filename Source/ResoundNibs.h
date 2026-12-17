/* ResoundNibs.h
 *
 * Platform-aware NIB loading for Resound.
 *
 * The 1998-era OpenStep/Rhapsody .nib files cannot be loaded by the GNUstep
 * runtime, so every .nib in this tree has a converted .gorm partner
 * (produced with gormtool, gnustep/apps-gorm branch OPENSTEP_nib_support)
 * that the runtime GSGormLoader can read.  The original .nib folders stay
 * in place as the migration source; they will stepwise be re-saved as
 * modern NIBs, at which point both platforms load the same name again.
 *
 * Call sites therefore pass the LOGICAL nib name (no extension):
 *
 *     [ResoundNibs loadNibNamed:@"Console" owner:self];
 *
 * The helper resolves that to the physical resource per platform:
 *   - GNUstep : "Console"   (the GSModelLoaderFactory tries every
 *                   supported type and finds Console.gorm)
 *   - native  : "Console.<version>.nib" - the Interface Builder
 *                   re-save for the build's macOS version
 *                   (RESOUND_NIB_VERSION, set per xcodeproj, ADR
 *                   0022) - if the bundle the load reads from
 *                   carries it (the owner's class's bundle; for a
 *                   module panel load, the module bundle); else
 *                   "Console.nib" (the 1998 file, the original
 *                   behaviour - loads for the NIBs without
 *                   OpenStep-only objects, see ResoundNibs.m)
 *
 * When a particular nib is migrated to a modern re-saved NIB, only the
 * resolution in ResoundNibs.m changes - not the call sites.
 *
 * Part of the Resound GNUstep port; see docs/RESOUND_SNDKIT_PLAN.md
 * (NIB migration section).
 */

#import <Foundation/Foundation.h>

@interface ResoundNibs : NSObject

/* Load the nib with the given logical name (without extension).
   Identical semantics to [NSBundle loadNibNamed:owner:] - the legacy
   class method that resolves against the owner's class's bundle
   (the module bundle for a module panel load; nil owner: the main
   bundle), reading the resource name this class resolves per
   platform. */
+ (BOOL) loadNibNamed: (NSString *)name
		 owner: (id)owner;

/* The physical resource name (with extension where needed) for the
   logical nib name on this platform, in the bundle context the load
   runs in: on native, the versioned-variant presence check is looked
   up in the owner's class's bundle (nil owner: the main bundle) -
   the same bundle the load reads from.  The single place where the
   per-platform resolution - and any future re-nib ladder - lives. */
+ (NSString *) nibResourceNamed: (NSString *)name
		 owner: (id)owner;

/* The main-bundle variant (owner nil): the app's own nibs, and the
   resoundnib tool's probe of the app bundle's gorms. */
+ (NSString *) nibResourceNamed: (NSString *)name;

/* Re-attach the image resources the .gorm conversion dropped.
   gormtool had no Resources/ beside the 1998 .nib folders, so every
   NSNibCustomResource image reference became the GNUstep placeholder
   image.  The original TIFFs are in the bundle's Resources/.  Walk
   the app's loaded windows and replace placeholders with the named
   images the 1998 nibs referenced (Console transport button states,
   the Module/error icons, the main model's About panel).  Idempotent;
   runs automatically after loadNibNamed:owner: and is also called
   from FileController's launch path for the main model, which
   NSApplicationMain loads directly.  GNUstep gorm compensation only;
   a no-op on native builds (where the nib carries its own images). */
+ (void) restoreNibImages;

/* Number of placeholder images still attached to controls in the
   app's loaded windows (0 = restored; used by the test tools). */
+ (NSUInteger) placeholderImageCount;

@end
