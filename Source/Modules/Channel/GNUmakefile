#
# GNUstep build system for the Channel module (Phase 3, tenth unit).
#
# The GNUstep twin of the 1998 Project Builder makefile next door
# (Loadable Bundle, bundle.make, BUNDLE_EXTENSION=rmod): a
# gnustep-make bundle producing Channel.rmod, which the app's
# ModuleController loadModules loads at runtime.  The 1998
# Makefile/PB.project pair is kept for reference only.  See
# docs/GNUSTEP_BUILD.md (modules) and docs/adrs/0020 for the
# decisions behind this recipe.
#
# Build:   make -f GNUmakefile          (builds Channel.rmod in-tree)
# Install: make -f GNUmakefile install  (into $(GNUSTEP_LIBRARY)/Resound,
#          where the app searches: <prefix>/lib/GNUstep/Resound for the
#          SYSTEM domain, ~/GNUstep/Library/Resound for the USER domain)
#
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN =	SYSTEM

BUNDLE_NAME =			Channel
BUNDLE_EXTENSION =		.rmod

# The class the app instantiates from the bundle (ModuleController
# loadAModule: uses NSBundle principalClass).  The 1998 Info file
# carried no NSPrincipalClass and relied on the NeXT runtime; the
# GNUstep NSBundle resolves the principal class from the key, so it
# is named explicitly (it lands in the generated Info-gnustep.plist).
Channel_PRINCIPAL_CLASS =	ChannelModule

Channel_OBJC_FILES =		ChannelModule.m

# The module help text: the app's ModuleController looks it up in the
# bundle as ModuleInfo.rtfd (pathForResource:ofType:).  Channel is
# the family's second module without a control panel (after Zero) -
# the 1998 GLOBAL_RESOURCES pair is the rtfd and nothing else (no
# nib, no cursor).
Channel_RESOURCE_FILES =	ModuleInfo.rtfd

# The module's C half (SndLinearToMuLaw) plus the AppKit alert call
# resolve against libraries the app links anyway; the bundle declares
# them of its own accord (the Linux bundle link line uses
# $(BUNDLE_LIBS), not the app-style $(INSTANCE)_OBJC_LIBS).  The same
# set the test tool links (test/GNUmakefile).
Channel_BUNDLE_LIBS =		-lSndKit -lMKPerformSndMIDI \
				-lgnustep-gui -lgnustep-base \
				-lstdc++ -lm

# Where 'make install' puts the bundle: the app's ModuleController
# search path is every library domain + /Resound, plus the app bundle.
Channel_INSTALL_DIR =		$(GNUSTEP_LIBRARY)/Resound

include $(GNUSTEP_MAKEFILES)/bundle.make

# ADR 0030 (the 10.6 module line) added <Mod>-Info.plist to this
# directory for xcodebuild's INFOPLIST_FILE.  gnustep-make's plist
# auto-detection (Instance/rules.make: <x>Info.plist, Info-<x>.plist,
# <x>-Info.plist, in that order) picks the same file up for the
# GNUstep build and plmerge's it into the generated
# Info-gnustep.plist, bringing the 10.6 file's keys - in particular
# the empty CFBundleIdentifier - along.  All ten modules then carry
# one and the same empty identifier, and libs-base's NSBundle
# deduplicates by identifier (-initWithPath: returns the first
# registered bundle for a duplicate identifier, and the discarded
# copy's -dealloc removes the winner's _byIdentifier entry): every
# other module silently resolves to the previous module's bundle
# object (the 2026-12-17-onward CI corruption - five modules
# duplicated, five missing; ADR 0032 documents the mechanism).
#
# Suppress the auto-detected dependency, restoring the pre-ADR-0030
# generated Info (NOTE, NSExecutable, NSMainNibFile,
# NSPrincipalClass - no CFBundleIdentifier: the state the 85 green
# CI runs had).  The 10.6 line uses its file via an explicit
# INFOPLIST_FILE and is unaffected.  The stamp string tracks the
# dependency so a tree that built the merged plist regenerates the
# clean one without a manual clean.
GNUSTEP_PLIST_DEPEND =
GNUSTEP_STAMP_STRING = $(PRINCIPAL_CLASS)-$(MAIN_MODEL_FILE)-$(GNUSTEP_PLIST_DEPEND)
