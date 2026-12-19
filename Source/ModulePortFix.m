/*
 ModulePortFix
 Port-side hardening for the 1998 module load (ADR 0031).

 The 1998 -[Module init] initialises the rootModuleMenuNode ivar but
 not the moduleController ivar, and the 1998 -setModuleControllerTo:
 (ModuleController.m, called for every loaded module straight after
 -init) reads the ivar before writing it:

     if (moduleController != nil) [moduleController release];
     moduleController = [thisModuleController retain];

 On the 1998 runtime a fresh object came from zeroed storage, so the
 read saw nil and the guard was a no-op.  A malloc-backed runtime
 recycles freed chunks with their stale contents: a fresh module
 that lands in a chunk holding an old object reads a pointer that
 does not look like nil, and the guard releases it - a release of an
 arbitrary stale pointer is undefined behaviour, in exactly the
 corner of the heap the 2026-12-17 CI corruption (the five-and-five
 module menus) and the agent-box reproduction of it live in.

 This file installs, in +load, a guard in front of the original
 method: the moduleController ivar is zeroed before the 1998 code
 reads it - the 1998 zeroed-allocation guarantee, restored.  The
 unmodified original implementation runs afterwards and writes its
 own (retained) controller value.  The guard can only convert a bad
 release into a no-op: a freshly initialised module has by
 definition never held a controller.  RESOUND_PORT_DIAG=1 prints
 the pre-write value for every module load (the stale-pointer
 signature, for the record).  The install is idempotent and
 degrades to a no-op where the Module class or the ivar is not
 present, so the same file links into the app and the test tools
 that compile the app tree, and into nothing else (the module
 bundles take Module from the host image at load time, the 1998
 load-time contract, ADR 0030).  RESOUND_PORT_OFF=1 skips the
 install (the A/B aid; never set in CI).  The shipped builds read
 no other environment.

 Deliberately the guard only: the file does nothing else at run
 time.  Larger instrument designs were built and tested against the
 agent-box reproduction of the corruption and rejected - in the
 corrupted state every run that carried per-call work (a trace,
 even a zero-allocation one) died before its first line, where
 every run without it completed; the record of that, and the
 standing lesson (measure at the state, not in the flow - the
 probe's own end-of-run dumps survive the states the in-flow work
 does not), sits in ADR 0031.  The 1998 module load therefore runs
 exactly as it did in 1998, with one restored guarantee in front of
 it, and the diagnostic for the 2026-12-17 corruption is the
 resoundmenu probe's own final-state dumps (the committed module-
 tree diagnostic, exception-guarded).
*/

#import <Foundation/Foundation.h>
#import <objc/objc.h>
#import <objc/runtime.h>

#include <stdio.h>
#include <stdlib.h>

#import "Module.h"		/* the guarded class: a full interface is
			      needed for the category below */

/* The environment is read once, at install time: it cannot change
   for a running process. */
static int s_diagOn = 0;

/* The unmodified 1998 implementation, captured at install time
   (before the swap) and called directly by the wrapper. */
static IMP s_origSetModuleControllerTo = NULL;

static void
ResoundModulePort_setModuleControllerTo (id self, SEL _cmd, id controller)
{
    Class c;
    Ivar iv = nil;

    for (c = object_getClass (self);
         c != nil && iv == nil;
         c = class_getSuperclass (c))
        iv = class_getInstanceVariable (c, "moduleController");

    if (iv != nil)
    {
        if (s_diagOn)
        {
            static char cname [128];
            const char *n = class_getName (object_getClass (self));
            int i = 0;

            for (; n && n[i] && i < (int) sizeof cname - 1; i++)
                cname[i] = n[i];
            cname[i] = '\0';
            printf ("ModulePortFix: setModuleControllerTo: on %s, "
                    "pre-existing moduleController = %p\n",
                    cname, (void *) object_getIvar (self, iv));
            fflush (stdout);
        }
        /* The 1998 zeroed-allocation guarantee, restored: the 1998
           guard in the original body below must see nil, whatever
           the chunk held before. */
        object_setInstanceVariable (self, "moduleController", NULL);
    }

    ((void (*)(id, SEL, id)) s_origSetModuleControllerTo)
        (self, _cmd, controller);
}

@implementation Module (ResoundPortFix)

+ (void) load
{
    Class c = objc_getClass ("Module");
    Method m;

    if (c == nil)
        return;		/* no Module in this image: nothing to guard */
    if (class_getInstanceMethod (c,
                   @selector (resound_port_setModuleControllerTo:)) != nil)
        return;		/* already installed (image loaded twice?) */
    /* A/B testing aid: RESOUND_PORT_OFF=1 leaves the 1998 method
       exactly as it is, so a build with this file behaves like one
       without it.  Never set in CI. */
    if (getenv ("RESOUND_PORT_OFF") != NULL)
        return;
    m = class_getInstanceMethod (c, @selector (setModuleControllerTo:));
    if (m == NULL)
        return;		/* shape not as expected: back off */
    s_diagOn = getenv ("RESOUND_PORT_DIAG") != NULL;
    s_origSetModuleControllerTo = method_getImplementation (m);
    class_addMethod (c,
                     @selector (resound_port_setModuleControllerTo:),
                     (IMP) ResoundModulePort_setModuleControllerTo,
                     "v@:@");
    method_exchangeImplementations
        (class_getInstanceMethod (c, @selector (setModuleControllerTo:)),
         class_getInstanceMethod (c,
                      @selector (resound_port_setModuleControllerTo:)));
}

@end
