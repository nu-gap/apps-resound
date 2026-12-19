#
# GNUstep build system for Resound (gnustep-make compatible).
#
# This is the bootstrap of the GNUstep build system.  Source files are
# added to Resound_OBJC_FILES / Resound_C_FILES step by step as they
# are ported from the Rhapsody/OpenStep code to GNUstep.  See
# docs/GNUSTEP_BUILD.md for the conventions and the current status of
# the file-by-file port.
#
# Build:
#   make -f GNUmakefile            (builds obj/Resound.app)
#   make -f GNUmakefile install    (installs into the SYSTEM domain, /System)
#
#
# The build is in-tree (the GNUstep makefiles of this Gershwin system
# expect the default build dir "."): the Resound.app bundle is created
# in the source tree, next to the source files.  The legacy resource
# files live in Resources/ (the canonical GNUstep app layout); the
# Resound.app directory itself is the in-tree build bundle.
#
include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN =	SYSTEM

APP_NAME=			Resound
PACKAGE_NAME=		Resound

# The custom Info.plist (merged into the generated Info-gnustep.plist
# via plmerge).  It must be named ResoundInfo.plist next to this
# GNUmakefile to be picked up automatically.
#
# On platforms where Foundation/AppKit ship as frameworks (e.g. a
# future macOS target) add:
#   Resound_FRAMEWORKS = -framework AppKit -framework Foundation
# On the GNUstep platform the gui+base shared libraries are linked
# automatically (NEEDS_GUI).

# Base directory of the resource files (nibs, icons, ...).
Resound_RESOURCE_FILES_DIR =	Resources

Resound_PRINCIPAL_CLASS=	NSApplication
Resound_APPLICATION_ICON=	Resound.tiff

# The main nib (NSMainNibFile): the Resound.gorm main model, converted
# from the 1998 Resound.nib (docs/RESOUND_SNDKIT_PLAN.md, NIB migration
# section).  It was left unset until the FileController unit landed,
# because loading it instantiates the FileController; since FU2 it is
# set (gnustep-make turns it into NSMainNibFile in the generated
# Info-gnustep.plist), so the app comes up with its 1998 main window.
# The ModuleController object in the nib comes up as the real class
# (in the build since the SndKit-leftovers unit; the port kept the
# 1998 NOT_COMPILING_WITH_MODULES switch in FileController.m active
# only to keep the app's call path out of the build until the module
# unit - Phase 3 re-enabled it, see docs/GNUSTEP_BUILD.md).
Resound_MAIN_MODEL_FILE = Resound

# Resource files (added step by step as they are migrated).
#
# Note: ResoundInfo.plist (next to this GNUmakefile) is a build-time
# input only - it is merged into the generated Info-gnustep.plist and
# is intentionally not copied into the bundle.
#
# The 1998 .nib files cannot be loaded by the GNUstep runtime, so the
# bundle carries the converted .gorm folders (produced with gormtool,
# gnustep/apps-gorm branch OPENSTEP_nib_support) - one per .nib, sitting
# side by side with the originals, which stay in the tree as the
# migration source.  Call sites use the logical name (no extension);
# Source/ResoundNibs.{h,m} resolves it per platform (a native build
# would bundle the .nib folders from this very list instead).
#
# The 1998 NeXT-Project-Builder Makefile's GLOBAL_RESOURCES is the
# bundle's resource set: the 13 NIBs, all 30 TIFFs and the
# Documentation folder.  The 14th .gorm below (error) is the one
# the 1998 release bundle shipped outside that list.  The TIFFs are
# looked up by extensionless name at runtime (the NIB image wells,
# FileController's pathForImageResource: for SoundViewCursor and
# Miniaturize, the old-style NXImage findImageNamed: call), so the
# files must land in the bundle's Resources directory to render -
# without them the 1998 icon set is silently invisible.
# gnustep-make copies directory resources recursively.
Resound_RESOURCE_FILES= \
	AttributesInspector.gorm \
	Console.gorm \
	Edit.gorm \
	error.gorm \
	File.gorm \
	InfoStringInspector.gorm \
	Inspector.gorm \
	MarksInspector.gorm \
	Module.gorm \
	Preferences.gorm \
	Resound.gorm \
	SelectionInspector.gorm \
	Volume.gorm \
	ZoomInspector.gorm \
	Resound.tiff \
	Miniaturize.tiff \
	NotPlaying.tiff \
	NotRecording.tiff \
	NotStopped.tiff \
	OneDown.tiff \
	OneUp.tiff \
	PauseOff.tiff \
	PauseOn.tiff \
	Playing.tiff \
	RecordFormat.tiff \
	Recording.tiff \
	SoundViewCursor.tiff \
	Stopped.tiff \
	TwoDown.tiff \
	TwoUp.tiff \
	down.tiff \
	downin.tiff \
	up.tiff \
	upin.tiff \
	aiff.tiff \
	au.tiff \
	backupsnd.tiff \
	iff.tiff \
	mp2.tiff \
	other.tiff \
	rmod.tiff \
	voc.tiff \
	wav.tiff \
	ResoundInfo.tiff \
	Documentation

