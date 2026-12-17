/* ResoundNibs.m
 *
 * Platform-aware NIB loading for Resound - see ResoundNibs.h.
 *
 * The GNUstep define is supplied by gnustep-config --objc-flags on the
 * GNUstep toolchain and is absent from native Apple builds, which is
 * exactly the split the ladder needs:
 *
 *   re-saved .<version> nib  --+
 *                              +--  the same logical name at every
 *   1998 .nib (fallback) -----+    call site
 *   converted .gorm (GNUstep)  ---+
 *
 * The 1998 folder, the versioned re-save folder and the .gorm folder
 * sit side by side in the tree (Source/Console.nib +
 * Source/Console.10.6.nib + Console.gorm); the Makefile / xcodeproj
 * pick what the bundle carries per platform.
 *
 * The re-save version is a compile-time choice per ADR 0022: every
 * macOS-targeting xcodeproj variant defines RESOUND_NIB_VERSION
 * ("10.6" here); a native build without the define is the 1998-era
 * original and uses the unversioned name.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <string.h>

#import "ResoundNibs.h"

#ifdef GNUSTEP
/* The four image-bearing gorm twins: their 1998 nibs referenced the
   TIFFs through NSNibCustomResource, which the conversion to .gorm
   could not resolve (the 1998 nib folders carry no Resources/).  The
   converted archives therefore hold the GNUstep placeholder image.
   The original asset names and geometry, from the 1998 nibs:
     Console.gorm  NSMatrix transport buttons, tags 0..3:
                   NotRecording/Recording, NotPlaying/Playing,
                   NotStopped/Stopped, PauseOff/PauseOn
     Module.gorm   Loading panel NSImageView (52x52): Resound
     error.gorm    error window NSImageView (52x52): Resound
     Resound.gorm  About panel NSImageView (500x300): ResoundInfo
   The values are re-attached to the live objects by logical name
   after load; the converted archives stay untouched. */

static BOOL
placeholderImage(NSImage *image)
{
	return image != nil && [[image name] isEqualToString: @"GNUstep"];
}

/* [NSImage imageNamed:] consults the process's main bundle only.  In
   the app that is Resound.app; in test tools that load the app bundle
   or a Resources directory explicitly, the bundle is registered in
   -allBundles instead, so fall back to it there. */
static NSImage *
namedImage(NSString *name)
{
	NSImage *image = [NSImage imageNamed: name];

	if (image != nil)
		return image;
	{
		NSEnumerator *en = [[NSBundle allBundles] objectEnumerator];
		NSBundle *bundle;

		while ((bundle = [en nextObject]) != nil)
			{
			NSString *path = [bundle pathForImageResource: name];

			if ([path length] != 0)
				{
				image = [[NSImage alloc] initByReferencingFile: path];
				if (image != nil)
					{
					[image setName: name];
					return [image autorelease];
					}
				}
			}
	}
	return nil;
}

static void
restoreImagesInView(NSView *view)
{
	if (view == nil)
		return;

	if ([view isKindOfClass: [NSImageView class]])
		{
		NSImageView *imageView = (NSImageView *) view;

		if (placeholderImage([imageView image]))
			{
			NSSize size = [imageView frame].size;
			NSString *name = nil;

			if (size.width == 500.0 && size.height == 300.0)
				name = @"ResoundInfo";
			else if (size.width == 52.0 && size.height == 52.0)
				name = @"Resound";
			if (name != nil)
				{
				NSImage *image = namedImage(name);

				if (image != nil)
					[imageView setImage: image];
				}
			}
		}
	else if ([view isKindOfClass: [NSMatrix class]])
		{
		NSMatrix *matrix = (NSMatrix *) view;
		NSEnumerator *en = [[matrix cells] objectEnumerator];
		id c;

		while ((c = [en nextObject]) != nil)
			{
			NSButtonCell *cell;
			NSString *normalName = nil;
			NSString *alternateName = nil;

			if (![c isKindOfClass: [NSButtonCell class]])
				continue;
			cell = (NSButtonCell *) c;
			if (!placeholderImage([cell image])
			    && !placeholderImage([cell alternateImage]))
				continue;
			switch ([cell tag])
				{
				case 0:
					normalName = @"NotRecording";
					alternateName = @"Recording";
					break;
				case 1:
					normalName = @"NotPlaying";
					alternateName = @"Playing";
					break;
				case 2:
					normalName = @"NotStopped";
					alternateName = @"Stopped";
					break;
				case 3:
					normalName = @"PauseOff";
					alternateName = @"PauseOn";
					break;
				default:
					break;
				}
			if (normalName != nil && alternateName != nil)
				{
				NSImage *normal = namedImage(normalName);
				NSImage *alternate = namedImage(alternateName);

				if (normal != nil && alternate != nil)
					{
					[cell setImage: normal];
					[cell setAlternateImage: alternate];
					[matrix updateCell: cell];
					}
				}
			}
		}

	{
		NSEnumerator *en = [[view subviews] objectEnumerator];
		NSView *sub;

		while ((sub = [en nextObject]) != nil)
			restoreImagesInView(sub);
	}
}

