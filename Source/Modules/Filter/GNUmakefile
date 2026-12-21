#
# GNUstep build system for the Filter module (Phase 3, sixth unit).
#
# The GNUstep twin of the 1998 Project Builder makefile next door
# (Loadable Bundle, bundle.make, BUNDLE_EXTENSION=rmod): a
# gnustep-make bundle producing Filter.rmod, which the app's
# ModuleController loadModules loads at runtime.  The 1998
# Makefile/PB.project pair is kept for reference only.  See
# docs/GNUSTEP_BUILD.md (modules) and docs/adrs/0020 for the
# decisions behind this recipe.
#
# Build:   make -f GNUmakefile          (builds Filter.rmod in-tree)
# Install: make -f GNUmakefile install  (into $(GNUSTEP_LIBRARY)/Resound,
#          where the app searches: <prefix>/lib/GNUstep/Resound for the
#          SYSTEM domain, ~/GNUstep/Library/Resound for the USER domain)
#
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN =	SYSTEM

BUNDLE_NAME =			Filter
BUNDLE_EXTENSION =		.rmod

# The class the app instantiates from the bundle (ModuleController
# loadAModule: uses NSBundle principalClass).  The 1998 Info file
# carried no NSPrincipalClass and relied on the NeXT runtime; the
# GNUstep NSBundle resolves the principal class from the key, so it
# is named explicitly (it lands in the generated Info-gnustep.plist).
Filter_PRINCIPAL_CLASS =	FilterModule

Filter_OBJC_FILES =		FilterModule.m

# The .m imports the app's ResoundNibs.h (the nib-era panel load call)
# from two levels up; the module's own headers resolve locally, as in
# 1998.  (Global on purpose: gnustep-make strict v2 does not honour
# the per-product *_ADDITIONAL_INCLUDE_DIRS form - test/GNUmakefile
# documents the same finding.)
ADDITIONAL_INCLUDE_DIRS =	-I../../

# The module help text: the app's ModuleController looks it up in the
# bundle as ModuleInfo.rtfd (pathForResource:ofType:).
#
# And the module's control panel: the 1998 bundle carried it as
# FilterModule.nib at the bundle root (the 1998 English.lproj next
# door is empty, so the root placement is the faithful one; see the
# same note in the Gate and EchoChamber makefiles).  The 1998 load
# was the +[NSBundle loadNibNamed:owner:] class method, which GNUstep
# implements in libs-gui's NSBundleAdditions.m as: resolve the name
# against the OWNING class's bundle first - the module bundle - and
# only then against the main app bundle; the path lookup
# (pathForResource:ofType:) searches the non-localized resource root
# first, so the root placement is the faithful one.  The 1998
# FilterModule.nib folder stays in the tree as the migration source,
# uninstalled; the bundle carries the gormtool twin (the directory
# resource is copied recursively, landing at the bundle's top-level
# Resources).  This is the first dual-panel gorm (the "Comb Filter"
# and "Echo Filter" panels of the 8-outlet class) and the first
# matrix (65 slider cells for the comb curve, plus the 8-cell
# position and amplitude pairs).
#
# And FourSounds.tiff, the 1998 PB project's IMAGES member: the module
# code never loads it (the app's ConsoleManager pulls its own copy
# from the app bundle), so it is a 1998 vestige kept for fidelity
# (like the header's commented-out - Sum:sender).
Filter_RESOURCE_FILES =		ModuleInfo.rtfd \
				FourSounds.tiff \
				FilterModule.gorm

# The module's C half (SndKit's Snd/SndView, plus the AppKit alert
# call) resolves against libraries the app links anyway; the bundle
# declares them of its own accord (the Linux bundle link line uses
# $(BUNDLE_LIBS), not the app-style $(INSTANCE)_OBJC_LIBS).  The same
# set the test tool links (test/GNUmakefile).
Filter_BUNDLE_LIBS =		-lSndKit -lMKPerformSndMIDI \
				-lgnustep-gui -lgnustep-base \
				-lstdc++ -lm

# Where 'make install' puts the bundle: the app's ModuleController
# search path is every library domain + /Resound, plus the app bundle.
Filter_INSTALL_DIR =	$(GNUSTEP_LIBRARY)/Resound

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
