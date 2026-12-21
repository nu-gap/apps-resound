/*
bundlemini
For the GNUstep port of Resound (gnustep-port branch)

The NSBundle side of the module load, with none of the app's state
(no NSApplication, no nibs, no menus, no audio):
- no flag: the 1998 loadAModule: sequence (initWithPath:,
  principalClass) over the rmod bundle paths in argv order,
  recording per bundle the load result, the Info principal name,
  NSClassFromString of it, the principalClass result, the object
  pointer, the executable path and the runtime's bundle
  attribution - the 2026-12-21 diagnosis of the 2026-12-17-onward
  CI corruption (ADR 0032: the odd bundles resolving to the
  previous bundle's object through the shared empty
  CFBundleIdentifier).
- --check <bundle>...: the CI probe half - asserts each bundle
  resolves to a distinct object, the Info parser reproduces the
  on-disk NSPrincipalClass, and the executable path stays inside
  the bundle; exits nonzero on a violation (the ADR 0032
  regression gate).
- --map / --maplit N: the pure NSMapTable self-test (the
  _byIdentifier usage with the empty-string key).
*/

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The raw on-disk view: read <bundle>/Resources/Info-gnustep.plist
   straight from the filesystem, bypassing NSBundle entirely.  The
   generated plists are the old openstep text format, so a scan for
   the key line is the ground truth the parser must reproduce. */
