/*
 ResoundPrefix.h
 The prefix header of the Resound.app target (the xcodeproj build).

 The 1998 project used the AppKit umbrella header as its prefix
 header.  The app also compiles one plain C source (fft.c); the
 precompiled header of the AppKit umbrella cannot parse in C mode,
 so this wrapper supplies the umbrella only to Objective-C
 sources:

   Objective-C sources:  the AppKit umbrella (as in 1998)
   C sources:            nothing (fft.c is self-contained)
*/

#ifdef __OBJC__
#import <AppKit/AppKit.h>
#endif
