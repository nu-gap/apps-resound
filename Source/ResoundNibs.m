/* ResoundNibs.m
 *
 * Platform-aware NIB loading for Resound - see ResoundNibs.h.
 *
 * The GNUstep define is supplied by gnustep-config --objc-flags on the
 * GNUstep toolchain and is absent from native Apple builds, which is
 * exactly the split the ladder needs:
 *
 *   re-saved .10.6 nib  ----+
 *                           +--  the same logical name at every
 *   1998 .nib (fallback) ---+     call site
 *   converted .gorm (GNUstep)  ---+
 *
 * The 1998 folder, the .10.6 folder and the .gorm folder sit side by
 * side in the tree (Source/Console.nib + Source/Console.10.6.nib +
 * Console.gorm); the Makefile / xcodeproj pick what the bundle
 * carries per platform.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "ResoundNibs.h"

@implementation ResoundNibs

+ (BOOL) loadNibNamed: (NSString *)name
		 owner: (id)owner
{
	return [NSBundle loadNibNamed: [self nibResourceNamed: name]
	   owner: owner];
}

+ (NSString *) nibResourceNamed: (NSString *)name
{
#ifdef GNUSTEP
	/* GNUstep cannot read the 1998 typed-stream .nib; the converted
	   .gorm (same logical name) does.  Passing the name without an
	   extension makes the GSModelLoaderFactory try every supported
	   type, which is also what will happen when a future modern
	   re-nib under the same name replaces the .gorm. */
	return name;
#else
	/* Native (Rhapsody / Cocoa): the 1998 typed-stream .nib still
	   loads, but only for the nine NIBs that contain no
	   OpenStep-only objects - the four carrying NSIBOutletConnector
	   (a class the modern runtime does not have) throw
	   NSArchiverArchiveInconsistency.  The Interface Builder (10.6)
	   re-saves fix all of them; they sit in the bundle under the
	   suffixed name.  Prefer the re-saved NIB when the bundle
	   carries it, fall back to the 1998 name (the original
	   behaviour) when it does not.  The 10.6 loader resolves both
	   with and without the explicit .nib extension, and reads both
	   the 1998 two-file directory and the re-saved keyed one. */
	{
		NSString *resaved = [NSString stringWithFormat: @"%@.10.6", name];
		if ([[NSBundle mainBundle] pathForResource: resaved ofType: @"nib"])
			return [NSString stringWithFormat: @"%@.10.6.nib", name];
		return [name stringByAppendingPathExtension: @"nib"];
	}
#endif
}

@end