#
# Sources (added step by step as they are ported to GNUstep)
#
# Classification of the original app sources against the GNUstep
# toolchain (Gershwin /System) - see docs/GNUSTEP_BUILD.md for details.
#
# SndKit and its portaudio performance backend, from the pinned
# third_party/MusicKit submodule (see docs/GNUSTEP_BUILD.md, SndKit).
# Needed by the file-I/O category (Source/Sound-ResoundSound.m) and,
# as the migration progresses, by everything that touches sound objects.
# (Strict v2: per-product libraries for an app's ObjC code go into
# $(INSTANCE)_OBJC_LIBS, which feeds ADDITIONAL_OBJC_LIBS and hence
# the app link line; $(INSTANCE)_LIBS is for library products.)
Resound_OBJC_LIBS = -lSndKit -lMKPerformSndMIDI -lstdc++ -lm

# READY (compiles and links against the GNUstep toolchain):
# All 26 of the 1998 CLASSES files are in the build - the bootstrap
# four, the SoundKit-port units, the twelve SndKit-leftovers files and
# the PreferencesManager (both 2026-11-14; see docs/GNUSTEP_BUILD.md).
# The 2026-12 port files (ResoundMissingClasses, ModulePortFix) are
# not 1998 classes: they plug runtime gaps around them (ADR 0031).
Resound_OBJC_FILES= \
	Source/Resound_main.m \
	Source/Extra.m \
	Source/ModuleMenuNode.m \
	Source/Sound-ResoundSound.m \
	Source/SoundDocumentTable.m \
	Source/FileController.m \
	Source/ResoundScrollView.m \
	Source/ResoundMissingClasses.m \
	Source/SoundManager.m \
	Source/MiscVolumeMeter.m \
	Source/ResoundMiscVolumeMeter.m \
	Source/MiscSoundTracker.m \
	Source/ConsoleManager.m \
	Source/MiscSoundView.m \
	Source/MiscSoundViewRuler.m \
	Source/ResoundMiscSoundView.m \
	Source/ResoundNibs.m \
	Source/AttributesInspector.m \
	Source/EditController.m \
	Source/InfoStringInspector.m \
	Source/InspectorManager.m \
	Source/MarksInspector.m \
	Source/Module.m \
	Source/ModulePortFix.m \
	Source/ModuleController.m \
	Source/ModuleSound.m \
	Source/ModuleSoundView.m \
	Source/PreferencesManager.m \
	Source/SelectionInspector.m \
	Source/VolumeController.m \
	Source/ZoomInspector.m

Resound_C_FILES= \
	Source/fft.c

# NOT PART OF THE APP (not in the 1998 CLASSES list, see
# docs/GNUSTEP_BUILD.md): MiscTapper/MiscVolumeLight (MiscKit
# helpers), the Source/Modules/** tree (own build targets, Phase 3),
# the Source/FileType.subproj legacy readers (dropped by decision),
# and Source/streams (Phase 4).

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/application.make

-include GNUmakefile.postamble
