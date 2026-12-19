/*
resoundmenu
For the GNUstep port of Resound (gnustep-port branch)

A CI gate (non-fatal, like the launch check) and local diagnostic:
loads the app's main model the way NSApplicationMain does
(loadNibFile with the app in the external name table as the nib
owner), dumps the main menu and the delegate's model outlets, then
posts NSApplicationDidFinishLaunching so the app's real launch path
runs - including ModuleController loadModules, which loads the
installed *.rmod modules and builds their menu trees - and dumps the
menu again.  Point it at the built app bundle (argv[1]); the module
itself must be installed (make install in its module directory) for
the load to find it.  The --direct flag calls the delegate's method
instead of posting the notification (delivery vs. load-path split).

Usage: resoundmenu <path-to-Resound.app> [--direct | --perform <title>]
Runs under a display (the main model creates windows).
*/

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#include <stdlib.h>

#import "ResoundNibs.h"
#import "ModuleController.h"
#import "ModuleMenuNode.h"

static void dumpIvars (id obj)
{
    /* Report which of FileController's model outlets the nib loader
       actually connected - the suspects for the 1998 NSNibConnector
       (an empty establishConnection stub in current GNUstep). */
    static const char *names[] = {
        "mainMenu", "moduleController", "consoleManager",
        "soundManager", "editController", "inspectorManager"
    };
    unsigned int count = 0;
    Ivar *ivars = class_copyIvarList ([obj class], &count);
    unsigned int i;
    int j;
    for (j = 0; j < 6; j++)
    {
        int found = 0;
        for (i = 0; i < count; i++)
        {
            if (strcmp (ivar_getName (ivars[i]), names[j]) == 0)
            {
                id val = object_getIvar (obj, ivars[i]);
                printf ("  outlet %-18s = %s\n",
                        names[j], val ? "set" : "nil");
                found = 1;
                break;
            }
        }
        if (!found)
            printf ("  outlet %-18s = (ivar not in class)\n", names[j]);
    }
    free (ivars);
}