static NSUInteger
placeholdersInView(NSView *view)
{
	NSUInteger count = 0;

	if (view == nil)
		return 0;
	if ([view isKindOfClass: [NSImageView class]])
		{
		if (placeholderImage([(NSImageView *) view image]))
			count++;
		}
	else if ([view isKindOfClass: [NSMatrix class]])
		{
		NSEnumerator *en = [[(NSMatrix *) view cells] objectEnumerator];
		id c;

		while ((c = [en nextObject]) != nil)
			{
			if ([c isKindOfClass: [NSButtonCell class]])
				{
				if (placeholderImage([(NSButtonCell *) c image]))
					count++;
				if (placeholderImage([(NSButtonCell *) c
						alternateImage]))
					count++;
				}
			}
		}
	{
		NSEnumerator *en = [[view subviews] objectEnumerator];
		NSView *sub;

		while ((sub = [en nextObject]) != nil)
			count += placeholdersInView(sub);
	}
	return count;
}
#endif

@implementation ResoundNibs

+ (BOOL) loadNibNamed: (NSString *)name
		 owner: (id)owner
{
	BOOL loaded = [NSBundle loadNibNamed: [self nibResourceNamed: name
								       owner: owner]
				       owner: owner];

#ifdef GNUSTEP
	if (loaded)
		[self restoreNibImages];
#endif
	return loaded;
}

+ (void) restoreNibImages
{
#ifdef GNUSTEP
	NSEnumerator *en = [[NSApp windows] objectEnumerator];
	NSWindow *window;

	while ((window = [en nextObject]) != nil)
		restoreImagesInView([window contentView]);
#endif
}

+ (NSUInteger) placeholderImageCount
{
#ifdef GNUSTEP
	NSUInteger count = 0;
	NSEnumerator *en = [[NSApp windows] objectEnumerator];
	NSWindow *window;

	while ((window = [en nextObject]) != nil)
		count += placeholdersInView([window contentView]);
	return count;
#else
	return 0;
#endif
}

+ (NSString *) nibResourceNamed: (NSString *)name
{
	/* No owner: the main-bundle context - the app's own nibs, and
	   the resoundnib tool's probe of the app bundle's gorms.  The
	   load call passes its owner (the module case). */
	return [self nibResourceNamed: name owner: nil];
}

+ (NSString *) nibResourceNamed: (NSString *)name
		 owner: (id)owner
{
#ifdef GNUSTEP
	/* GNUstep cannot read the 1998 typed-stream .nib; the converted
	   .gorm (same logical name) does.  Passing the name without an
	   extension makes the GSModelLoaderFactory try every supported
	   type, which is also what will happen when a future modern
	   re-nib under the same name replaces the .gorm.  The owner is
	   ignored here: the GNUstep class method (NSBundleAdditions)
	   resolves the name against the owner's class's bundle itself,
	   then the main bundle. */
	return name;
#else
	/* Native (Rhapsody / Cocoa): the 1998 typed-stream .nib still
	   loads, but only for the NIBs that contain no OpenStep-only
	   objects - the four app NIBs carrying NSIBOutletConnector (a
	   class the modern runtime does not have) throw
	   NSArchiverArchiveInconsistency, which the Interface Builder
	   re-saves fix; the module panel NIBs are all decodable (the
	   10.6 niblprobe matrix, ADR 0030).  The re-saves sit in the
	   bundle under the versioned name "<name>.<version>.nib"
	   (ADR 0022).  Prefer the re-saved NIB of the build's version
	   when the bundle carries it, fall back to the 1998 name (the
	   original behaviour) when it does not.  The modern loader
	   resolves both with and without the explicit .nib extension,
	   and reads both the 1998 two-file directory and the re-saved
	   keyed archive. */
	{
		const char *version;
#ifdef RESOUND_NIB_VERSION
		version = RESOUND_NIB_VERSION;
#else
		version = "";
#endif
		if (strlen(version) == 0)
			return [name stringByAppendingPathExtension: @"nib"];
		{
			/* The bundle the load reads from: the legacy class
			   method resolves against the owner's class's bundle
			   first (the 1998 Rhapsody semantics, mirrored by the
			   GNUstep NSBundleAdditions and carried in the 10.6
			   AppKit image - probe-verified, ADR 0030).  The
			   presence check must look there: the module panel
			   NIBs live in their module bundles, not in the main
			   one.  A nil owner (the app's own nibs, the
			   resoundnib probe) is the main bundle. */
			NSBundle *bundle = owner
				? [NSBundle bundleForClass: [owner class]]
				: [NSBundle mainBundle];
			NSString *resaved = [NSString stringWithFormat: @"%@.%@", name,
				[NSString stringWithUTF8String: version]];
			if ([bundle pathForResource: resaved ofType: @"nib"])
				return [resaved stringByAppendingPathExtension: @"nib"];
		}
		return [name stringByAppendingPathExtension: @"nib"];
	}
#endif
}

@end
