/*
walkin
Instrumentation for the module-load flow.  Compiled into the
resoundwalk probe image only - never into the app or resoundmenu.

The 2026-12-21 clean-VM record of the 2026-12-17-onward CI
corruption: the fresh-process walk of the installed module tree is
healthy (the base NSDirectoryEnumerator, measured alone, sees every
entry once), the module array holds five classes twice (ten
separate live instances, healthy node trees each), and the Module
Info submenu holds all ten names once each - the two containers
cannot both be faithful records of one load sequence, so the split
must be located between the directory and the record.  This file
measures that interval in the app process, in that state: the raw
enumeration stream the 1998 load walks (one extra walk, before the
real one), the raw getdents view of the same directories, one line
per Module init (the instance record), and one line per loadAModule:
call.  The installs are +load method exchanges, idempotent, and
degrade to no-ops where a class or method is absent; the app and
resoundmenu link none of it, so the shipped behaviour is untouched.
Per the ADR 0031 standing lesson (in a corrupted state, no added
per-call work survives), every per-call touch here is a word read
or a single buffered line; the only in-flow allocations are the
probe's own.
*/

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#include <dirent.h>
#include <stdio.h>
#include <string.h>

#import "Module.h"
#import "ModuleController.h"

static void (*s_origLoadModules) (id, SEL) = NULL;
static void (*s_origLoadAModule) (id, SEL, id) = NULL;
static id (*s_origModuleInit) (id, SEL) = NULL;
static Ivar s_controllerIvar = NULL;	/* cached at install: the
					   per-call read is one word */
static int s_initCount = 0;
static int s_loadAModuleCount = 0;
static int s_streamCount = 0;

static void walkinPrewalk (id self)
{
    /* The 1998 search-path setup, replicated from
       ModuleController.m loadModules: every library domain +
       "Resound", plus the app bundle directory; an
       enumeratorAtPath per existing path; the raw stream.  This
       walk runs before the real load's own walk; it is the
       in-process, post-churn view of the base enumerator. */
    BOOL isDir = NO;
    NSString *file, *path;
    NSArray *tempPathsArray;
    NSMutableArray *pathsArray = [[NSMutableArray alloc] init];
    NSMutableArray *keptPathsArray = [[NSMutableArray alloc] init];
    NSMutableArray *enumeratorsArray = [[NSMutableArray alloc] init];
    NSFileManager *fileMgr = [NSFileManager defaultManager];
    NSEnumerator *enumerator;
    NSDirectoryEnumerator *dirEnum;

    tempPathsArray =
        NSSearchPathForDirectoriesInDomains (NSLibraryDirectory,
                                             NSAllDomainsMask, TRUE);
    enumerator = [tempPathsArray objectEnumerator];
    while (path = [enumerator nextObject])
        [pathsArray addObject: [path stringByAppendingPathComponent: @"Resound"]];
    [pathsArray addObject: [[NSBundle mainBundle] bundlePath]];

    enumerator = [pathsArray objectEnumerator];
    while (path = [enumerator nextObject])
        if ([fileMgr fileExistsAtPath: path isDirectory: &isDir] && isDir)
        {
            [enumeratorsArray addObject: [fileMgr enumeratorAtPath: path]];
            [keptPathsArray addObject: path];
            /* The raw filesystem view of the same directory, same
               process: the getdents ground truth for the stream. */
            DIR *d = opendir ([path fileSystemRepresentation]);
            if (d)
            {
                struct dirent *e;
                int n = 0;
                while ((e = readdir (d)) != NULL)
                    if (strcmp (e->d_name, ".") != 0
                        && strcmp (e->d_name, "..") != 0)
                        n++;
                printf ("WALKIN: getdents %s = %d entries\n",
                        [path UTF8String], n);
                closedir (d);
            }
            else
                printf ("WALKIN: getdents %s = (cannot open)\n",
                        [path UTF8String]);
        }
    [pathsArray release];

    printf ("WALKIN: pre-walk over %lu enumerator(s)\n",
            (unsigned long) [enumeratorsArray count]);
    s_streamCount = 0;
    enumerator = [enumeratorsArray objectEnumerator];
    while (dirEnum = [enumerator nextObject])
        while (file = [dirEnum nextObject])
        {
            printf ("WALKIN: stream[%d] = %s\n",
                    s_streamCount++, [file UTF8String]);
        }
    printf ("WALKIN: stream entries: %d\n", s_streamCount);
    [keptPathsArray release];
    [enumeratorsArray release];
    fflush (stdout);
}

