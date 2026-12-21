/*
resoundwalk
For the GNUstep port of Resound (gnustep-port branch)

A diagnostic (built in CI and run there non-fatally, never a gate):
the resoundmenu probe's exact pre-launch sequence (main model load,
menu dump, library paths), then the real launch path (ModuleController
loadModules, the walkin-instrumented), then the same final-state
record (after-launch
menu, the module array and node trees) plus the walkin record (the
raw enumeration stream, the getdents cross-check, one line per
Module init, one per loadAModule: call).  Point it at the built app
bundle (argv[1]).  Runs under a display.  The 2026-12-21 instrument
of the 2026-12-17-onward CI corruption (ADR 0032).
*/

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdlib.h>
#include <string.h>

#import "ResoundNibs.h"
#import "ModuleController.h"
#import "ModuleMenuNode.h"

static void dumpMenu (NSMenu *menu, int depth)
{
    if (menu == nil)
        return;
    int i;
    int n = [menu numberOfItems];
    for (i = 0; i < n; i++)
    {
        NSMenuItem *item = [menu itemAtIndex: i];
        NSMenu *sub = [item submenu];
        printf ("%*s- [%s] %s%s\n",
                depth * 2, "",
                [item isEnabled] ? "on" : "off",
                [[item title] UTF8String],
                sub ? " >" : "");
        if (sub)
            dumpMenu (sub, depth + 1);
    }
}

static NSMenuItem *itemTitled (NSMenu *menu, NSString *title)
{
    int i;
    int n = [menu numberOfItems];
    for (i = 0; i < n; i++)
        if ([[menu itemAtIndex: i] title] != nil &&
            [[[menu itemAtIndex: i] title] isEqualToString: title])
            return [menu itemAtIndex: i];
    return nil;
}

/* The resoundmenu final-state diagnostic, verbatim. */
static void
dumpModuleTrees (id moduleController)
{
    Ivar iv = nil, lv = nil, hv = nil, sv = nil, riv = nil;
    id modules = nil, module = nil, root = nil, child = nil;
    id csub = nil, rootsub = nil;
    unsigned int n = 0, i, j, t;
    int loadedVal = -1, numhelpVal = -1;
    const char *cname;

    if (moduleController == nil)
    {
        printf ("  moduleController: (nil)\n");
        return;
    }
    iv = class_getInstanceVariable ([moduleController class], "modules");
    lv = class_getInstanceVariable ([moduleController class], "loaded");
    hv = class_getInstanceVariable ([moduleController class], "numhelp");
    modules = iv ? object_getIvar (moduleController, iv) : nil;
    sv = class_getInstanceVariable ([ModuleMenuNode class], "submenu");
    /* The 1998 int ivars, read by offset: object_getIvar types every
       ivar value as an object pointer, which a pointer-to-int cast of
       would warn for; the raw word is what the 1998 code means. */
    if (lv != nil)
        memcpy (&loadedVal, (char *) moduleController + ivar_getOffset (lv),
                sizeof (int));
    if (hv != nil)
        memcpy (&numhelpVal, (char *) moduleController + ivar_getOffset (hv),
                sizeof (int));
    n = modules ? [modules count] : 0;
    cname = [[[moduleController class] description] UTF8String];
    printf ("  moduleController: %s loaded=%d numhelp=%d modules=%u\n",
            cname ? cname : "?", loadedVal, numhelpVal, n);

    @try
        {
        for (i = 0; i < n; i++)
        {
            int dupModule = 0;
            int children = -1;

            for (j = 0; j < i; j++)
                if ([modules objectAtIndex: j] == [modules objectAtIndex: i])
                    dupModule = 1;
            module = [modules objectAtIndex: i];
            riv = class_getInstanceVariable ([module class], "rootModuleMenuNode");
            root = riv ? object_getIvar (module, riv) : nil;
            children = root ? [root numSubmenus] : -1;
            rootsub = (root && sv) ? object_getIvar (root, sv) : nil;
            cname = [[module class] description] ?
                [[[module class] description] UTF8String] : NULL;
            if (cname == NULL)
                cname = "?";
            printf ("  [%u] %s ptr=%p root=%p children=%d array=%p%s\n",
                    i, cname, (void *) module, (void *) root, children,
                    (void *) rootsub,
                    dupModule ? " *** module instance duplicated ***" : "");
            for (j = 0; root != nil && (int) j < children; j++)
            {
                int dup = 0;

                child = [root getSubmenu: (int) j];
                csub = (child && sv) ? object_getIvar (child, sv) : nil;
                for (t = 0; (int) t < j; t++)
                    if ([root getSubmenu: (int) t] == child)
                        dup = 1;
                cname = child && [child getNameAsString] != nil
                    ? [[child getNameAsString] UTF8String] : NULL;
                if (cname == NULL)
                    cname = "(unnamed)";
                printf ("      child[%u] = %p \"%s\" array=%p%s%s\n",
                        j, (void *) child, cname, (void *) csub,
                        dup ? " *** DUPLICATE CHILD POINTER ***" : "",
                        (csub != nil && csub == rootsub)
                            ? " *** SHARED ARRAY WITH ROOT ***" : "");
            }
            if (root != nil && children == 0)
                printf ("      (root has no children)\n");
        }
        }
    @catch (NSException *e)
        {
        printf ("  diagnostic exception: %s\n",
                e ? [[e name] UTF8String] : "(nil)");
        }
}