static void
bundleminiRawPlist (NSString *path)
{
    NSString *plistPath = [path
        stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"];
    NSString *text = [NSString
        stringWithContentsOfFile: plistPath
                         encoding: NSUTF8StringEncoding
                            error: NULL];
    if (text == nil)
    {
        printf ("    RAW plist: (unreadable)\n");
        return;
    }
    {
        NSRange r = [text rangeOfString: @"CFBundleIdentifier"];
        if (r.location == NSNotFound)
            printf ("    RAW plist: CFBundleIdentifier=(key-missing)\n");
        else
        {
            NSRange nl = [text rangeOfString: @"\n"
                                     options: 0
                                      range: NSMakeRange (r.location,
                                              [text length] - r.location)];
            int end = nl.location == NSNotFound ? [text length] : nl.location;
            printf ("    RAW plist: %s\n",
                [[text substringWithRange: NSMakeRange (r.location,
                        end - r.location)] UTF8String]);
        }
    }
}

static int
bundleminiRun (int argc, char **argv)
{
    int i;
    NSMutableArray *names = [[NSMutableArray alloc] init];
    NSMutableArray *paths = [[NSMutableArray alloc] init];
    NSMutableDictionary *sawClass = [[NSMutableDictionary alloc] init];

    if (argc < 2)
    {
        printf ("usage: bundlemini <bundle-dir>...\n");
        return 2;
    }

    for (i = 1; i < argc; i++)
    {
        NSString *path = [NSString stringWithUTF8String: argv[i]];
        bundleminiRawPlist (path);
        NSBundle *bundle = [[NSBundle alloc] initWithPath: path];

        [paths addObject: path];

        {
            int loaded = NO;
            NSString *plistName = nil;
            Class named = nil;
            Class principal = nil;

            loaded = [bundle load];
            plistName = [[bundle infoDictionary]
                objectForKey: @"NSPrincipalClass"];
            if (plistName)
                named = NSClassFromString (plistName);
            principal = [bundle principalClass];

            {
                NSString *exe = [bundle executablePath];
                NSString *ident = [bundle bundleIdentifier];
                printf ("BUNDLEMINI: [%d] %s\n", i - 1, [path UTF8String]);
                printf ("    bundle=%p exec=%s ident='%s' allBundles=%lu\n",
                        (void *) bundle,
                        exe ? [exe UTF8String] : "(nil)",
                        ident ? [ident UTF8String] : "(nil)",
                        (unsigned long) [[NSBundle allBundles] count]);
            }
            printf ("    load=%d plist=%s NSClassFromString=%p "
                    "principalClass=%p\n",
                    loaded ? 1 : 0,
                    plistName ? [plistName UTF8String] : "(none)",
                    (void *) named, (void *) principal);

            if (principal != nil)
            {
                {
                    const char *pName = NULL;
                    const char *aPath = "(no bundle)";
                    const char *match = named == principal ? "yes" :
                        (named == nil ? "named-nil" : "NO");
                    NSString *pn = NSStringFromClass (principal);
                    NSBundle *attr = [NSBundle bundleForClass: principal];

                    if (pn != nil)
                        pName = [pn UTF8String];
                    if (attr != nil)
                    {
                        NSString *ap = [attr bundlePath];
                        if (ap != nil)
                            aPath = [ap UTF8String];
                    }
                    printf ("    class=%s attributed-to-bundle=%s "
                            "named==principal: %s\n",
                            pName ? pName : "(unnamed)", aPath, match);
                }
                [sawClass setObject: principal forKey:
                    NSStringFromClass (principal) ?: @"?"];
                if (plistName && (named == nil || named != principal))
                    [names addObject: plistName];
            }
            else
            {
                printf ("    class=(nil) attributed-to-bundle=(nil)\n");
                if (plistName)
                    [names addObject: plistName];
            }
        }
    }

    printf ("BUNDLEMINI: principal-name table\n");
    for (i = 0; i < (int) [names count]; i++)
    {
        NSString *name = [names objectAtIndex: i];
        Class c = NSClassFromString (name);
        id attr = c ? [NSBundle bundleForClass: c] : nil;
        printf ("    NSClassFromString(%s) = %p attributed-to=%s\n",
                [name UTF8String], (void *) c,
                attr ? [[attr path] UTF8String] : "(no bundle)");
    }
    [names release];
    [paths release];
    [sawClass release];
    return 0;
}

/* The identity check (the CI probe half of --check mode): for each
   bundle path, assert the NSBundle object is a distinct object
   (ADR 0032: the 2026-12-17 corruption was adjacent paths resolving
   to the same object through the shared empty CFBundleIdentifier),
   the Info parser reproduces the on-disk NSPrincipalClass, and the
   executable path stays inside the given bundle.  Exits nonzero on
   any violation. */
static int
bundleminiCheck (int argc, char **argv)
{
    int i;
    int bad = 0;
    NSMutableArray *seen = [[NSMutableArray alloc] init];

    for (i = 2; i < argc; i++)
    {
        NSString *path = [NSString stringWithUTF8String: argv[i]];
        NSBundle *bundle = [[NSBundle alloc] initWithPath: path];
        int shared = NO;

        if (bundle == nil)
        {
            printf ("CHECK FAIL: %s: initWithPath: returned nil\n",
                [path UTF8String]);
            bad++;
            continue;
        }
        for (id earlier in seen)
            if (earlier == bundle)
                shared = YES;
        if (shared)
        {
            printf ("CHECK FAIL: %s: resolves to an already-returned "
                "bundle object (shared identifier?)\n", [path UTF8String]);
            bad++;
        }
        [seen addObject: bundle];

        {
            NSString *plistName = [[bundle infoDictionary]
                objectForKey: @"NSPrincipalClass"];
            NSString *rawName = nil;
            NSString *text = [NSString
                stringWithContentsOfFile: [path
                    stringByAppendingPathComponent:
                        @"Resources/Info-gnustep.plist"]
                                  encoding: NSUTF8StringEncoding
                                     error: NULL];
            if (text != nil)
            {
                NSRange r = [text rangeOfString: @"NSPrincipalClass"];
                if (r.location != NSNotFound)
                {
                    NSRange nl = [text rangeOfString: @"\n" options: 0
                                             range: NSMakeRange (r.location,
                                                     [text length]
                                                         - r.location)];
                    int end = nl.location == NSNotFound
                        ? [text length] : nl.location;
                    NSString *line = [text
                        substringWithRange: NSMakeRange (r.location,
                            end - r.location)];
                    NSRange q1 = [line rangeOfString: @"\""];
                    if (q1.location != NSNotFound)
                    {
                        NSRange q2 = [line rangeOfString: @"\""
                                                 options: 0
                                                  range: NSMakeRange
                            (q1.location + 1,
                                [line length] - q1.location - 1)];
                        if (q2.location != NSNotFound)
                            rawName = [line substringWithRange:
                                NSMakeRange (q1.location + 1,
                                    q2.location - q1.location - 1)];
                    }
                }
            }
            if (rawName != nil
                && (plistName == nil
                    || ![plistName isEqualToString: rawName]))
            {
                printf ("CHECK FAIL: %s: info parser says '%s', the "
                    "file says '%s'\n",
                    [path UTF8String],
                    plistName ? [plistName UTF8String] : "(none)",
                    [rawName UTF8String]);
                bad++;
            }
        }
        {
            NSString *exe = [bundle executablePath];
            if (exe == nil
                || [exe hasPrefix: [path stringByAppendingString: @"/"]] == NO)
            {
                printf ("CHECK FAIL: %s: executablePath '%s' outside "
                    "the bundle\n",
                    [path UTF8String],
                    exe ? [exe UTF8String] : "(nil)");
                bad++;
            }
        }
    }
    printf ("CHECK: %d bundle(s), %d violation(s)\n", argc - 2, bad);
    [seen release];
    return bad ? 1 : 0;
}

/* The pure map self-test: replicate the _byIdentifier usage of
   NSBundle.m - a legacy NSMapTable (NSObjectMapKeyCallBacks),
   ten get/insert cycles with the empty string key, as produced by
   the Info plists with CFBundleIdentifier = "".  fresh = 1 uses a
   distinct object per cycle (the parser's likely path); 0 the shared
   literal.  Prints the per-cycle hash to expose any instability. */
static int
bundleminiMapSelfTest (int fresh, int n)
{
    int i;
    /* Exactly the _byIdentifier of NSBundle.m: object keys,
       non-owned pointer values. */
    NSMapTable *table = NSCreateMapTable (NSObjectMapKeyCallBacks,
        NSNonOwnedPointerMapValueCallBacks, 0);

    printf ("MAPTEST: fresh=%d n=%d\n", fresh, n);
    for (i = 0; i < n; i++)
    {
        NSString *key = fresh
            ? [NSString stringWithUTF8String: ""]
            : @"";
        void *value = NSMapGet (table, (const void *) key);
        if (value == NULL)
        {
            NSMapInsert (table, (const void *) key,
                (void *) (uintptr_t) (i + 1));
            value = (void *) (uintptr_t) (i + 1);
        }
        printf ("  cycle %2d: hash=%lu value=%ld\n",
            i, (unsigned long) [key hash], (long) (uintptr_t) value);
        if (fresh)
            [key release];
    }
    printf ("  count=%lu\n", (unsigned long) [table count]);
    NSFreeMapTable (table);
    return 0;
}

int main (int argc, char **argv)
{
    if (argc > 1 && strcmp (argv[1], "--check") == 0)
        return bundleminiCheck (argc, argv);
    if (argc > 1 && strcmp (argv[1], "--map") == 0)
        return bundleminiMapSelfTest (1, argc > 2 ? atoi (argv[2]) : 10);
    if (argc > 1 && strcmp (argv[1], "--maplit") == 0)
        return bundleminiMapSelfTest (0, argc > 2 ? atoi (argv[2]) : 10);
    return bundleminiRun (argc, argv);
}