static void walkinLoadModules (id self, SEL _cmd)
{
    walkinPrewalk (self);
    s_origLoadModules (self, _cmd);
    printf ("WALKIN: real loadModules done: inits=%d loadAModule-calls=%d\n",
            s_initCount, s_loadAModuleCount);
    fflush (stdout);
}

static void walkinLoadAModule (id self, SEL _cmd, id file)
{
    s_loadAModuleCount++;
    printf ("WALKIN: loadAModule: %s\n",
            file ? [[file lastPathComponent] UTF8String] : "(nil)");
    fflush (stdout);
    s_origLoadAModule (self, _cmd, file);
}

static id walkinModuleInit (id self, SEL _cmd)
{
    id result = s_origModuleInit (self, _cmd);
    s_initCount++;
    {
        id mc = nil;
        if (s_controllerIvar != NULL && result != nil)
            mc = (id) object_getIvar (result, s_controllerIvar);
        printf ("WALKIN: Module init #%d: %s moduleController=%p\n",
                s_initCount,
                result ? [[[result class] description] UTF8String] : "(nil)",
                (void *) mc);
        fflush (stdout);
    }
    return result;
}

static Ivar walkinFindControllerIvar (Class c)
{
    while (c != nil)
    {
        Ivar iv = class_getInstanceVariable (c, "moduleController");
        if (iv != nil)
            return iv;
        c = class_getSuperclass (c);
    }
    return nil;
}

@implementation ModuleController (ResoundWalkIn)

+ (void) load
{
    Method m;
    Class c;

    s_controllerIvar = walkinFindControllerIvar (objc_getClass ("Module"));

    c = self;
    m = class_getInstanceMethod (c, @selector (loadModules));
    if (m != NULL
        && class_getInstanceMethod (c,
                     @selector (resound_walkin_loadModules)) == nil)
    {
        s_origLoadModules = (void (*)(id, SEL)) method_getImplementation (m);
        class_addMethod (c,
                         @selector (resound_walkin_loadModules),
                         (IMP) walkinLoadModules, "v@:");
        method_exchangeImplementations
            (class_getInstanceMethod (c, @selector (loadModules)),
             class_getInstanceMethod (c,
                          @selector (resound_walkin_loadModules)));
    }

    m = class_getInstanceMethod (c, @selector (loadAModule:));
    if (m != NULL
        && class_getInstanceMethod (c,
                     @selector (resound_walkin_loadAModule:)) == nil)
    {
        s_origLoadAModule = (void (*)(id, SEL, id)) method_getImplementation (m);
        class_addMethod (c,
                         @selector (resound_walkin_loadAModule:),
                         (IMP) walkinLoadAModule, "v@:@");
        method_exchangeImplementations
            (class_getInstanceMethod (c, @selector (loadAModule:)),
             class_getInstanceMethod (c,
                          @selector (resound_walkin_loadAModule:)));
    }

    c = objc_getClass ("Module");
    if (c == nil)
        return;		/* no Module in this image: nothing to count */
    m = class_getInstanceMethod (c, @selector (init));
    if (m == NULL)
        return;		/* shape not as expected: back off */
    if (class_getInstanceMethod (c,
                       @selector (resound_walkin_init)) != nil)
        return;		/* already installed (image loaded twice?) */
    s_origModuleInit = (id (*)(id, SEL)) method_getImplementation (m);
    class_addMethod (c,
                     @selector (resound_walkin_init),
                     (IMP) walkinModuleInit, "@@:");
    method_exchangeImplementations
        (class_getInstanceMethod (c, @selector (init)),
         class_getInstanceMethod (c, @selector (resound_walkin_init)));
}

@end