int main (int argc, char **argv)
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSApplication *app = [NSApplication sharedApplication];

    setvbuf (stdout, NULL, _IOLBF, 0);      /* the dumps must survive a crash */
    NSString *root = argc > 1
        ? [NSString stringWithUTF8String: argv[1]] : @"..";
    if (![root isAbsolutePath])
        root = [[[NSFileManager defaultManager] currentDirectoryPath]
            stringByAppendingPathComponent: root];
    NSBundle *bundle = [NSBundle bundleWithPath: root];
    NSDictionary *table = [NSDictionary dictionaryWithObject: app
                                                      forKey: NSNibOwner];
    printf ("== loading the main model from %s ==\n", [root UTF8String]);
    int loaded = 0;
    @try
        { loaded = [bundle loadNibFile: @"Resound"
                      externalNameTable: table
                               withZone: [app zone]]; }
    @catch (NSException *e)
        {
        printf ("loadNibFile threw: %s\n", [[e name] UTF8String]);
        }
    printf ("loadNibFile Resound: %s\n", loaded ? "ok" : "FAILED");
    if (!loaded)
        return 1;

    @try
        {
        NSMenu *mainMenu = [app mainMenu];
        printf ("NSApp mainMenu has %lu items, NSApp windows: %lu\n",
                (unsigned long)[mainMenu numberOfItems],
                (unsigned long)[[app windows] count]);

        NSArray *libPaths =
            NSSearchPathForDirectoriesInDomains (NSLibraryDirectory,
                                                 NSAllDomainsMask, TRUE);
        printf ("library paths (NSLibraryDirectory, existing only):\n");
        NSEnumerator *lpEnum = [libPaths objectEnumerator];
        NSString *lp = nil;
        NSFileManager *fm = [NSFileManager defaultManager];
        while ((lp = [lpEnum nextObject]) != nil)
        {
            BOOL isDir = NO;
            NSString *r = [lp stringByAppendingPathComponent: @"Resound"];
            printf ("  %-50s Resound exists=%d\n",
                    [lp UTF8String],
                    [fm fileExistsAtPath: r isDirectory: &isDir] ? 1 : 0);
        }
        printf ("main bundle: %s\n",
                [[[NSBundle mainBundle] bundlePath] UTF8String]);
        fflush (stdout);

        printf ("== main menu, BEFORE launch (model state) ==\n");
        dumpMenu (mainMenu, 0);

        printf ("\n== posting NSApplicationDidFinishLaunching ==\n");
        [[NSNotificationCenter defaultCenter]
            postNotificationName: NSApplicationDidFinishLaunchingNotification
                          object: app];

        NSEnumerator *wEnum = [[app windows] objectEnumerator];
        NSWindow *w = nil;
        while ((w = [wEnum nextObject]) != nil)
        {
            NSString *t = [w title];
            printf ("  window: '%s' visible=%d\n",
                    t ? [t UTF8String] : "(no title)",
                    [w isVisible] ? 1 : 0);
        }

        printf ("\n== main menu, AFTER launch (modules loaded) ==\n");
        dumpMenu (mainMenu, 0);

        NSMenuItem *modules = itemTitled (mainMenu, @"Modules");
        if (modules)
            printf ("\nModules item: enabled=%d, submenu items=%lu\n",
                    [modules isEnabled],
                    (unsigned long)[[modules submenu] numberOfItems]);
        else
            printf ("\nmain menu has no 'Modules' item\n");
        NSMenuItem *appMenu = [mainMenu itemAtIndex: 0];
        if (appMenu)
        {
            NSMenuItem *moduleInfo =
                itemTitled ([appMenu submenu], @"Module Info");
            if (moduleInfo)
                printf ("app menu 'Module Info' submenu items=%lu\n",
                        (unsigned long)[[moduleInfo submenu] numberOfItems]);
            else
                printf ("app menu has no 'Module Info' item\n");
        }

        {
            Ivar mcIvar = nil;
            id mc = nil;
            id delegate = [app delegate];
            if (delegate != nil)
                mcIvar = class_getInstanceVariable ([delegate class],
                                                   "moduleController");
            mc = mcIvar ? object_getIvar (delegate, mcIvar) : nil;
            printf ("\n== module load diagnostic ==\n");
            dumpModuleTrees (mc);
        }

        fflush (stdout);
        }
    @catch (NSException *e)
        {
        printf ("PROBE EXCEPTION after load: %s\n  reason: %s\n",
                [[e name] UTF8String], [[e reason] UTF8String]);
        fflush (stdout);
        }

    [pool drain];
    return 0;
}