static void dumpMenu (NSMenu *menu, int depth)
{
    if (menu == nil)
    {
        return;
    }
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

static NSMenuItem *findItemTitled (NSMenu *menu, NSString *title)
{
    if (menu == nil)
        return nil;
    int i;
    int n = [menu numberOfItems];
    for (i = 0; i < n; i++)
    {
        NSMenuItem *item = [menu itemAtIndex: i];
        if ([[item title] isEqualToString: title])
            return item;
        NSMenuItem *sub = findItemTitled ([item submenu], title);
        if (sub != nil)
            return sub;
    }
    return nil;
}

/* Diagnostic for the 2026-12-17 CI menu corruption: in the failing
   runs the Modules submenu carried a module's group twice (or not
   at all) while the Module Info submenu stayed complete.  This
   inspects what the module load actually built - each module
   instance, its menu node root, the root's children (pointer and
   name), and each node's submenu-array pointer - and flags the
   signatures a corrupted tree leaves behind: a repeated child
   pointer (the duplicated group), a zero-child root (the missing
   module), a submenu-array pointer shared by two nodes (aliased
   heap storage) and a duplicated module instance (a second
   loadAModule pass).  Read-only: it inspects, never mutates, and a
   corrupted node must not take the probe down, so the whole walk
   is exception-guarded. */
static void
dumpModuleTrees (id moduleController)
{
    Ivar *iv = nil, *lv = nil, *hv = nil, *sv = nil, *riv = nil;
    id modules = nil, module = nil, root = nil, child = nil;
    id csub = nil, rootsub = nil;
    unsigned int n = 0, i, j, t;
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
    n = modules ? [modules count] : 0;
    cname = [[[moduleController class] description] UTF8String];
    printf ("  moduleController: %s loaded=%d numhelp=%d modules=%u\n",
            cname ? cname : "?",
            lv ? (int) object_getIvar (moduleController, lv) : -1,
            hv ? (int) object_getIvar (moduleController, hv) : -1,
            n);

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
            printf ("  [%u] %s root=%p children=%d array=%p%s\n",
                    i, cname, (void *) root, children, (void *) rootsub,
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
    int imageFailures = 0;

    /* The app loads its main model from its own bundle
       (Resources/Resound.gorm).  A test tool's main bundle is the
       test directory, so point the same NSBundle primitive at the
       app bundle (argv[1], defaulting to ".." from test/, which
       resolves to the repo root - fine for local runs). */
    setvbuf (stdout, NULL, _IOLBF, 0);      /* the dumps must survive a crash */
    NSString *root = argc > 1
        ? [NSString stringWithUTF8String: argv[1]] : @"..";
    if (![root isAbsolutePath])
        root = [[[NSFileManager defaultManager] currentDirectoryPath]
            stringByAppendingPathComponent: root];
    NSBundle *bundle = [NSBundle bundleWithPath: root];
    /* The app's NSApplicationMain loads its main model the OpenStep
       way: loadNibFile on the app bundle with the app in the
       external name table as "File's Owner" (NSNibOwner).  Do the
       same thing, pointed at the app bundle.  (Sub-nibs go through
       +[NSBundle loadNibNamed:], which resolves against *this
       tool's* main bundle - the test directory - so they fail
       silently here; the load path under test is the main model
       plus the module load, and that runs for real.) */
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
        printf ("  reason: %s\n", [[e reason] UTF8String]);
        }
    printf ("loadNibFile Resound: %s\n", loaded ? "ok" : "FAILED");
    if (!loaded)
        return 1;

    @try
        {
        id delegate = [app delegate];
        printf ("NSApp delegate: %s\n",
                delegate ? [[[delegate class] description] UTF8String]
                : "(nil)");
        if (delegate)
        {
            printf ("delegate outlets after model load:\n");
            dumpIvars (delegate);
        }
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

        if (argc > 2 && strcmp (argv[2], "--direct") == 0)
        {
            /* Bypass the notification and call the delegate's method
               directly: this tests the load path itself (search dirs,
               bundle, menu wiring) independent of delivery. */
            printf ("\n== calling delegate applicationDidFinishLaunching: directly ==\n");
            if ([[app delegate] respondsToSelector:
                        @selector(applicationDidFinishLaunching:)])
                [[app delegate] applicationDidFinishLaunching: nil];
            else
                printf ("delegate does not respond!\n");
            fflush (stdout);
        }
        else
        {
            printf ("\n== posting NSApplicationDidFinishLaunching ==\n");
            [[NSNotificationCenter defaultCenter]
                postNotificationName: NSApplicationDidFinishLaunchingNotification
                              object: app];
        }

        id delegateAfter = [app delegate];
        printf ("NSApp delegate after launch: %s, windows: %lu\n",
                delegateAfter ? [[[delegateAfter class] description] UTF8String]
                : "(nil)",
                (unsigned long)[[app windows] count]);
        {
            int placeholders = (int) [ResoundNibs placeholderImageCount];
            printf ("restored gorm images: placeholders=%d\n", placeholders);
            if (placeholders != 0)
                imageFailures = 1;
        }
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

        /* Diagnostic (the 2026-12-17 CI menu corruption): the
           ModuleController keeps the loaded module instances -
           inspect each one's menu node tree (read-only). */
        {
            Ivar *mcIvar = nil;
            id mc = nil;
            if (delegateAfter != nil)
                mcIvar = class_getInstanceVariable ([delegateAfter class],
                                                   "moduleController");
            mc = mcIvar ? object_getIvar (delegateAfter, mcIvar) : nil;
            printf ("\n== module load diagnostic ==\n");
            dumpModuleTrees (mc);
        }

        /* --perform <title>: invoke the action of a menu item titled
           <title> (the user-click equivalent).  For a module leaf
           like "Envelope" this drives the module's panel load path
           for real (ResoundNibs -> +[NSBundle loadNibNamed:] -> the
           module bundle's gorm) - the one step a menu dump cannot
           see.  The window list afterwards shows whether the panel
           actually came up.  The Modules submenu is searched first:
           the app menu's "Module Info" help entries carry the same
           module titles (a 1998 layout), and the click intent is the
           module's own leaf. */
        if (argc > 3 && strcmp (argv[2], "--perform") == 0)
        {
            NSString *title = [NSString stringWithUTF8String: argv[3]];
            printf ("\n== performing %s ==\n", argv[3]);
            NSMenuItem *item = nil;
            NSMenuItem *modulesItem = itemTitled (mainMenu, @"Modules");
            if (modulesItem != nil)
                item = findItemTitled ([modulesItem submenu], title);
            if (item == nil)
                item = findItemTitled (mainMenu, title);
            if (item == nil)
                printf ("no menu item titled '%s'\n", argv[3]);
            else
            {
                id target = [item target];
                printf ("item '%s': target %s, action %s, enabled %d\n",
                        argv[3],
                        target ? [[[target class] description] UTF8String] : "(nil)",
                        [NSStringFromSelector ([item action]) UTF8String],
                        [item isEnabled]);
                int windowsBefore = (int)[[app windows] count];
                if (target != nil && [item action] != NULL
                    && [target respondsToSelector: [item action]])
                    [target performSelector: [item action] withObject: item];
                else
                    printf ("no action to perform\n");
                printf ("windows: %d before, %lu after\n",
                        windowsBefore, (unsigned long)[[app windows] count]);
                NSEnumerator *wEnum2 = [[app windows] objectEnumerator];
                NSWindow *w2 = nil;
                while ((w2 = [wEnum2 nextObject]) != nil)
                {
                    NSString *t = [w2 title];
                    printf ("  window: '%s' visible=%d\n",
                            t ? [t UTF8String] : "(no title)",
                            [w2 isVisible] ? 1 : 0);
                }
            }
            fflush (stdout);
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
    return imageFailures ? 1 : 0;
}
