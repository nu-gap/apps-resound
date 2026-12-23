# Upstream patches

This project carries small port patches for three pinned third-party
codebases, all kept in `patches/`:

- **leighsmith/MusicKit** (the SndKit source, vendored as the pinned
  `third_party/MusicKit` submodule): eleven fixes - four to build on
  modern toolchains and non-x86 architectures, one for running on
  machines with half-duplex audio devices, four for runtime
  correctness of the recording, conversion and pasteboard paths that
  the port exercises (including the stream auto-stop deadlock), one
  one-shot macOS hosttime diagnostic, and one that strips the Xcode
  project file's stale VST plugin references (the macOS build path;
  inert on the GNUstep build, which never reads the project file).
  Applied by `third_party/build-sndkit.sh` so the submodule stays
  pristine.
- **the hermetic GNUstep stack** (pinned source commits, built into the CI
  prefix by `.github/workflows/build.yml`; there is no submodule — the CI
  fetches the trees, and the stack build step applies the patches to the fetch):
  one lifetime-semantics fix in gnustep-gui that Resound's 1998 code (which must
  stay byte-identical) depends on, plus a serialization-determinism fix in the
  same library for reproducible `.gorm` conversion.
- **gnustep/apps-gorm** (the `gormtool` nib→gorm converter, pinned source
  commit; a dev-time tool — the CI validates the files it produces but never
  builds or runs it): a main-menu rename and a deterministic object-graph walk,
  so converting the same 1998 Resound `.nib` twice yields byte-identical `.gorm`
  files; plus a string-encoding fix that decodes each string per the writer's
  system version, so the UTF-8 strings in the Rhapsody-stamped 1998 Resound
  archives stop converting to mojibake.

MusicKit patches apply from the repository root:

```sh
patch -p1 < patches/MusicKit-0001-vdsp-arch-guard.diff
patch -p1 < patches/MusicKit-0002-portmidi-timeproc-cast.diff
patch -p1 < patches/MusicKit-0003-retrievedriverlist-advance.diff
patch -p1 < patches/MusicKit-0004-streamrecorder-threshold.diff
patch -p1 < patches/MusicKit-0005-sndconvert-resample-buffer.diff
patch -p1 < patches/MusicKit-0006-snd-initwithdata-64bit-swap.diff
patch -p1 < patches/MusicKit-0007-xcodeproj-vst-stale-refs.diff
patch -p1 < patches/MusicKit-0008-sndkitconfig.diff
patch -p1 < patches/MusicKit-0009-macosx-hosttime-diagnostic-once.diff
patch -p1 < patches/MusicKit-0010-sndstreammanager-callback-stop.diff
patch -p1 < patches/MusicKit-0011-sndkit-arch-flags.diff
```

The GNUstep patches apply from the root of the fetched libs-gui tree
(which is exactly what the CI stack build step does; the `--dry-run`
first, so a stale patch fails the build before it half-applies):

```sh
cd libs-gui-gui-0_33_0
patch -p1 --dry-run < ../GNUstep-0003-gsnibcontainer-deterministic-serialization.diff
patch -p1 < ../GNUstep-0003-gsnibcontainer-deterministic-serialization.diff
```

The apps-gorm patches apply the same way from the root of a source
checkout of the pinned converter (`d11b5291`, branch
`OPENSTEP_nib_support`; a dev-time recipe — see the *apps-gorm*
section below):

```sh
cd apps-gorm-d11b5291
patch -p1 --dry-run < ../Gorm-0001-nibwrapperloader-mainmenu-and-deterministic-load.diff
patch -p1 < ../Gorm-0001-nibwrapperloader-mainmenu-and-deterministic-load.diff
patch -p1 --dry-run < ../Gorm-0002-openstepnibreader-string-encoding-per-system-version.diff
patch -p1 < ../Gorm-0002-openstepnibreader-string-encoding-per-system-version.diff
```

(When a fix lands upstream, drop the corresponding patch and bump the
pin — for the stack, that means `GNUSTEP_STACK_REV` in
`.github/workflows/build.yml`; the converter pin is the checkout this
project converts from, recorded in `docs/RESOUND_SNDKIT_PLAN.md`.)

---

## 1. `SndKit/vDSP.c`: guard the x86-only SSE file (patch 0001)

**Submitted upstream:** leighsmith/MusicKit issue [#2](https://github.com/leighsmith/MusicKit/issues/2) (2026-11-03).  When it lands, drop `patches/MusicKit-0001-vdsp-arch-guard.diff` on the submodule bump.

**Suggested issue title:** *SndKit fails to build on non-x86
architectures: `vDSP.c` unconditionally includes the x86 SSE intrinsics*

**Symptom** (any non-x86 target, e.g. aarch64 Linux; the same include
`#error`s on Apple Silicon):

```
vDSP.c:13:10: fatal error: 'xmmintrin.h' file not found   (or)
/usr/lib/llvm-14/lib/clang/14.0.6/include/xmmintrin.h:14:2:
  error: "This header is only meant to be used on x86 and x64 architecture"
```

**Explanation.** `Frameworks/SndKit/vDSP.c` is a local reimplementation
of a subset of Apple's vDSP, documented in its header comment as
"emulating the behaviour of Apple's vDSP library on **Intel SSE2
architecture**".  It `#include <xmmintrin.h>` unconditionally (line 13)
and is listed in `SndKit_C_FILES`, so every SndKit build compiles it —
on every architecture.  On anything but x86/x86_64 the include aborts
the whole framework build.

The `vDSP_*` functions it provides are only referenced from
`SndAudioBuffer.m`, and only under `#if defined(__APPLE_CC__) ||
(__i386__ && __GNUC__)` — i.e. on non-x86 targets the file contributes
nothing.  Wrapping it in an x86 architecture guard is therefore the
minimal safe change: it compiles to an empty translation unit on
aarch64 (and friends) and is byte-for-byte unchanged on x86.

**Proposed fix:**

```diff
diff --git a/MusicKit/Frameworks/SndKit/vDSP.c b/MusicKit/Frameworks/SndKit/vDSP.c
index b7bcbbb..779dfdf 100644
--- a/MusicKit/Frameworks/SndKit/vDSP.c
+++ b/MusicKit/Frameworks/SndKit/vDSP.c
@@ -9,6 +9,7 @@
 
   Copyright (c) 2010 The MusicKit Project. All Rights Reserved.
 */
+#if defined(__i386__) || defined(__x86_64__)
 #include "vDSP.h"
 #include <xmmintrin.h>
 
@@ -226,3 +227,4 @@ void vDSP_dotpr(const float input1[],
 #ifdef __cplusplus
 }
 #endif
+#endif /* defined(__i386__) || defined(__x86_64__) */
```

(Alternative: guard only the intrinsics `#include` and the
`USE_INTRINSICS` branches, keeping the GCC vector-type scalar code,
which would also work on ARM.  The full-file guard is simpler and
matches the consumers' existing `__i386__` condition.)

---

## 2. `MKPerformSndMIDI_portaudio/PerformMIDI.m`: incompatible function pointer type (patch 0002)

**Submitted upstream:** leighsmith/MusicKit issue [#3](https://github.com/leighsmith/MusicKit/issues/3) (2026-11-03).  When it lands, drop `patches/MusicKit-0002-portmidi-timeproc-cast.diff` on the submodule bump.

**Suggested issue title:** *`MKPerformSndMIDI_portaudio` fails with
Clang 16+: `TIME_PROC` is an incompatible function pointer type
(error since Clang 16)*

**Symptom** (Clang >= 16 — including Apple Clang on current macOS —
in C/ObjC):

```
PerformMIDI.m:246:9: error: incompatible function pointer types
  passing 'long (*)(void *)' to parameter of type
  'PmTimeProcPtr' (aka 'int (*)(void *)')
  [-Wincompatible-function-pointer-types]
```

(two occurrences: `Pm_OpenInput`, line 246, and `Pm_OpenOutput`,
line 257; Clang < 16 reports the same code as a warning)

**Explanation.** `Pt_Time` (porttime) returns `PtTimestamp`
(`int32_t`) and takes no argument; PortMIDI's callback type is
`typedef int32_t (*PmTimeProcPtr)(void *time_info)`.  The macro
casts through an intermediate `long (*)(void *)`, which does not
match.  Clang 16 promoted
`-Wincompatible-function-pointer-types` from a warning to an error
in C and Objective-C, so any recent Clang build of the portaudio
backend (and hence of SndKit, which links it) fails.

**Proposed fix** — cast directly to the declared callback type (the
exact type of the parameters at both call sites).  The behaviour is
unchanged: the callback is invoked as declared and its argument is
ignored by `Pt_Time`, exactly as it already was; only the
intermediate, mismatched type is removed.

```diff
diff --git a/MusicKit/Frameworks/PlatformDependent/MKPerformSndMIDI_portaudio/PerformMIDI.m b/MusicKit/Frameworks/PlatformDependent/MKPerformSndMIDI_portaudio/PerformMIDI.m
index ad36c0dd..b47aee02 100644
--- a/MusicKit/Frameworks/PlatformDependent/MKPerformSndMIDI_portaudio/PerformMIDI.m
+++ b/MusicKit/Frameworks/PlatformDependent/MKPerformSndMIDI_portaudio/PerformMIDI.m
@@ -45,7 +45,7 @@ static PortMidiStream *inputStream;
 static PortMidiStream *outputStream;
 static long outputLatency = 10;
 
-#define TIME_PROC ((long (*)(void *)) Pt_Time)
+#define TIME_PROC ((PmTimeProcPtr) Pt_Time)
 #define TIME_INFO NULL
```

---

## 3. `MKPerformSndMIDI_portaudio/PerformSound.m`: infinite loop in `retrieveDriverList` with half-duplex devices (patch 0003)

**Submitted upstream:** leighsmith/MusicKit issue [#4](https://github.com/leighsmith/MusicKit/issues/4) (2026-11-06).  When it lands, drop `patches/MusicKit-0003-retrievedriverlist-advance.diff` on the submodule bump.

**Suggested issue title:** *`SNDInit` hangs forever (100% CPU) when PortAudio enumerates a playback-only or capture-only device*

**Symptom** (any machine whose PortAudio device list contains a device with
zero channels on the side being queried — e.g. the Raspberry Pi 500, whose
two HDMI `vc4-hdmi` cards are playback-only): the first SndKit audio
initialisation (`SNDInit` → `retrieveDriverList(FALSE)` for the input list)
never returns; one thread spins at 100% CPU forever. During
`Pa_Initialize` the log first shows the usual harmless
`jack server is not running or cannot be started` messages, then goes
silent. Any code path that triggers a native-format query
(`+[Snd nativeFormat]`, `convertToNativeFormat`, …) hangs with it.

**Explanation.** `retrieveDriverList` reuses one variable, `driverIndex`,
for two roles: the loop counter over the device table *and* the write
position in the returned `driverList` array. The `driverIndex++` sits
inside the `if` that tests whether a device matches (output channels for
the output list, input channels for the input list), so a non-matching
device — e.g. a playback-only HDMI card in the *input* list — is tested
forever: the compiled loop jumps back to the condition without advancing.
On machines where every enumerated device is full-duplex (typical laptops
with mic + speaker, where the ALSA hw device and the Pulse/PipeWire
"pulse"/"default" devices all have both) the two roles happen to agree
and the bug is invisible, which is why the 2001-vintage code shipped.

The sibling MIDI code in the same backend (`PerformMIDI.m`,
`SNDGetAvailableDriverNames`) already uses the correct two-variable
pattern (`deviceIndex` for the loop, `availableDriverIndex` for the
array); the sound side simply never got the same treatment.

**Proposed fix** — split the two roles: loop with a `deviceIndex` that
always advances, write matches into `driverList[driverIndex]` as before.
The returned array is byte-for-byte identical to before on any machine
where the old code worked (the match set is unchanged); the only
behavioural change is that the loop now terminates on machines with
half-duplex devices.

```diff
diff --git a/MusicKit/Frameworks/PlatformDependent/MKPerformSndMIDI_portaudio/PerformSound.m b/MusicKit/Frameworks/PlatformDependent/MKPerformSndMIDI_portaudio/PerformSound.m
index 63e0e804..bcaa9ee7 100644
--- a/MusicKit/Frameworks/PlatformDependent/MKPerformSndMIDI_portaudio/PerformSound.m
+++ b/MusicKit/Frameworks/PlatformDependent/MKPerformSndMIDI_portaudio/PerformSound.m
@@ -70,6 +70,7 @@ static float *lastRecvdInputBuffer = NULL;
 static const char **retrieveDriverList(BOOL forOutputDevices)
 {
     int driverIndex = 0;
+    int deviceIndex = 0;
     numOfDevices = Pa_GetDeviceCount();
     char **driverList;
 
@@ -83,8 +84,9 @@ static const char **retrieveDriverList(BOOL forOutputDevices)
           return NULL;
     }
     driverIndex = 0;
-    while (driverIndex < numOfDevices) {
-	const PaDeviceInfo *deviceInfo = Pa_GetDeviceInfo(driverIndex);
+    deviceIndex = 0;
+    while (deviceIndex < numOfDevices) {
+	const PaDeviceInfo *deviceInfo = Pa_GetDeviceInfo(deviceIndex);
         const char *name = deviceInfo->name;
         char *deviceName;
 
@@ -104,6 +106,7 @@ static const char **retrieveDriverList(BOOL forOutputDevices)
 	    driverList[driverIndex] = deviceName;
 	    driverIndex++;
 	}
+        deviceIndex++;
     }
     driverList[driverIndex] = NULL;
     return (const char **) driverList;
```

---

## 4. `SndKit/SndStreamRecorder.{h,m}`: expose the recorder's trigger threshold (patch 0004)

**Submitted upstream:** leighsmith/MusicKit issue [#5](https://github.com/leighsmith/MusicKit/issues/5) (2026-11-06).  When it lands, drop `patches/MusicKit-0004-streamrecorder-threshold.diff` on the submodule bump.

**Suggested issue title:** *`SndStreamRecorder` offers no way to set the
recording start-trigger threshold; a non-positive threshold (record from
the first buffer) is unreachable*

**Explanation.** `SndStreamRecorder` is a thin facade over the internal
`SndAudioProcessorRecorder`, and the one knob a caller needs is not
re-exported: `setStartTriggerThreshold:` exists only on the internal
processor.  The default is `0.002f` — the recorder waits for a sample
above that amplitude before it starts saving buffers.  A caller that
wants the classic "record whatever comes in for the duration" behaviour
(what the legacy NeXT SoundKit `Sound record:` did, and what Resound
needs on a silent or quiet input) cannot express it: there is no way to
reach the internal processor through the facade.

**Proposed fix** — re-export the existing setter as a pass-through on
the facade (matching the way the facade already forwards
`startRecording`/`stopRecording`/`delegate`):

```diff
diff --git a/MusicKit/Frameworks/SndKit/SndStreamRecorder.h b/MusicKit/Frameworks/SndKit/SndStreamRecorder.h
index 1835b010..cfa26090 100644
--- a/MusicKit/Frameworks/SndKit/SndStreamRecorder.h
+++ b/MusicKit/Frameworks/SndKit/SndStreamRecorder.h
@@ -78,6 +78,15 @@
 */
 - (BOOL) startRecording;
 
+/*! 
+  @brief   Sets the amplitude threshold the recorder waits for before it
+           starts saving buffers.  Passed through to the internal recording
+           processor; a non-positive threshold records from the first
+           buffer unconditionally.
+  @param      amplitudeThreshold
+*/
+- (void) setStartTriggerThreshold: (float) amplitudeThreshold;
+
 /*! 
   @brief   Starts the record-to-disk routines.
   @param      filename
diff --git a/MusicKit/Frameworks/SndKit/SndStreamRecorder.m b/MusicKit/Frameworks/SndKit/SndStreamRecorder.m
index 10ee8fe0..c5d75b66 100644
--- a/MusicKit/Frameworks/SndKit/SndStreamRecorder.m
+++ b/MusicKit/Frameworks/SndKit/SndStreamRecorder.m
@@ -66,6 +66,19 @@
     return [recorder startRecording];
 }
 
+////////////////////////////////////////////////////////////////////////////////
+// setStartTriggerThreshold:
+//
+// Pass-through to the internal recording processor: the amplitude a sample
+// must exceed before the recorder starts saving buffers.  A non-positive
+// threshold records from the first buffer unconditionally.
+////////////////////////////////////////////////////////////////////////////////
+
+- (void) setStartTriggerThreshold: (float) amplitudeThreshold
+{
+    [recorder setStartTriggerThreshold: amplitudeThreshold];
+}
+
 ////////////////////////////////////////////////////////////////////////////////
 // stopRecordingAndDisconnectFromStream:
 ////////////////////////////////////////////////////////////////////////////////
```

---

## 5. `SndKit/SndConvert.m`: temp buffer overflow in cross-rate `convertToSampleFormat:` (patch 0005)

**Submitted upstream:** leighsmith/MusicKit issue [#6](https://github.com/leighsmith/MusicKit/issues/6) (2026-11-06).  When it lands, drop `patches/MusicKit-0005-sndconvert-resample-buffer.diff` on the submodule bump.

**Suggested issue title:** *`free(): invalid pointer` abort in
`SndChangeSampleRate`/`resample`: the cross-rate conversion's temporary
buffer is sized a few bytes too small*

**Symptom.** A sample-rate conversion
(`-[Snd convertToSampleFormat:samplingRate:channelCount:]` on a
non-empty sound) aborts the process with `free(): invalid pointer`
(SIGABRT) in `free()` from inside `resample()` (SndResample.m) —
deterministically for some input lengths and clean for others (on the
Raspberry Pi: an 8.0 s 2-ch/44.1 kHz float capture converted to
8 kHz mono aborts 3/3; 6 s of the same capture converts fine).  The
abort reproduces for any cross-rate conversion of a sound whose
in-memory data is float32 — SndKit's in-memory format for both
file-loaded and freshly recorded sounds — and the crash only became
visible once recording produced such sounds (Resound Phase 2 unit 1b).

**Explanation.** In the six-argument
`-[SndAudioBuffer(SampleConversion) convertToSampleFormat:channelCount:
samplingRate:useLargeFilter:interpolateFilter:useLinearInterpolation:]`,
the temporary output buffer is sized from the input:

```objc
long numOfSamples = sampleFrames * format.channelCount;
NSMutableData *toData = [NSMutableData dataWithLength:
    numOfSamples * stretchFactor * SndSampleWidth(SND_FORMAT_LINEAR_16)];
```

but the consumer, `SndChangeSampleRate()`, requests
`(int)(stretchFactor * fromSound.frameCount) + 1` output frames and
`resample()` writes up to exactly that many — one *more* frame than the
buffer expression rounds to (and the `dataWithLength:` truncation
shaves the fractional samples off the allocation as well).  The write
therefore overruns `toData` by a few bytes; the run-away bytes land in
the header of the malloc chunk that `resample()` allocates directly
after it (its own `X1S`/`Y1S` filter buffers, malloc'd immediately after
`toData`), and the subsequent `free()` of that chunk aborts the
process.  Whether a given conversion trips it depends on how the
double multiply rounds for its particular frame count, which is why the
crash looked duration-dependent.  Same-rate conversions are unaffected:
they take the `memmove` branch of `SndChangeSampleRate` and never
allocate this buffer, which is why same-rate-only file round-trip tests
never caught it.

Note the 16-bit width in the expression is *correct* — `resample()`
always reads the source in its native format and writes 16-bit linear
out, so the buffer must be sized in 16-bit samples; only the frame
count term was wrong.

**Proposed fix** — size the buffer from the same expression
`SndChangeSampleRate()` uses to request output frames:

```diff
diff --git a/MusicKit/Frameworks/SndKit/SndConvert.m b/MusicKit/Frameworks/SndKit/SndConvert.m
index d9d44c06..25f75226 100644
--- a/MusicKit/Frameworks/SndKit/SndConvert.m
+++ b/MusicKit/Frameworks/SndKit/SndConvert.m
@@ -684,8 +684,16 @@ int SndChangeSampleType(void *fromPtr, void *toPtr, SndSampleFormat fromDataForm
     if (format.sampleRate != toSampleRate) {
 	double stretchFactor = toSampleRate / format.sampleRate;
 	long sampleFrames = [self lengthInSampleFrames];
-	long numOfSamples = sampleFrames * format.channelCount;
-	NSMutableData *toData = [NSMutableData dataWithLength: numOfSamples * stretchFactor * SndSampleWidth(SND_FORMAT_LINEAR_16)];
+	/* SndChangeSampleRate() below requests (floor(stretchFactor * sampleFrames) + 1)
+	 * output frames and resample() writes up to that many, so the temporary
+	 * buffer must be sized for that worst case.  The original expression
+	 * (sampleFrames * channelCount * stretchFactor * 16-bit width) truncates
+	 * below the write for some input durations; the few-byte overflow then
+	 * lands in the header of the malloc chunk directly after it (the
+	 * resample()'s own X1S/Y1S buffers) and the subsequent free() aborts
+	 * with "free(): invalid pointer".  See docs/UPSTREAM_PATCHES.md. */
+	long toNumOfSamples = ((long)(sampleFrames * stretchFactor) + 1) * format.channelCount;
+	NSMutableData *toData = [NSMutableData dataWithLength: toNumOfSamples * SndSampleWidth(SND_FORMAT_LINEAR_16)];
 	void *fromDataPtr = [data mutableBytes];
 	void *toDataPtr = [toData mutableBytes];
```

The same `+ 1` pattern exists in the streaming path
(`convertBytes:intoFrameRange:fromFormat:channelCount:samplingRate:`,
used when a sound plays through a buffer at a different rate); Resound
never reaches it (playback is same-rate) and it writes into the sound's
own buffer rather than a malloc'd temp, so it is left alone here.

---

## 6. `SndKit/Snd.m`: the AU header read in `initWithData:` is 64-bit-wrong (patch 0006)

**Submitted upstream:** leighsmith/MusicKit issue [#7](https://github.com/leighsmith/MusicKit/issues/7) (2026-11-19).  When it lands, drop `patches/MusicKit-0006-snd-initwithdata-64bit-swap.diff` on the submodule bump.

**Suggested issue title:** *`-[Snd initWithData:]` decodes to nil on 64-bit platforms: the AU header's `int` fields are swapped with `NSSwapBigLongToHost`*

**Symptom.** On a 64-bit host (aarch64; the analysis is the same on
x86_64), `-[Snd initWithData:]` — the manual AU decode behind every
pasteboard sound read — fails its magic check and returns nil for every
SndKit-encoded payload, so every read of a sound *through the
pasteboard* comes back empty: `SndView readSelectionFromPasteboard:`
("Could not paste sound"), the app's paste
(`ResoundMiscSoundView paste:`), and the Mix module's "Mix In" (Phase 3
unit 2).  The payload itself is fine — a raw `dataForType:` on the
pasteboard returns exactly the bytes the writing side stored, and the
writer (`-dataEncodedAsFormat:`) already uses the correct 32-bit swaps
for the same six header fields — so the failure is in the decoder.  File
loading is unaffected (it goes through libsndfile, not this manual AU
path).  The defect surfaced on 2026-11-18 while porting the Mix module,
on a 64-bit little-endian build of the same pinned snapshot.

**Explanation.** `initWithData:` (Snd.m) reads the six AU header
fields into `int` locals — the upstream source carries the TODO "need to
ensure these are all 4 bytes long" for exactly these — but swaps them
with `NSSwapBigLongToHost()`.  Two defects stack:

1. **The swap is the wrong width.** On a 32-bit host `long` is 4 bytes,
   so the macro is the correct 32-bit swap.  On a 64-bit host `long` is
   8 bytes: the macro zero-extends the 4-byte value, byte-reverses all
   8 bytes, and the narrowing back to `int` keeps the low 32 bits —
   which are zero.  The probe (first 4 bytes of an encoded payload on
   aarch64): raw `0x646e732e`; `NSSwapBigLongToHost` →
   `0x00000000`; `NSSwapBigIntToHost` → `0x2e736e64` (= `SND_MAGIC`).
   `magic` becomes 0, the check fails, the initializer returns nil.
2. **The last three fields never swap into their locals.**
   `dataFormat`/`sampleRate`/`channelCount` are swapped directly into
   the `soundFormat` struct, leaving the locals holding the
   byte-reversed values; the frame count is then derived from the
   *locals*: `soundFormat.frameCount =
   SndBytesToFrames(dataSize, channelCount, dataFormat)`.  In an
   isolation build with only defect 1 fixed (all six at the 32-bit
   width, struct assignments unchanged), the decode came back with
   format/rate/channels correct but `frameCount` 0: the `dataSize`
   local is 8, but the `channelCount` local is still the byte-reversed
   `0x01000000`, so 8 ÷ (0x01000000 × 2 bytes) = 0 on little-endian —
   and the `soundFormat` (frameCount 0) sizes the decoded buffer to 0
   bytes (NULL `bytes`).  In the unpatched code defect 1's zeroed
   `dataSize` divides to 0 the same way, and on big-endian the
   un-swapped locals are host order, so defect 2 shows nothing.
   Confirmed in the disassembly of the built framework: the locals are
   passed to `SndBytesToFrames` as plain stack loads, without a byte
   reversal for the last three (unlike the first three, which `rev`
   into their locals).  So with only defect 1 fixed, the decode
   produced a sound with 0 frames and NULL buffer bytes — a segfault
   waiting for any consumer of `[snd bytes]` (the Mix module's DSP is
   one).

On the 1998 platform both defects are latent: 32-bit big-endian PowerPC,
where the "swap" is the identity and `long` is 4 bytes — so the code
only breaks on 64-bit hosts, which postdate the codebase (macOS gained
64-bit userland in 2007; the port's aarch64 home is 64-bit by
construction).  On little-endian, defect 1 fires first (nil); on
big-endian, the un-swapped locals of defect 2 are host order, so only
defect 1 (zeroed fields) would show.

**Proposed fix** — the 32-bit swap for all six fields, and the last
three swapped into their locals first (the pattern the first three
already use), so the struct *and* the `SndBytesToFrames` call both see
host order:

```diff
diff --git a/MusicKit/Frameworks/SndKit/Snd.m b/MusicKit/Frameworks/SndKit/Snd.m
index 7cba3571..7e57e4a8 100644
--- a/MusicKit/Frameworks/SndKit/Snd.m
+++ b/MusicKit/Frameworks/SndKit/Snd.m
@@ -217,22 +217,41 @@
     if([self init] == nil)
 	return nil;
     
+    /* All six AU header fields are 32-bit ints (see the TODO above),
+       so the 32-bit swap is the correct one.  The 64-bit variant
+       (NSSwapBigLongToHost) is wrong on a 64-bit host: long is 8
+       bytes there, so it zero-extends the int before swapping and the
+       swap back to int is all-zero - the magic check fails and every
+       -initWithData: decodes to nil (or to an empty, UNSPECIFIED
+       sound).  The writer, -dataEncodedAsFormat:, uses the 32-bit
+       swap, so the pair only round-trips when both use the same size.
+       The first three fields swap into their locals (the pattern the
+       magic check relies on); the last three must do the same, not
+       only the struct: SndBytesToFrames() below is called with the
+       locals, and on a little-endian host an un-swapped local is the
+       byte-reversed value (a 1-channel sound reads as 0x01000000
+       channels), which makes the frame count divide to zero.  On
+       big-endian hosts the un-swapped local is host order, which is
+       why the 1998 build never noticed. */
     [soundData getBytes: &magic range: NSMakeRange(0, AU_FORMAT_INT_LENGTH)]; /* first integer */
-    magic = NSSwapBigLongToHost(magic);
+    magic = NSSwapBigIntToHost(magic);
     
     if (magic != SND_MAGIC)     // Verify we do have a .au/.snd file.
 	return nil;
     	
     [soundData getBytes: &dataLocation range: NSMakeRange(AU_FORMAT_INT_LENGTH * 1, AU_FORMAT_INT_LENGTH)]; /* second integer */
-    dataLocation = NSSwapBigLongToHost(dataLocation);
+    dataLocation = NSSwapBigIntToHost(dataLocation);
     [soundData getBytes: &dataSize range: NSMakeRange(AU_FORMAT_INT_LENGTH * 2, AU_FORMAT_INT_LENGTH)]; /* third integer */
-    dataSize = NSSwapBigLongToHost(dataSize);
+    dataSize = NSSwapBigIntToHost(dataSize);
     [soundData getBytes: &dataFormat range: NSMakeRange(AU_FORMAT_INT_LENGTH * 3, AU_FORMAT_INT_LENGTH)]; /* fourth integer */
-    soundFormat.dataFormat = NSSwapBigLongToHost(dataFormat);
+    dataFormat = NSSwapBigIntToHost(dataFormat);
+    soundFormat.dataFormat = dataFormat;
     [soundData getBytes: &sampleRate range: NSMakeRange(AU_FORMAT_INT_LENGTH * 4, AU_FORMAT_INT_LENGTH)]; /* fifth integer */
-    soundFormat.sampleRate = NSSwapBigLongToHost(sampleRate);
+    sampleRate = NSSwapBigIntToHost(sampleRate);
+    soundFormat.sampleRate = sampleRate;
     [soundData getBytes: &channelCount range: NSMakeRange(AU_FORMAT_INT_LENGTH * 5, AU_FORMAT_INT_LENGTH)]; /* sixth integer */
-    soundFormat.channelCount = NSSwapBigLongToHost(channelCount);
+    channelCount = NSSwapBigIntToHost(channelCount);
+    soundFormat.channelCount = channelCount;
     soundFormat.frameCount = SndBytesToFrames(dataSize, channelCount, dataFormat);
  
     infoStringLength = dataLocation - (AU_FORMAT_INT_LENGTH * 6); // gap between the header and data location is the info string.
```

---

## 7. `MusicKit.xcodeproj`: the SndKit target references the deleted VST plugin sources (patch 0007)

**Submitted upstream:** leighsmith/MusicKit issue [#8](https://github.com/leighsmith/MusicKit/issues/8) (2026-11-30).  When it lands, drop `patches/MusicKit-0007-xcodeproj-vst-stale-refs.diff` on the submodule bump.  The GNUstep build never reads the project file, so the patch exists purely for the macOS build path (`docs/GNUSTEP_BUILD.md` § macOS).

**Suggested issue title:** *SndKit Xcode target fails to build: project file still references the deleted VST plugin sources*

**Symptom.** Building the `SndKit (Framework)` target of
`MusicKit/MusicKit.xcodeproj` with `xcodebuild` fails on the target's
three VST plugin steps - three "No such file or directory" failures,
and nothing else:

```
CompileC ... SndVSTController.o
    Frameworks/PlatformDependent/VSTPlugins/SndVSTController.m
    .../VSTPlugins/SndVSTController.m: No such file or directory
CompileC ... SndVSTProcessor.o
    Frameworks/PlatformDependent/VSTPlugins/SndVSTProcessor.mm
    .../VSTPlugins/SndVSTProcessor.mm: No such file or directory
CpHeader ... SndKit.framework/.../Headers/SndVSTProcessor.h
    Frameworks/PlatformDependent/VSTPlugins/SndVSTProcessor.h
    .../VSTPlugins/SndVSTProcessor.h: No such file or directory
(3 failures)
```

(All the other files in the target compile; the failure was found on
Mac OS X 10.6.8, Xcode 3.2.6, GCC 4.2, the `Deployment`
configuration, while building SndKit for a downstream audio
verification run - the Resound project, `nu-gap/apps-resound`,
vendors MusicKit as a pinned submodule).  The stale entries live in
the target's build phases, which are shared by all five build
configurations, so every `xcodebuild` of the SndKit target fails, on
any macOS, with any Xcode version.

**Explanation.** The `VSTPlugins/` directory is gone from the tree -
the VST plugin sources were deleted from the repository (and the
GNUmakefile-based build carries no VST references at all, which is
why the autotools path never hits this) - but the project file still
lists the three files: four `PBXBuildFile` entries, four
`PBXFileReference` entries, the whole "VST Plugins" group block and
its reference in the parent `AudioProcessors` group, plus the
corresponding references in the Sources and Headers build phases - 24
lines in total.

**Proposed fix** - remove the 24 stale lines (the diff below; it
applies with `patch -p1` from the MusicKit root).  `plutil -lint`
passes before and after, and no VST reference remains in the project
file; nothing else in the target or the project references the files,
so the removal is complete.

```diff
diff --git a/MusicKit/MusicKit.xcodeproj/project.pbxproj b/MusicKit/MusicKit.xcodeproj/project.pbxproj
index a6d3e6cf..4ff196eb 100644
--- a/MusicKit/MusicKit.xcodeproj/project.pbxproj
+++ b/MusicKit/MusicKit.xcodeproj/project.pbxproj
@@ -213,10 +213,6 @@
 		D80151DF0FA64D47002FB882 /* MKUnitGenerators.framework in Frameworks */ = {isa = PBXBuildFile; fileRef = D85F905207DFE7D4009DC57B /* MKUnitGenerators.framework */; };
 		D80151E00FA64D47002FB882 /* MusicKit.framework in Frameworks */ = {isa = PBXBuildFile; fileRef = D825564A05A211B400B0192B /* MusicKit.framework */; };
 		D80151E10FA64D47002FB882 /* SndKit.framework in Frameworks */ = {isa = PBXBuildFile; fileRef = D82AC3B905A0F6DA00780F57 /* SndKit.framework */; };
-		D80246EE122EB60F00A88264 /* SndVSTController.h in Headers */ = {isa = PBXBuildFile; fileRef = D80246EA122EB60F00A88264 /* SndVSTController.h */; };
-		D80246EF122EB60F00A88264 /* SndVSTController.m in Sources */ = {isa = PBXBuildFile; fileRef = D80246EB122EB60F00A88264 /* SndVSTController.m */; };
-		D80246F0122EB60F00A88264 /* SndVSTProcessor.h in Headers */ = {isa = PBXBuildFile; fileRef = D80246EC122EB60F00A88264 /* SndVSTProcessor.h */; settings = {ATTRIBUTES = (Public, ); }; };
-		D80246F1122EB60F00A88264 /* SndVSTProcessor.mm in Sources */ = {isa = PBXBuildFile; fileRef = D80246ED122EB60F00A88264 /* SndVSTProcessor.mm */; };
 		D804E064063DB32C0098E73C /* SndPlaying.m in Sources */ = {isa = PBXBuildFile; fileRef = D804E063063DB32C0098E73C /* SndPlaying.m */; };
 		D80DA57D0764C8A20052DFAF /* MKPerformSndMIDI.framework in Frameworks */ = {isa = PBXBuildFile; fileRef = D84395E9059FAA450054BEEE /* MKPerformSndMIDI.framework */; };
 		D80DA57E0764C8A20052DFAF /* SndKit.framework in Frameworks */ = {isa = PBXBuildFile; fileRef = D82AC3B905A0F6DA00780F57 /* SndKit.framework */; };
@@ -1513,10 +1509,6 @@
 		D80151CD0FA64B77002FB882 /* playpart.m */ = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = sourcecode.c.objc; name = playpart.m; path = Examples/playpart/playpart.m; sourceTree = "<group>"; };
 		D80151CE0FA64B77002FB882 /* playpart_main.m */ = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = sourcecode.c.objc; name = playpart_main.m; path = Examples/playpart/playpart_main.m; sourceTree = "<group>"; };
 		D80151D50FA64BAD002FB882 /* README.txt */ = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = text; name = README.txt; path = Examples/playpart/README.txt; sourceTree = "<group>"; };
-		D80246EA122EB60F00A88264 /* SndVSTController.h */ = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = sourcecode.c.h; name = SndVSTController.h; path = Frameworks/PlatformDependent/VSTPlugins/SndVSTController.h; sourceTree = "<group>"; };
-		D80246EB122EB60F00A88264 /* SndVSTController.m */ = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = sourcecode.c.objc; name = SndVSTController.m; path = Frameworks/PlatformDependent/VSTPlugins/SndVSTController.m; sourceTree = "<group>"; };
-		D80246EC122EB60F00A88264 /* SndVSTProcessor.h */ = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = sourcecode.c.h; name = SndVSTProcessor.h; path = Frameworks/PlatformDependent/VSTPlugins/SndVSTProcessor.h; sourceTree = "<group>"; };
-		D80246ED122EB60F00A88264 /* SndVSTProcessor.mm */ = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = sourcecode.cpp.objcpp; name = SndVSTProcessor.mm; path = Frameworks/PlatformDependent/VSTPlugins/SndVSTProcessor.mm; sourceTree = "<group>"; };
 		D804E063063DB32C0098E73C /* SndPlaying.m */ = {isa = PBXFileReference; fileEncoding = 4; lastKnownFileType = sourcecode.c.objc; name = SndPlaying.m; path = Frameworks/SndKit/SndPlaying.m; sourceTree = "<group>"; };
 		D8050BEF0CDFB48B00D73356 /* DevToolsSupport.framework */ = {isa = PBXFileReference; lastKnownFileType = wrapper.framework; name = DevToolsSupport.framework; path = Library/PrivateFrameworks/DevToolsSupport.framework; sourceTree = DEVELOPER_DIR; };
 		D815897A0F90964D00E38A7D /* david.tiff */ = {isa = PBXFileReference; lastKnownFileType = image.tiff; name = david.tiff; path = Examples/MidiLoop/david.tiff; sourceTree = "<group>"; };
@@ -2880,17 +2872,6 @@
 			name = "Other Sources";
 			sourceTree = "<group>";
 		};
-		D80246E7122EB5CC00A88264 /* VST Plugins */ = {
-			isa = PBXGroup;
-			children = (
-				D80246EA122EB60F00A88264 /* SndVSTController.h */,
-				D80246EB122EB60F00A88264 /* SndVSTController.m */,
-				D80246EC122EB60F00A88264 /* SndVSTProcessor.h */,
-				D80246ED122EB60F00A88264 /* SndVSTProcessor.mm */,
-			);
-			name = "VST Plugins";
-			sourceTree = "<group>";
-		};
 		D80D48720B5D6523002E9A64 /* Classes */ = {
 			isa = PBXGroup;
 			children = (
@@ -5259,7 +5240,6 @@
 				D88FE36A05A0FD100024FD88 /* Classes */,
 				D88FE35905A0FCE80024FD88 /* FreeVerb */,
 				D8A441EE10777A2C00E12376 /* AudioUnits */,
-				D80246E7122EB5CC00A88264 /* VST Plugins */,
 			);
 			name = AudioProcessors;
 			sourceTree = "<group>";
@@ -6054,8 +6034,6 @@
 				D81B13010628D9FF009058DB /* SndStretchableScroller.h in Headers */,
 				D8227E750F8B343100681ED5 /* SndReverbAllpassFilter.h in Headers */,
 				D8227E770F8B343100681ED5 /* SndReverbCombFilter.h in Headers */,
-				D80246EE122EB60F00A88264 /* SndVSTController.h in Headers */,
-				D80246F0122EB60F00A88264 /* SndVSTProcessor.h in Headers */,
 			);
 			runOnlyForDeploymentPostprocessing = 0;
 		};
@@ -7714,8 +7692,6 @@
 				D8227E780F8B343100681ED5 /* SndReverbCombFilter.m in Sources */,
 				D8A441F610777A7300E12376 /* SndAudioUnitController.m in Sources */,
 				D8A441F810777A7300E12376 /* SndAudioUnitProcessor.m in Sources */,
-				D80246EF122EB60F00A88264 /* SndVSTController.m in Sources */,
-				D80246F1122EB60F00A88264 /* SndVSTProcessor.mm in Sources */,
 				D82D42F213AE616700F6CE50 /* SndStreamInput.m in Sources */,
 			);
 			runOnlyForDeploymentPostprocessing = 0;
```

---

## 8. `SndKit`: the xcodeproj path never generates `SndKitConfig.h` (0008)

**Upstream:** not yet submitted (proposed; when it lands,
drop `patches/MusicKit-0008-sndkitconfig.diff` on the
submodule bump).  The GNUstep build generates the header
with `./configure` (`third_party/build-sndkit.sh`); the
patch exists for the macOS xcodeproj path, which never
runs configure.

**Suggested issue title:** *SndKit is unbuildable from a
fresh checkout with the Xcode project: `SndKitConfig.h` is
a `./configure` artifact, and the repository ships only
the template*

**Symptom.** From a fresh clone, `xcodebuild` of the
`SndKit (Framework)` target of `MusicKit/MusicKit.xcodeproj`
fails at the header copy and in every source that includes
`SndFunctions.h`:

```
CpHeader build/.../SndKit.framework/.../Headers/SndKitConfig.h
    Frameworks/SndKit/SndKitConfig.h
    pbxcp: SndKitConfig.h: No such file or directory
Frameworks/SndKit/SndFunctions.h:56:25: error:
    SndKitConfig.h: No such file or directory
```

(Found on Mac OS X 10.6.8, Xcode 2.4, GCC 4.2, the
`Deployment` configuration, while building SndKit for the
Resound 1998 app, `nu-gap/apps-resound` - the project
vendors MusicKit as a pinned submodule.  A developer
machine that has run `./configure` carries the generated
file, so the failure only shows up in a clean checkout.)
In a downstream app that links the built framework the
same missing header cascades: every consumer of the SndKit
headers fails to parse (`SNDKIT_API` is `#define`d in the
config header) - in the Resound 1998 app, 1331 error lines
across the 24 sources that include SndKit.

**Explanation.** `SndKitConfig.h` is a generated file: the
repository ships only the autoconf template
`SndKitConfig.h.in` (whose comment says it all - "If you
are seeing errors for SndKitConfig.h not found when
compiling the MusicKit, you haven't run ./configure"), and
`.gitignore` ignores the generated name.  The autotools
path materializes it with `./configure`.  The xcodeproj
path does not: the SndKit target's two shell phases are the
post-link lame/shout/sndfile/hip relink plumbing, and
nothing in that path generates the header - so a clean
checkout cannot build the framework with any Xcode.

The generated content is deterministic on a machine
without the optional libraries: every `HAVE_LIB*` stays
`#undef`, `SNDKIT_API` becomes `extern`, and the numeric
constants (`PI`, `MAX`, ...) are unconditional - in other
words, the template verbatim.  Verified: the header of a
working 10.6.8 tree diffed empty against the template, so
this patch adds exactly that file.  A machine whose
`./configure` ran *with* the optional libraries installed
has a header with different `HAVE_LIB*` lines; such a
machine keeps its own file (the patch does not apply
there - see the `build-sndkit.sh` note below).

**Proposed fix** - add the generated header (the diff
below; it applies with `patch -p1` or `git apply` from the
MusicKit root; the path is gitignored, so the file stays
untracked in the working tree, exactly as after a
`./configure` run).  With the patch, the `SndKit
(Framework)` target builds from a clean 10.6.8 checkout.
Two consumers carry the same fallback independently: the
Resound app project's prebuild phase copies the template
over the header when it is absent, and
`third_party/build-sndkit.sh` skips the patch when the
generated file already exists (it is a configure artifact;
`./configure`, which runs right after the patch loop,
owns the content).

```diff
diff --git a/MusicKit/Frameworks/SndKit/SndKitConfig.h b/MusicKit/Frameworks/SndKit/SndKitConfig.h
new file mode 100644
index 00000000..21ac59a751996bb92446bb766972eaace059e4e2
--- /dev/null
+++ b/MusicKit/Frameworks/SndKit/SndKitConfig.h
@@ -0,0 +1,103 @@
+/*
+ *   $Id$
+ *   Defined In: The MusicKit
+ *
+ *  Description:
+ *    Defines for SndKit to facilitate platform specific configuration.
+ *    This includes DLL definitions for Win32 and autoconf derived definitions.
+ *
+ *  Original Author: Leigh Smith <leigh@leighsmith.com>
+ *
+ *  Copyright (c) 2005, The MusicKit Project.  All rights reserved.
+ *
+ *  Permission is granted to use and modify this code for commercial and non-
+ *  commercial purposes so long as the author attribution and this copyright
+ *  message remains intact and accompanies all derived code.
+ *
+ */
+
+#ifndef _SNDKITCONFIG_H_
+#define _SNDKITCONFIG_H_
+
+/* autoconf generated definitions */
+#undef HAVE_LIBOGG
+
+#undef HAVE_LIBVORBIS
+
+#undef HAVE_LIBSNDFILE
+
+#undef HAVE_LIBMP3HIP
+
+#undef HAVE_LIBMP3LAME
+
+#undef HAVE_HIP_DECODE_INIT
+
+#undef HAVE_LIBSHOUT
+
+#undef HAVE_PORTAUDIO_H
+
+// These were used by Stephen to get around the byzantine Win32 linking process.
+// The GNU linker now (V3.4.2 at least) handles Win32 linking without import/export
+// declarations, so these declarations have become redundant.
+#define SNDKIT_API extern
+#define SNDKIT_DECLARE
+
+#import <objc/objc.h> /* for BOOL, YES, NO, TRUE, FALSE */
+
+//typedef char BOOL;
+
+//#ifndef TRUE
+//#define TRUE  1
+//#endif
+
+//#ifndef FALSE
+//#define FALSE 0
+//#endif
+
+#ifndef PI
+#define PI (3.14159265358979232846)
+#endif
+
+#ifndef PI2
+#define PI2 (6.28318530717958465692)
+#endif
+
+#define D2R (0.01745329348)          /* (2*pi)/360 */
+#define R2D (57.29577951)            /* 360/(2*pi) */
+
+#ifndef MAX
+#define MAX(x,y) ((x)>(y) ?(x):(y))
+#endif
+
+#ifndef MIN
+#define MIN(x,y) ((x)<(y) ?(x):(y))
+#endif
+
+#ifndef ABS
+#define ABS(x)   ((x)<0   ?(-(x)):(x))
+#endif
+
+#ifndef SGN
+#define SGN(x)   ((x)<0   ?(-1):((x)==0?(0):(1)))
+#endif
+
+typedef short          SND_HWORD;
+typedef unsigned short SND_UHWORD;
+typedef int            SND_WORD;
+typedef unsigned int   SND_UWORD;
+
+#define MAX_HWORD (32767)
+#define MIN_HWORD (-32768)
+
+// Fake NSUInteger for MacOS versions less than 10.5
+#if defined(__APPLE_CC__) && (!defined(MAC_OS_X_VERSION_10_5) || (MAC_OS_X_VERSION_MAX_ALLOWED < MAC_OS_X_VERSION_10_5))
+typedef unsigned int NSUInteger;
+#endif
+
+#ifdef DEBUG
+#define INLINE
+#else
+#define INLINE inline
+#endif
+
+#endif /* _SNDKITCONFIG_H_ */
```

---

## 9. `MKPerformSndMIDI_MacOSX/PerformSound.m`: the host-time diagnostics log per buffer (0009)

**Upstream:** not yet submitted (proposed; when it lands,
drop `patches/MusicKit-0009-macosx-hosttime-diagnostic-once.diff`
on the submodule bump).  The file is the Mac CoreAudio
backend; the GNUstep build (portaudio backend) never compiles
it, so the patch is exercised by the macOS builds only.

**Suggested issue title:** *MacOSX backend spams the console
from the audio IOProc: the "sample time is not valid!" /
"host time is not valid!" NSLogs fire for every buffer on
systems where the host time is validly absent*

**Symptom.** With a recording stream open on Mac OS X 10.6.8
(a late-2011 MacBook, the built-in microphone), the input
callback's diagnostic fires for every delivered buffer:

```
Resound[...] sample time is not valid!
Resound[...] sample time is not valid!
...
```

at ~80 lines per second into the console while recording -
and the same per-buffer `NSLog` pattern exists in the output
callback (`host time is not valid!`).

**Explanation.** The 2005 code assumes a host-time-less
timestamp is an anomaly worth flagging per buffer.  On 10.6
it is not: the HAL delivers the output timestamp in the
*input* callback without `kAudioTimeStampHostTimeValid` for
an entire stream session (the verified 2026-12-11 run shows
only the input-side string; the output callback's host time
is valid, so the `firstSampleTime`-derived DSP clock - the
only consumer - is unaffected).  The data path of the input
callback (the interleave/copy into the stream's input
buffer) never reads the timestamp, so the condition is pure
diagnostic - but a per-buffer `NSLog` in an audio thread is
a console flood and a render-latency source on every system
where the flag is absent, not a per-incident warning.

**Diff.** Log each diagnostic once per stream session; the
message says so:

```diff
 static double firstSampleTime = -1.0; // indicates this has not been assigned.
+static int warnedInputHostTime = 0; // the per-buffer diagnostics, logged once
+static int warnedOutputHostTime = 0; // (see the vend...IOProc guards below)
```

```diff
     if((inOutputTime->mFlags & kAudioTimeStampHostTimeValid) == 0) {
-        NSLog(@"[vendOutputBuffersToStreamManagerIOProc] host time is not valid!\n");
-    } 
+        /* a 2005 per-buffer diagnostic: on 10.6 the flag can be absent
+           for an entire stream session, which would NSLog into the
+           audio render thread ~80 times per second - log it once. */
+        if(!warnedOutputHostTime) {
+            warnedOutputHostTime = 1;
+            NSLog(@"[vendOutputBuffersToStreamManagerIOProc] host time is not valid! (repeats per buffer)\n");
+        }
+    }
     else if(firstSampleTime == -1.0) {
```

```diff
         if((inOutputTime->mFlags & kAudioTimeStampHostTimeValid) == 0) {
-            NSLog(@"sample time is not valid!\n");
+            /* the 10.6 HAL leaves the output timestamp host-time-less
+               in the input callback (an input stream): the condition
+               holds for every buffer, so log once, not per buffer.
+               The data path below does not use the timestamp. */
+            if(!warnedInputHostTime) {
+                warnedInputHostTime = 1;
+                NSLog(@"sample time is not valid! (output timestamp without host time; repeats per buffer)\n");
+            }
         }
```

**Verification.** The full diff is
`patches/MusicKit-0009-macosx-hosttime-diagnostic-once.diff`
(checked against the pinned snapshot; the three hunks touch
only the two diagnostics and the two statics, no data path).
Built into the SndKit-framework chain on the 10.6.8 machine
2026-12-12; a recording stream with the built-in microphone
prints the single line instead of the per-buffer flood.

---

## 10. `SndKit/SndStreamManager.m`: the stream auto-stop deadlocks its own audio callback (0010)

**Upstream:** not yet submitted (proposed; when it lands,
drop `patches/MusicKit-0010-sndstreammanager-callback-stop.diff`
on the submodule bump).  The file is the core streaming manager,
compiled by every backend, so both the portaudio (GNUstep) and
MacOSX (10.6) builds exercise it.  See
`docs/adrs/0027-stream-shutdown-from-the-audio-callback.md`.

**Suggested issue title:** *SndStreamManager: the count-0
auto-stop calls -stopStreaming from the stream's own audio
callback, which deadlocks against the start/stop thread's
pa_CloseStream; the one-shot delegate message thread then wedges
the second stop*

**Symptom.** Any app that lets the last stream client go away
hangs on its *next* capture: `startRecordingToFile:` →
`addClient:` → `startStreaming` never returns (it waits on
`BG_hasStarted` from a start/stop thread that is wedged, with
`bg_active` still `TRUE`).  Observed in the Resound recording
matrix: capture 1 completes, capture 2's `record:` never
returns, on both the 10.6.8 machine and a clang/libobjc2
GNUstep build.

**Diagnosis.** The local gdb backtrace of the hung process
(a 2-iteration harness run) is unambiguous — three threads,
each waiting on the next:

```
main thread:     startStreaming → lockWhenCondition: BG_hasStarted
portaudio thread: processStreamAtTime → stopStreaming
                  → lockWhenCondition: BG_threadStopped   (SndStreamManager.m:627)
start/stop thread: streamStartStopThread → SNDStreamStop
                  → Pa_CloseStream   (blocks until the callback returns)
```

The trigger is `processStreamAtTime`'s
`if ([mixer clientCount] == 0) [self stopStreaming];` —
`stopStreaming` waits for the start/stop thread to signal
`BG_threadStopped`, while that thread's `Pa_CloseStream`
waits for the very callback that called it.  A guaranteed
AB-BA deadlock the first time the last client leaves (a
normal capture end).  A second, latent defect in the same
path: the delegate message thread is one-shot (it exits
after the first abort), yet the start/stop thread's
`BG_stopNow` branch unconditionally waits on
`BGDM_threadStopped` — so the second stream stop would wedge
the start/stop thread waiting on a dead thread (and leave
`bg_active` stuck for the third).

**Fix.** Three hunks, all in `SndStreamManager.m`:

1. The count-0 branch stops calling `stopStreaming` from the
   callback.  It signals `BG_stopNow` (what the start/stop
   thread's own comments say it watches for) via a `tryLock`
   — never a blocking `lock`, because if the start/stop
   thread already holds the lock it is mid-stop, and a
   blocking lock from the callback would wait on that same
   thread.  The start/stop thread runs `Pa_CloseStream` from
   its own thread, where portaudio supports it.
2. The `BG_stopNow` branch runs the abort exchange with the
   delegate message thread only while that thread is alive
   (lock state `BGDM_ready` / `BGDM_delegateMessageReady`);
   a dead thread leaves the lock in `BGDM_threadInactive`
   and the branch skips the exchange.
3. `-init` marks the lock `BGDM_threadInactive` in the
   no-delegate-thread branch, so "no thread" and "thread
   dead" are the same state.

   The first two keep the existing behaviour for a live
   delegate thread exactly (same exchange, same order).  The
   client-side shutdown handshake (the per-cycle
   `SC_disconnecting` check) is untouched.

**Verification.** A 2-iteration capture harness that hung at
the second `record:` before the patch completes both
iterations after it (`SURVIVED 2/2`, all iteration state
balanced, no FREED traps), on the 10.6.8 machine and the
GNUstep box — the hang is the observable this patch fixes,
and it is the one the real app's second recording hits.
In the ten-iteration × 4-mode matrix (10 back-to-back
captures per run) the captures all complete with the stream
re-armed on every capture, on both platforms.  The two
pool-draining modes of that matrix simultaneously exposed an
*independent* app-code double release of the capture timer
(10.6 and the GNUstep base autorelease the `NSTimer`
factory; the `Source/SoundManager.m` retain, ADR 0025);
with that in place every one of the four runs exits 0
through the final pool drain on 10.6, and the same runs
are clean on the GNUstep box.  An AddressSanitizer build
of the harness *and* of SndKit runs the same iterations
with no report.  The in-app audio test (`resoundaudio`:
0 failures) is unchanged.

---

## 11. `SndKit/GNUmakefile.preamble.in`: the GNUstep build hard-codes the x86-only `-msse` (0011)

**Upstream:** not yet submitted (proposed; when it lands,
drop `patches/MusicKit-0011-sndkit-arch-flags.diff` on the
submodule bump).  The flag enters the build only through the
GNUstep path: `./configure` materializes the template into
`GNUmakefile.preamble`, and gnustep-make passes
`ADDITIONAL_FLAGS` to every compilation unit.  The macOS
xcodeproj build (the 10.6 line) never reads the template, so
it is unaffected either way — every architecture that line
targets (i386, x86-64) has SSE1 in its baseline ISA.

**Symptom.** A GNUstep build of SndKit on a non-x86
architecture fails on every `.m` and `.c` of the framework:

```
gcc:   error: unrecognized command-line option ‘-msse’
clang: error: unsupported option '-msse' for target
        'aarch64-unknown-linux-gnu'
```

(both observed on the Debian 13 ARM64 build VM; the prefix
build log of 2026-12-20 shows the clang form in the SndKit
make step of `third_party/build-sndkit.sh`).  On x86-64 the
same line is accepted and is a no-op — SSE1 is part of the
x86-64 baseline and the compiler enables it unconditionally
— so the x86-64 CI line (ubuntu-24.04, both jobs) never hit
it.

**Diagnosis.** The only SndKit code that actually uses SSE
is `vDSP.c` (SSE2 vector math through
`__attribute__((vector_size(16)))`), and two existing guards
already fence it off from every build this project does:
MusicKit-0001 wraps the whole file in
`#if defined(__i386__) || defined(__x86_64__)`, and the
sole caller (`SndAudioBuffer.m`) compiles its vDSP calls
only under `__APPLE_CC__` (upstream's `__GNUC__` branch is
commented out).  On a GNUstep build the flag's only role on
x86-64 is to be a no-op, and on any other architecture it is
a hard error.

**Fix.** One line: drop `-msse` from the template.
`build-sndkit.sh` applies the patch before `./configure`, so
the materialized preamble no longer carries it; the
generated flags are identical in effect on x86-64, and the
framework compiles on aarch64.

**Verification.** `git apply --check` against the pinned
submodule (the absolute-path form `build-sndkit.sh` uses).
On the VM, the 2026-12-21 full-prefix rebuild from the
pinned sources reconfigured and rebuilt SndKit +
MKPerformSndMIDI with the patch in place (`sndkit-rebuild.log`);
the whole 2026-12-21 verification battery then ran against
the rebuilt chain — `resoundaudio` 3/3 rc=0, the module and
menu probes, the ADR 0032 fix verification — and exercises
the rebuilt SndKit's audio, file-I/O and panel paths.

---

## Verified

The build-fix patches (0001, 0002) were developed against the pinned
snapshot and verified two ways before landing here:

- full build of `MKPerformSndMIDI` + `SndKit` against a
  clang/libobjc2 GNUstep stack on aarch64 (where patch 0001 bites)
  and a headless SndKit file-I/O round trip (`.wav` -> `.au`);
- type-check of every built framework source under the x86_64
  profile of the modern-Clang GNUstep stack (where patch 0002 bites)
  with the promoted diagnostics forced to errors.

Patch 0003 was developed against the same snapshot by instrumenting the
hang on the Raspberry Pi 500 (gdb backtraces of the spinning thread,
disassembly of `retrieveDriverList` in the built framework, a `strace`
of the initialisation sequence, and a PortAudio-only control binary that
proves the platform stack itself is healthy). After the fix the same
machine initialises the audio engine, enumerates its three devices
(HDMI card, Pulse/PipeWire `pulse` and `default`), and the end-to-end
playback path was verified: a one-second tone converted to the native
format, played through the PipeWire/Pulse device, and both delegate
messages (`willPlay:… duringPerformance:`, `didPlay:… duringPerformance:`)
observed at the Snd's delegate on the main run loop.

Patches 0004 and 0005 were developed against the same snapshot for the Phase 2
unit 1b recording re-route (see `docs/RESOUND_SNDKIT_PLAN.md`): 0004 was
verified with a standalone probe on the Raspberry Pi 500 running the full
`SndStreamRecorder` flow (start-to-file, threshold, user stop, read-back,
conversion) with a silent virtual input, and 0005 with an 8-second capture
converted 44.1 kHz -> 8 kHz, which aborted 3/3 before the fix and completed 3/3
(plus a 1/2/4/6/10/15 s duration matrix) after it, with the file-I/O contract
tests (`resoundio`, `sndsmoke`) unchanged. **In-app verification (2026-11-07,
Phase 2 unit 1c, the console unit):** the console's `recordDown:`/`stopDown:`
path runs the same flow inside the app (Resound's 1998 six-argument
`record:::::` call → `SndStreamRecorder` capture of the silent virtual input on
the dev machine → user stop at ~2 s → `_finishRecording` read-back and
conversion; the capture is 44.1 kHz so the convert is same-rate
float32→linear-16 — the cross-rate path 0005 guards was verified by the probe).
This is the first in-app exercise of the 0004 threshold (unit 1b's verification
was a standalone probe on the Pi) and of the whole `_finishRecording` sequence.

0006 was developed against the same snapshot on 2026-11-18 during the Phase 3
Mix unit port, on the Pi (aarch64): the byte-dump probe in the section above
(raw `0x646e732e` → `NSSwapBigLongToHost` `0x00000000` vs `NSSwapBigIntToHost`
`0x2e736e64`); the layer-1-only variant (all six swaps at the 32-bit width,
struct assignments unchanged) decodes non-nil but with `frameCount` 0 and NULL
buffer bytes, isolating defect 2, whose presence in the built framework was
confirmed by disassembly; with both layers fixed, a 4-frame 16-bit mono 8 kHz
sound round-trips `-dataEncodedAsFormat: @"au"` → `-initWithData:` byte-exact
(format, rate, channel count, frame count, and every sample byte), and the full
pasteboard path of a real `SndView` (`writeSelectionToPasteboard:types:` →
`readSelectionFromPasteboard:`) works headless with no display and no
`NSApplication` (the general pasteboard auto-launches its `gpbs` server
in-process).  This also restores the app's own pasteboard paste, which decodes
through the same `initWithData:`.  Two verification-boundary notes: the
SndKit↔SndKit round trip is self-consistent in *host* byte order for the sample
data (the writer appends the in-memory buffer bytes as-is, no endian swap), so
the fix makes the encode/decode pair agree in *width*, not endianness — a
foreign big-endian AU producer would mis-decode, the same exposure SndKit's 1998
build had in reverse; and the probes exposed a separate, long-standing SndKit
buffer-list artifact (a fresh `[[Snd alloc] init]` carries one zero-frame
buffer, so a paste into a fresh sound leaves a two-buffer sound whose first
buffer is empty — `-[Snd bytes]` reads buffer 0) which this patch does not
address; the Mix port works around it in the app (`compactSamples`).

0007 was developed against the same snapshot during the Phase 5 macOS
verification (2026-11-30, a 10.6.8 machine with Xcode 3.2.6): the SndKit
framework target failed its three VST compile steps and a header copy
(the files absent from the snapshot, the project references stale); with
the patch applied the same target builds, and the full `resoundaudio` run
on real hardware passes (playback, mute, fader, the microphone capture;
`docs/GNUSTEP_BUILD.md` § macOS).

0008 was developed against the same snapshot during the
10.6.8 xcodeproj build of the Resound 1998 app
(2026-12-01, the 10.6.8 machine of 0007, Xcode 2.4): on a
fresh clone the SndKit target failed at its header copy
and in every source that includes `SndFunctions.h` (the
consumer app showed 1331 error lines); with the patch
applied the same target builds, the full app build (both
frameworks, then the 1998 app) completes on the same
machine, and the patched file is byte-identical to the
header a `./configure` run on a working tree produces.

0001 and 0002 were submitted upstream on 2026-11-03 as issue
[#2](https://github.com/leighsmith/MusicKit/issues/2) (vDSP arch guard) and
issue [#3](https://github.com/leighsmith/MusicKit/issues/3) (TIME_PROC cast);
0003 followed on 2026-11-06 as issue
[#4](https://github.com/leighsmith/MusicKit/issues/4) (the
retrieveDriverList hang); 0004 and 0005 followed the same day as issue
[#5](https://github.com/leighsmith/MusicKit/issues/5) (the recorder
threshold) and issue
[#6](https://github.com/leighsmith/MusicKit/issues/6) (the resample
temp-buffer overflow); 0006 was filed on 2026-11-19 as issue
[#7](https://github.com/leighsmith/MusicKit/issues/7) (the pasteboard
decode); 0007 followed on 2026-11-30 as issue
[#8](https://github.com/leighsmith/MusicKit/issues/8) (the stale VST
project references).  The Resound project (nu-gap/apps-resound,
branch `gnustep-port`) vendors MusicKit as a pinned submodule and
carries the fixes in the meantime as `patches/MusicKit-0001-…` through
`MusicKit-0007-…`; each is dropped on the submodule bump once its
issue lands.

---

# Upstream patches for the GNUstep stack (gnustep-gui)

The CI builds a hermetic GNUstep stack from pinned refs into its own
prefix (`.github/workflows/build.yml`: gnustep-make `make-2_9_4`,
gnustep-base `base-1_32_0`, gnustep-gui `gui-0_33_0`, gnustep-back
`back-0_33_0` — the 2026-11-28/29 coordinated release tags, adopted on
2026-12-23, ADR 0034; plus libobjc2 `c9f4002a…`, which stays a commit
pin: its v2.3 release predates it).  One fix in **gnustep-gui** (G3,
serialization-determinism) makes the port's `.gorm` conversion
reproducible and is the only patch the stack build applies (it dry-runs
clean against `gui-0_33_0`).  Resound's 1998 sources must stay
byte-identical (except forced platform mappings), so anything a 1998
ownership pattern needs has to come from the framework — hence patches,
applied by the stack build step, with `GNUSTEP_STACK_REV` bumped to
`"6"` (2026-12-23: the release-tag move, ADR 0034, and the retired G2
pasteboard-lifetime fix left the stack, ADR 0033; 2026-11-11: the retired
G1 `NSWindow`-lifetime fix left it first).  (`third_party/build-sndkit.sh`
deliberately picks up only `MusicKit-*.diff`, so the patch families in
`patches/` do not interfere.)

The lifetime fix (G2) was developed against the pinned gnustep-gui on the
aarch64 dev machine with a throwaway probe (`MiscSoundView` /
`MiscSoundViewRuler` / `ResoundMiscSoundView` in a real window, exactly the
app's view chain, plus Resound's 1998 pasteboard cut/copy flow) and submitted
upstream on 2026-11-09 as libs-gui issue #1029 (referenced in its section
below); the issue was **closed 2026-11-14** with the reproducer dismissed as
buggy client code, and the 2026-12-23 audit (ADR 0033) found nothing in the
port that needs the fix - the patch was **retired 2026-12-23** (see the G2
section).  A second lifetime fix (G1, the `NSWindow` released-when-closed
default) was likewise submitted as issue #1028 and **retired 2026-11-11**: the
maintainer declined the change, and a full audit of the app's built 1998
sources shows nothing the build compiles needs it (see the G1 section).  The
determinism fix (G3) was developed against the same pinned tree with a
differential conversion of the app's 1998 nibs (convert the same source twice,
compare bytes) and submitted upstream on 2026-11-10 (libs-gui #1032, the
converter half as apps-gorm #105); #1032 was closed by the maintainer as not
relevant (see the G3 section), the patch stays in the stack.  All three were
verified on the hermetic stack (see *Verification* below).

## G1. `NSWindow`: `isReleasedWhenClosed` defaults to NO — **retired 2026-11-11**

The patch `GNUstep-0001-nswindow-released-when-closed-default.diff` flipped the
`_initDefaults` default (`_f.is_released_when_closed = YES` → `NO`, one hunk in
`Source/NSWindow.m`) so that `-[NSWindow close]`'s unconditional `RELEASE` is
always balanced by a `RETAIN` — the retain/release guarantee Resound's 1998 code
is written against, and the one `NSMiniWindow` already opts into.  It was
submitted as gnustep/libs-gui issue
[#1028](https://github.com/gnustep/libs-gui/issues/1028) (2026-11-09) and
**dropped from the stack on 2026-11-11** (`GNUSTEP_STACK_REV` → `"4"`): the
maintainer declined the change, and a full audit of the built sources confirms
it is not needed by anything the build compiles.

**Maintainer position** (fredkiefer, #1028): *"I see no reason to
change this. In NSPanel _initDefaults we already have `[self
setReleasedWhenClosed: NO]`; so even a well behaved panel should
already behave as you expect it. If there is an issue inside of
Resound it might have a different reason and you should try to
address that instead."*

**The audit — the maintainer is right.** The crash that motivated the patch
(`objc_msg_lookup_sender`, wild isa → wild dtable, 8/10 natural runs of the dev
probe) came from the probe's *own* teardown: a **modern** `alloc` + `close` +
`release` on a plain `NSWindow` — a pattern the OpenStep contract does not
support and Resound's 1998 code does not use.  Enumerating every
window-close/release idiom in the **built** Resound 1998 sources:

- the only `setReleasedWhenClosed` is `FileController`'s explicit `NO` for the
  main window — Resound's 1998 authors' own fix, exactly what the patch would
  impose as a default; the only `NSWindow` allocation is that same main window;
- the only `[w close]` is `ModuleController.m:171 [loadPanel close]` — a file
  the no-modules build does not compile at all; its `loadPanel` ("LoadingPanel")
  is an `NSPanel`, whose `_initDefaults` already sets `NO` (the maintainer's
  point);
- the console nib's windows are `NSPanel` ("Console", "Record Format") plus one
  `NSWindow` ("Window") that no code closes; `FileController`'s
  `performClose`/`windowShouldClose` paths target the main window (explicit
  `NO`); `MiscVolumeMeter`'s `windowShouldClose` stops the meter and never
  releases a window.

So under the stock default no compiled path double-frees: the main
window opts out explicitly, every other closable window is a panel,
and the one bare-NSWindow nib object is never closed.  A no-G1
stack (canonical gui, the hunk reverted) was built for verification;
the end-to-end proof — app launch, window close, screenshot, fatal
gates — runs in CI on the new stack rev.  Issue #1028 can be
closed: no change requested.

**Independent re-confirmation (2026-11-12).** The #1029 pristine repros
re-create exactly this teardown crash at the smallest possible size: a 15-line
program (pure AppKit, no pasteboard, no SndKit) running the same `close` +
`release` sequence dies 15/15 under the stock `YES` default and 0/15 with the
one hunk applied, and the full Resound.app flow probe agrees.  That is the
audit's "probe artifact" explanation reproduced at the cleanest possible size —
the modern `alloc` + `close` + `release` pattern, which no path of the compiled
1998 app uses — and it leaves the retirement unchanged: the no-G1 stack is what
ships.

## G2. `NSPasteboard`: retain the wrapper in the name→pasteboard map (patch `GNUstep-0002-nspasteboard-retained-wrapper-map.diff`) — **retired 2026-12-23**

**Submitted upstream:** gnustep/libs-gui issue [#1029](https://github.com/gnustep/libs-gui/issues/1029) (2026-11-09), carrying this section verbatim.

**Upstream status (2026-11-11):** the maintainers dispute the proposed
mechanism.  rfm: *"I already looked, and agree that the proposed fix looks
wrong. My inclination would be to look again after the next release. Possibly
there's something just released too soon and a simple retain and autorelease in
the right place would fix it."* — a pasteboard wrapper that lives in the
registry forever is not a fix they will take — and then: *"Is there a testcase
to reproduce the problem?"*  The patch stays in the stack in the meantime:
Resound's 1998 cut/copy flow is live, and the audit pinned the wrapper/target
lifetime as the root cause (the *where* — map callback vs. a too-early release —
is exactly the open question). A minimal testcase reply (the
autorelease-pool-boundary snippet, with the two candidate fix sites) was posted
2026-11-11 (noting that the crash was established on the modern libobjc2 runtime
without ARC).  rfm replied 2026-11-12: no crash on his x86_64 in either of his
two environments (gcc+GNU runtime, clang+recent libobjc2), with or without gpbs
running, using "current build from github".  A pristine (unpatched) rebuild of
the pinned stack then reproduced the full picture (2026-11-11/12):
`NSPasteboard.m` is byte-identical between the pin and the master tip (474
commits apart, zero changes to the file), and the pinned `-dealloc` removes the
registry slot, so the posted snippet cannot crash on current code on *any*
platform (pointer identity verified; 30/30 clean on aarch64) — his
non-reproduction is expected, not a counterexample. Two programs were then
measured against the pristine stack: the 15-line window program (pure AppKit —
`close` + `release`, no pasteboard, no SndKit) and the full Resound.app flow
probe — both die 15/15 SIGSEGV on pristine, and neither crashes again once the
#1028 one-line hunk is present (15-line program: 0/15 against a pin + hunk-only
gui; app-flow probe: 0/30 against the 3-patch stack).  The crash they die in is
the window close/release UAF of #1028 (a pattern no compiled path of the 1998
app uses and no modern app uses), not the pasteboard-FFI variant of this
issue.  The pasteboard-specific half is then reproduced as a plain crasher
(2026-11-13): a ~45-line pure-AppKit program (no SndKit, no pasteboard
dependency beyond gpbs) that re-uses the generalPasteboard wrapper across the
pool boundary — the 1998 app flow pattern the posted snippet never does — with
the application-like heap traffic that makes the re-use fatal: 30/30 SIGSEGV on
the pristine pinned gui (scribbled isa from the re-used chunk, dies in the class
lookup), 0/30 with the one-line registry-retain hunk (the wrapper pointer
survives the pool), and 10/10 vs 0/10 on the ASAN build of the same stack (the
heap-use-after-free with allocation/free/use stacks, independent of re-use
luck).  A postable repro document (program inline + backtrace + the A/B) is
ready for the issue comment.

**Suggested issue title:** *NSPasteboard wrappers die with the
autorelease pool while their DO target proxy is still in use: FFI
use-after-free in `GSFFIInvocationCallback`*

**Symptom.** Pasteboard operations on a wrapper that outlives its creating
autorelease pool can die inside the DO/FFI trampoline
(`GSFFIInvocationCallback`, `obj = *(id*)args[0]` on a freed target proxy).  The
probe reproduced it under gdb on Resound's 1998 cut/copy flow (a second
`changeCount` after `copy:`); the crash object is the wrapper's `target` ivar —
the local proxy for the pasteboard-server object — not the wrapper the caller
holds.

**Explanation.** `+[NSPasteboard initialize]` builds the name→wrapper
registry with *non-retained* values:

```objc
pasteboards = NSCreateMapTable (NSObjectMapKeyCallBacks,
  NSNonRetainedObjectMapValueCallBacks, 0);
```

while `-_pasteboardWithTarget:name:` creates new wrappers with
`[p autorelease]` and stores the server proxy in the wrapper's
`target` ivar (`ASSIGN`).  `-dealloc` then does `[target release]`.
The consequence: the wrapper's lifetime is the enclosing autorelease
pool's.  When that pool drains, the wrapper deallocates and releases
the target — even though the caller (and any in-flight DO round trip or
callback) still uses it; the next FFI dispatch on the dead proxy
crashes.  Retaining the wrapper in the registry breaks the chain: the
wrapper (and with it the target) now lives until `releaseGlobally`,
which removes the registry entry *after* telling the server to destroy
its side.  Unique pasteboards — the only ones `releaseGlobally`
applies to; general/font/ruler/find/drag are protected by the existing
illegal-release exception — are still freed completely, exactly as
before; the general pasteboard becomes one long-lived object, which
matches Cocoa's long-lived `NSPasteboard` objects.  No caller-visible
API changes.

**Proposed fix** (`Source/NSPasteboard.m`, in `+initialize`):

```diff
@@ -1106,7 +1106,7 @@ static  NSMapTable              *mimeMap = NULL;
       [self setVersion: 1];
       dictionary_lock = [[NSRecursiveLock alloc] init];
       pasteboards = NSCreateMapTable (NSObjectMapKeyCallBacks,
-	NSNonRetainedObjectMapValueCallBacks, 0);
+	NSObjectMapValueCallBacks, 0);
     }
 }
```

**Upstream status (final, 2026-11-14): closed, un-merged.**  The
11-13 reply posted the re-used-across-the-pool crasher with its A/B
and build appendix; rfm the same day: *"Frankly no, I don't understand
what it's saying. It's very long winded … Also, the example it gives
is just buggy code, using pb after it was released at the end of the
@autorelease block. Even a simple stack trace from gdb would be more
informative."*  And fredkiefer 2026-11-14, closing the issue: *"I
think, we should probably stop here. As Richard already pointed out
the way the AI was able to reproduce the issue was by writing invalid
code. The only way to protect from that would be full ARC support, in
which case `pb` would be `nil` in the second usage. I cannot tell
whether there is similar wrong code in Resound.app, then the right
thing to do is fix that, or whether there is an actual unreleased issue
in the GNUstep gui code."*

**The reproducer (the one the thread was about).**  The §2 program
from the 2026-11-13 reply, verbatim — a demonstration of the *client*
UAF (it keeps the unretained wrapper across the pool boundary and
re-uses it; under ARC the second use would be `nil`), not a GNUstep
regression test:

```objc
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main (int argc, const char* argv[])
    {
    [NSApplication sharedApplication];
    NSString* type = @"org.gnu.gnustep.resound.test";
    NSData* payload = [@"probe-payload-0123456789"
        dataUsingEncoding: NSASCIIStringEncoding];

    NSPasteboard* pb;

    /* fetch + use, inside the creating pool */
    @autoreleasepool
        {
        pb = [NSPasteboard generalPasteboard];
        [pb declareTypes: [NSArray arrayWithObject: type] owner: nil];
        [pb setData: payload forType: type];
        printf ("in-pool:   pb=%p cc=%d\n", (void*) pb, [pb changeCount]);
        }
    /* the pool that created pb has now drained: with the non-retained
       registry, the wrapper is gone now, and its DO target proxy was
       released by its -dealloc with it */

    /* ambient heap traffic, emulating the application: the freed
       chunks get re-used and scribbled */
    for (int i = 0; i < 4000; i++)
        {
        size_t sizes[] = { 32, 48, 56, 64, 96, 128, 192, 256,
                            384, 512, 1024, 2048, 4096, 8192 };
        char* p = malloc (sizes[i % 14]);
        memset (p, 0xAB, sizes[i % 14]);
        free (p);
        }

    /* re-use across the pool boundary */
    {
    NSAutoreleasePool* p = [NSAutoreleasePool new];
    printf ("post-pool: pb=%p cc=%d\n", (void*) pb, [pb changeCount]);
    [pb dataForType: type];
    [p drain];
    }

    printf ("exit-0\n");
    return 0;
    }
```

**Retired 2026-12-23 (ADR 0033).**  The question left open by the
closure - *is there similar wrong code in Resound.app?* - was audited
on the Debian-13 ARM64 build VM against the pinned `8f804fd5`:

- **Static audit** of everything the build compiles (the 1998
  `Source/` tree, SndKit, the test tools): no `NSPasteboard`
  reference survives an autorelease-pool drain.  Every fetch
  (`generalPasteboard`, `pasteboardWithUniqueName`,
  `pasteboardWithName:`) is a short-lived local used within one
  synchronous method call; no ivar stores a wrapper or its DO
  `target` proxy; the 1998 paste-bug machinery that *does* retain
  (the `ResoundMiscSoundView` `cut:`/`copy:`/
  `checkForCurrentDataOnPasteboard`/`pasteboardChangedOwner:` block,
  `invalidatePasteboard`, the `NSPasteboard(ChangeOwn)` category)
  sits inside `#ifdef PASTE_BUG`, which the port does not define;
  SndKit's `copy:`/`cut:`/`paste:`/`mouseDragged:`/`-dealloc` fetch
  fresh locals per call and cache only the sound data and the change
  count, never the wrapper.  Fred's first branch - "similar wrong
  code in Resound.app" - is false.
- **The reproducer A/B**: the program above crashes **15/15** against
  a pristine pinned gui (a SIGSEGV in the post-pool dispatch - under
  gdb, `objc_msgSend_stret` called from the reproducer's post-drain
  line) and **15/15 clean** against the one-line registry-retain gui
  (the wrapper pointer is identical in- and post-pool, `exit-0`).
  rfm was right, and the patch demonstrably fixes exactly that
  client pattern.
- **The full gate, no patches**: the CI-equivalent gate against a
  hermetic prefix with **no** GNUstep patches at all is all-green -
  app build, the ten modules, `sndsmoke`, `resoundio`,
  `resoundnib --check`, `resoundmodule` 10/10 (the Mix cases run the
  *real* general pasteboard through the auto-launched `gpbs`: write,
  type check, paste, the 1998 DSP arithmetic), `bundlemini --check`,
  `resoundmenu` 3/3, `resoundwalk`, `resoundaudio`.  A bug-free
  client - which is what the compiled 1998 code is - never observes
  the too-early release, so Fred's second branch - "an actual
  unreleased issue in the GNUstep gui" - is not established for
  anything this project ships.

The pattern the patch protects therefore does not exist in the
compiled port, and the patch is removed from `patches/`: the CI
stack build applies `GNUstep-0003` only, and `GNUSTEP_STACK_REV`
moves to `"5"` (clang job) / `"g5"` (gcc job).  Nothing in the app,
SndKit, or the test tools changes.  The issue stays closed as found;
no upstream follow-up was filed.

## G3. `GSNibContainer`: serialize the top-level collections in canonical order (patch `GNUstep-0003-gsnibcontainer-deterministic-serialization.diff`)

**Submitted upstream:** gnustep/libs-gui issue [#1032](https://github.com/gnustep/libs-gui/issues/1032) (2026-11-10), carrying this section verbatim plus the full diff, under the title *Gorm serialization is not reproducible: the container's top-level collections are sets whose enumeration order is pointer-hash dependent, so converting the same nib twice yields different `.gorm` bytes*; the converter half is cross-referenced there as apps-gorm issue [#105](https://github.com/gnustep/apps-gorm/issues/105) (and back).

**Upstream status (2026-11-11): closed as not relevant.**  The maintainer
(fredkiefer): *"Having byte identical reproducible archives is not an aim for
the Gorm format. @gcasa introduced a new format in Gorm that is human readable
and version control friendly that should fulfill your expectations. Closing this
issue as not relevant."*  gcasa concurred: the determinism part is "at best a
feature request" — the .gorm format was *never* designed to be deterministic in
that way and it does not help with merging (GUX is for that) — though he took
the `_NSMainMenu` remapping part of the patch ("glad you caught that"), the rest
to be reconsidered after the release.  This is a reasonable upstream call — a
new human-readable gorm format addresses the version-control concern from the
other side, and byte-identical *archives* is not a goal the project is taking
on.  The maintainer was also confused by the "1998" in the issue texts
(suspecting the port's AI agent of using it as an unexplained name); it was
clarified as the app's vintage — from now on the upstream texts say
*Resound.app*.  He likewise flagged "lengthy confusing output" (human or AI) as
something he does not like and which "could be avoided easily" in the AI case;
noted for the follow-up comments. **The patch stays in the hermetic stack
regardless:** it is applied from this repository's `patches/` directory (not
pulled from upstream), and the port needs a *reproducible conversion of the
pinned 1998 Resound `.nib` input* to regenerate byte-identical `.gorm` artifacts
— a property of the pinned converter's process, which the new format (a future,
different input) does not supply for the 1998 Resound streams.  So the
retirement rule inverts here: this patch leaves the stack only on a pin bump to
a commit that already carries it, never on the issue's closure.

**Symptom.** Converting the same 1998 Resound `.nib` to `.gorm` twice produces
different files: the objects appear in a different sequence on each run, and for
the menu-heavy main model the auto-generated names differ as well (the names are
the converter's half of the story, see the *apps-gorm* section).  The model is
identical; the archive bytes are not.

**Explanation.** `GSNibContainer`'s `topLevelObjects` is a
`NSMutableSet`, and a GNUstep set enumerates in pointer-hash order —
which member comes first depends on the run's memory layout, not on
the model; the writers likewise populate `visibleWindows` and
`deferredWindows` from document sets.  The keyed archiver assigns
object ids in first-encounter order, so serializing a collection in
set order makes the whole objects section a function of the run.  The
name table, in contrast, maps *names* to objects, and a name is a
pure function of the input model.  The fix therefore archives the
three collections as arrays in canonical (name-sorted) order — the
sort needs each object's name while the name table is the other
direction, so the encoder builds a reversed object→name map table,
and `NSSet` is not an `NSArray` subclass in the pinned Foundation, so
the sort goes through the `allObjects` bridge — and the decoder
normalizes a decoded top-level array back to the set the in-process
consumers expect.  Objects without a name (which should not occur for
top-level objects) sort after the named ones, keeping their input
order among themselves.

**Compatibility.** Files written by an unpatched stack store the top-level
objects as a set; the decoder accepts both encodings, so older files load
unmodified in the patched one, and the newly-converted main-model gorm (the only
file the port re-converts) loads in the CI-built stack.  The CI never
re-converts a nib — it only validates the committed files — so this patch is a
reproducibility feature for anyone who re-converts one of Resound's 1998 nibs
with the hermetic stack, not a gate dependency.

**Verified.** With the deterministic converter of the *apps-gorm* section
running against the patched stack, Resound's 1998 `Console.nib` (22146 bytes)
and `Resound.nib` (15188 bytes) convert to byte-identical files across 10
consecutive runs, a `.gorm` re- converted to `.gorm` is byte-stable, and the
regenerated main-model gorm loads in the app (its 1998 main window + menu; 25 s
run clean) and passes `resoundnib --check` on all 43 folders.

**Audit (2026-12-23, with ADR 0033).**  The full CI-equivalent gate ran
all-green against a hermetic prefix with *no* GNUstep patches at all - the
app build and every runtime check, including `resoundnib --check` - confirming
the Compatibility note above: nothing in the gate serializes a `.gorm` (and
the decoder accepts both encodings anyway), so this write-side hunk is a
reproducibility feature for re-conversion, not a build, runtime, or gate
dependency.  The patch stays in the stack for that purpose (ADR 0011).

## Verification (GNUstep patches)

G2 (and, at the time, G1) were developed and verified on the aarch64
dev machine against the pinned gnustep-gui on the hermetic stack,
with the throwaway probe of the app's view chain + pasteboard flow
(two variants: full, and one skipping the pasteboard sections), run
15 times each before and after the patches:

- **before** (stock gui): the full-variant probe crashed in **8/10** natural
  runs, all at the *window teardown* — the probe's own modern `close`+`release`
  idiom, which the stock default does not support (G1's territory, since
  retired); the no-pasteboard variant in **7/15** (its plain build: 2/10–7/15),
  likewise.  The pasteboard section — an unretained wrapper, the app's 1998
  pattern left unguarded — crashed in the DO/FFI trampoline, additionally
  visible under gdb (G2's territory).
- **after** (both patches in, the original matrix): **0/15** for every variant,
  including the full one; the app's 10 s live run is clean.
- A control probe written with the *corrected* patterns (`setReleased
  WhenClosed: NO` + retaining the pasteboard) ran 0/40 across both variants (15
  natural + 15 natural + 10 under gdb) before *and* after the patches —
  confirming that the two patched semantics, and nothing else, were the root
  cause.

With G1 dropped from the stack (2026-11-11) the window-teardown half of that
matrix reverts to stock behaviour in the probe — by design: its teardown idiom
is a modern pattern Resound's 1998 code does not use (the G1 section carries the
audit; the probe is a dev-machine tool, not part of the build).  G2's half is
untouched by the drop: the pasteboard wrapper lifetime it fixes is what
Resound's 1998 cut/copy flow needs.  The end-to-end app verification on the
two-patch stack (launch, window close, screenshot, fatal gates) runs in CI on
the new stack rev.

G3 was verified with a differential conversion of the 1998 menu nibs
(`Console`, `Resound`) on the same machine: with the stock converter,
converting the same nib twice differs; with the full pipeline (G3 +
the apps-gorm patch below) the output is byte-identical across 10
runs (22146 / 15188 bytes) with a stable name-key multiset, and the
regenerated main-model gorm passes `resoundnib --check` on all 43
folders with the app's 25 s live run clean.

---

# Upstream patches for the nib converter (gnustep/apps-gorm)

The `.gorm` files in this repository were converted from Resound's 1998 `.nib`
folders with `gormtool` from `gnustep/apps-gorm` (branch `OPENSTEP_nib_support`,
tip `d11b5291`) — the only converter that reads Resound's 1998 typed streams
(see `docs/RESOUND_SNDKIT_PLAN.md`, *NIB / Interface Builder file
migration*).  The converter is a **dev-time** tool: the CI never builds or runs
it — it only validates the files it produced (`resoundnib --check`) — so these
patches are reproducibility fixes for anyone who re-converts a nib with the
pinned converter, not gate dependencies.  They apply from the root of a source
checkout of the pinned tree (Gorm-0001 carries the two conversion changes,
Gorm-0002 the string-encoding fix, see below).

## Gorm-0001. `GormNibWrapperLoader`: the main menu name and a deterministic object walk (patch `Gorm-0001-nibwrapperloader-mainmenu-and-deterministic-load.diff`)

**Submitted upstream:** gnustep/apps-gorm issue [#105](https://github.com/gnustep/apps-gorm/issues/105) (2026-11-10), carrying both changes and the full diff, cross-referencing the runtime half (libs-gui issue #1032) and back.  gcasa replied 2026-11-11: he **took the `_NSMainMenu` remapping part** of the patch ("we can reconsider this after the release"); the determinism half is "at best a feature request" in his reading (the .gorm format was never designed to be deterministic; it does not help with merging — "this is what GUX is for").  The patch stays in the stack on the unchanged retirement rule (it leaves only on a pin bump to a commit that carries it).  (The patch is a dev-time reproducibility fix — the converter is never built by CI — so its upstream status does not gate anything; it is submitted for the benefit of anyone who re-converts Resound's 1998-era nibs with the pinned tree.)

**1. The main menu.** Legacy OpenStep/Rhapsody nibs name the
application's main menu `MainMenu` (or `_NSMainMenu`).  The gorm
runtime loader (`GSNibContainer -awakeWithContext:`) wires the menu
bar by looking up the name-table key `NSMenu` — so a converted gorm
that keeps the legacy name leaves the menu orphaned: the app runs
with no menu bar and the menu key-equivalents (File → Open, …) are
dead.  The fix renames the legacy main menu to `NSMenu` after the
loader's name-preserving attach loop (the object is already attached;
the rename updates the name-table entry the runtime looks up).  Modern
gorm documents already name the main menu `NSMenu` (the gorm document
model's `-attachObject:` does), so only the legacy conversion is
affected.

**2. The deterministic walk.** Converting the same nib twice
produced different *names*: the loader walks the object graph in set
enumeration order (a `NSSet` union of the container's two map
tables' keys, then the names map table's keys — both pointer-hash
ordered, so ASLR-ordered), and the document model's
`-setName:forObject:` names each unnamed object with the *first free
index* of its class base name — so the walk order decides which name
strings exist at all (converting `Resound.nib` twice gave
`MenuItem(2)` + `MenuItem(42)` in one run and `Menu(8)` +
`MenuItem(35)` in the next).  The fix records the graph in **decode
order**: the keyed unarchiver's `-unarchiver:didDecodeObject:`
delegate fires once per decoded object in a pure function of the
archive (the reader's typed-stream visitor is byte-ordered), and both
walks run in that order, with a set-order fallback for anything
missing from the record (should not occur).  The recording array is
allocated with `alloc/init`: the autoreleased `[NSMutableArray array]`
was double-freed through the pool drain at exit (11/11
`malloc_consolidate` aborts in bisection).

**Verified.** With this patch plus *G3* (the serialization half of the same
story), Resound's 1998 `Console.nib` and `Resound.nib` convert to byte-identical
`.gorm` files across 10 runs, the name-table key multiset is stable (83 keys for
`Resound`), and a `.gorm`→`.gorm` round-trip is byte-stable.  The only semantic
difference versus the old non-deterministic conversion: three auto-named objects
carry a different (now canonical) index; the menu structure is identical.  The
known-bad `WaveBuilder.bad.nib` (the pre-`NS`-prefix typed stream the reader
rejects) is untouched.

## Gorm-0002. `GormOpenStepNibReader`: string decoding follows the writer's system version (patch `Gorm-0002-openstepnibreader-string-encoding-per-system-version.diff`)

**Submitted upstream:** gnustep/apps-gorm issue [#110](https://github.com/gnustep/apps-gorm/issues/110) (2026-11-23), with PR [#111](https://github.com/gnustep/apps-gorm/pull/111) (2026-11-24) carrying the patch — the report is this section (Symptom through Verified, including the diff) plus the environment.  **Merged 2026-11-25** (gcasa's approval, the single commit unchanged, into `master` as `870f555`; issue #110 is closed, reason completed).  The pin is the `OPENSTEP_nib_support` branch, whose tip (`586af69`) is an ancestor of that merge — the branch's whole work is in `master`, which now carries the fix, so the next pin bump to a commit that carries `870f555` retires the patch (ADR 0010).  As with Gorm-0001 this is a dev-time converter fix — the CI never builds the converter, so the patch gates nothing — and it stays in the dev recipe until that bump.

**Suggested issue title:** *`GormOpenStepNibReader` decodes every string as NEXTSTEP: Rhapsody-stamped (system version 1000 or above) archives write UTF-8, so their non-ASCII strings convert to mojibake*

**Symptom** (any Rhapsody-stamped — system version 1000 or above — archive with non-ASCII strings; the corpus is the 1998 app's 44 typed-stream nibs, 43 of them stamped 1000, and the 11 that carry non-ASCII strings mangle): the reader decodes the archive's UTF-8 string bytes as single-byte NEXTSTEP.  An em dash (UTF-8 `E2 80 94` in the nib) comes out as `U+00ED U+00A0 U+00D4` (í, nbsp, Ô), and the apostrophe in "Resound's Web Page" (UTF-8 `E2 80 99`) as `U+00E2 U+0080 U+0099` (â plus two invisible C1 controls) — so the Filter's echo label renders í, nbsp, Ô where the nib holds one em dash, and the menu renders mojibake.

**Explanation.** The bug is a comment in `Plugins/Nib/GormOpenStepNibReader.m`: its `Text()` decodes *every* string in the typed stream as `NSNEXTSTEPStringEncoding`, under the note *"These archives predate UTF-8. Do not guess UTF-8 from byte validity."* — and that comment *is* the bug.  It assumes **every** archive the reader will ever read predates UTF-8, and decodes on that one assumption; but the archives split on the `NXSYSTEMVERSION` the writing toolchain stamps into the typed-stream header, and the two eras differ in exactly one thing that matters here — **how the string bytes are encoded**: **1000 or above** (Rhapsody, and every release of Mac OS X) wrote string bytes as **UTF-8**, while **below 1000** (NeXTSTEP/OpenStep) wrote **single-byte NEXTSTEP** text.  1000 is the value the Darwin 0.1 Objective-C runtime defines in `objc-1.3.1/typedstream.h`; the corpus's one sub-1000 file — the known-bad `WaveBuilder.bad.nib` — carries 930, and so do the genuinely-OpenStep MusicKit samples (`*-openstep.nib`): 930 and 1000 are the only two stamps in the trees.  Decoding a UTF-8 string as NEXTSTEP is corruption, not degradation — the em dash's three UTF-8 bytes are *legitimate* NEXTSTEP characters (í, nbsp, Ô) — so the reader is correct for pre-Rhapsody archives and wrong for Rhapsody-and-later ones.  **Affected:** the ≥ 1000 archives that contain non-ASCII strings; **not affected:** the sub-1000 ones — for them the NEXTSTEP decoding is already correct, and the patch's below-1000 path *is* today's code.

The stamp is the right signal because byte validity disambiguates in **neither** direction: one NEXTSTEP byte `0xD0` *is* the em dash (and an invalid UTF-8 lead byte), while the three-byte NEXTSTEP string `E2 80 94` (í, nbsp, Ô) is *simultaneously* a valid UTF-8 em dash — a "valid UTF-8 wins" rule would corrupt the 930 archives.  The pinned reader already parses the stamp into `ts_archive->system_version` (the field is in `GormOpenStepTypedStream.h`; `readArchive:` fills it) but never uses it; the fix keys the decode on it, per string: in a ≥ 1000 archive it prefers UTF-8 and falls back to NEXTSTEP for a string whose bytes are not valid UTF-8 (a Rhapsody archive may still hold a genuinely single-byte string, e.g. `0xDD` → `U+00E9`); in a sub-1000 archive it decodes NEXTSTEP only.  The reader's NSFont name bytes (a separate buffer with the same history) get the same gating.

And the fix belongs in the reader, not in another byte patch to the generated `.gorm` files: a `.gorm` string slot records an *encoding tag* (one byte per character, `NSISOLatin1StringEncoding` = 5; wide, `NSUnicodeStringEncoding` = 10), and the runtime unarchiver decodes the slot *by that tag* — it never re-sniffs the bytes.  Follow the apostrophe in "Resound's Web Page": the nib holds it as the UTF-8 bytes `E2 80 99`; put back into the still-tag-5 slot, the runtime reads three latin-1 code points `U+00E2 U+0080 U+0099` (â + two invisible C1 controls), and the menu kept printing `C3 A2 C2 80 C2 99` — exactly what the 2026-11-21 byte-level restoration produced.  Only decoding the bytes into the right *characters* at conversion time changes what the slot holds: the apostrophe becomes `U+2019` (≥ 256, so stored wide in a tag-10 slot), and the em dash becomes `U+2014`.  The difference is *when the bytes are interpreted* — that happens in the reader.

**Proposed fix:** thread the stamp (`archive->system_version`) through the reader — `Text`/`StringObject`, the selector paths, and the NSFont name bytes — and decode per the rules above.  The patch is `patches/Gorm-0002-openstepnibreader-string-encoding-per-system-version.diff`: the reader change, plus three `Tests/` cases that pin the decision itself — a 1000 archive with a UTF-8 string, a 1000 archive with a not-valid-UTF-8 string, and a 930 archive with a UTF-8-*looking* string, each through the reader, the `gormtool` CLI, and a keyed re-import.

```diff
diff --git a/Plugins/Nib/GormOpenStepNibReader.m b/Plugins/Nib/GormOpenStepNibReader.m
index bc1685a7..b88b6174 100644
--- a/Plugins/Nib/GormOpenStepNibReader.m
+++ b/Plugins/Nib/GormOpenStepNibReader.m
@@ -109,12 +109,20 @@ IsMenuMatrix(const ts_object *o)
   return NO;
 }
 
+/* The archive's system version is the writer toolchain's NXSYSTEMVERSION
+ * from the Objective-C runtime's typedstream.h:  1000 for Rhapsody and all
+ * versions of Mac OS X,  930 or below for NeXTSTEP/OpenStep.  Rhapsody and
+ * later write string bytes as UTF-8;  earlier systems wrote single-byte
+ * NEXTSTEP text.  Do not guess the encoding from byte validity alone - a
+ * NEXTSTEP byte can spell a valid UTF-8 sequence - but for archives stamped
+ * by a Rhapsody or later writer, prefer UTF-8, per string, falling back to
+ * NEXTSTEP for a string that is not valid UTF-8. */
 static NSString *
-Text(const ts_value *v)
+Text(const ts_value *v, int64_t systemVersion)
 {
   const char *s;
   size_t n;
-  NSString *result;
+  NSString *result = nil;
   if (v->kind == TS_V_NIL) return nil;
   if (v->kind == TS_V_STRING) { s = v->u.str.p; n = v->u.str.n; }
   else if (v->kind == TS_V_SELECTOR || v->kind == TS_V_SHARED
@@ -122,21 +130,24 @@ Text(const ts_value *v)
     { s = v->u.shared.text; n = v->u.shared.len; }
   else { Bad(NULL, @"expected string bytes"); return nil; }
   if (s == NULL) return nil;
-  /* These archives predate UTF-8.  Do not guess UTF-8 from byte validity. */
-  result = AUTORELEASE([[NSString alloc] initWithBytes: s length: n
-                                            encoding: NSNEXTSTEPStringEncoding]);
-  if (result == nil) Bad(NULL, @"invalid NEXTSTEP string");
+  if (systemVersion >= 1000)
+    result = AUTORELEASE([[NSString alloc] initWithBytes: s length: n
+                                              encoding: NSUTF8StringEncoding]);
+  if (result == nil || systemVersion < 1000)
+    result = AUTORELEASE([[NSString alloc] initWithBytes: s length: n
+                                              encoding: NSNEXTSTEPStringEncoding]);
+  if (result == nil) Bad(NULL, @"invalid string bytes");
   return result;
 }
 
 static NSString *
-StringObject(const ts_object *o)
+StringObject(const ts_object *o, int64_t systemVersion)
 {
   if (o == NULL) return nil;
   if (strcmp(o->cls->name.text, "NSString") || o->cls->version != 1
       || o->ngroups != 1 || strcmp(o->groups[0].encoding.text, "+"))
     Bad(o, @"expected NSString version 1");
-  return Text(&o->groups[0].vals[0]);
+  return Text(&o->groups[0].vals[0], systemVersion);
 }
 
 static NSNumber *Number(long long n)
@@ -240,6 +251,7 @@ static NSDictionary *UID(NSUInteger n)
   NSMutableArray *_rtf;
   const ts_object *_owner;
   unsigned _depth;
+  int64_t _systemVersion;
 }
 - (NSDictionary *) reference: (const ts_object *)o;
 - (NSData *) translate: (const ts_archive *)archive;
@@ -257,6 +269,7 @@ static NSDictionary *UID(NSUInteger n)
       _visible = [NSMutableArray new];
       _periodic = [NSMutableArray new];
       _rtf = [NSMutableArray new];
+      _systemVersion = 0;
     }
   return self;
 }
@@ -532,7 +545,9 @@ static NSDictionary *UID(NSUInteger n)
       GET("ff:");
       [d setObject: [NSNumber numberWithDouble: Real(v)] forKey: @"NSCurValue"];
       [d setObject: [NSNumber numberWithDouble: Real(v + 1) * 100.0] forKey: @"NSPercent"];
-      if (Text(v + 2)) [d setObject: [self literal: Text(v + 2)] forKey: @"NSAction"];
+      if (Text(v + 2, self->_systemVersion))
+        [d setObject: [self literal: Text(v + 2, self->_systemVersion)]
+           forKey: @"NSAction"];
       GET("c");
       GET("c");
     }
@@ -544,7 +559,9 @@ static NSDictionary *UID(NSUInteger n)
       [d setObject: [NSNumber numberWithDouble: Real(v + 3)] forKey: @"NSRowHeight"];
       [d setObject: [NSNumber numberWithDouble: Real(v + 4)] forKey: @"NSIntercellSpacingWidth"];
       OBJ(5, @"NSGridColor"); OBJ(6, @"NSBackgroundColor");
-      if (Text(v + 8)) [d setObject: [self literal: Text(v + 8)] forKey: @"NSDoubleAction"];
+      if (Text(v + 8, self->_systemVersion))
+        [d setObject: [self literal: Text(v + 8, self->_systemVersion)]
+           forKey: @"NSDoubleAction"];
       GET("@"); if (Object(v)) Bad(o, @"unsupported table auxiliary field");
       GET("@"); if (Object(v)) Bad(o, @"unsupported table auxiliary field");
       GET("@"); if (Object(v)) Bad(o, @"unsupported table auxiliary field");
@@ -601,7 +618,8 @@ static NSDictionary *UID(NSUInteger n)
           resource->ngroups != 1 ||
           strcmp(resource->groups[0].encoding.text, "@@"))
         Bad(o, @"unsupported cursor resource");
-      name = StringObject(Object(resource->groups[0].vals + 1));
+      name = StringObject(Object(resource->groups[0].vals + 1),
+                          self->_systemVersion);
       if (![name isEqual: @"NSIBeamCursor"] && ![name isEqual: @"NSArrowCursor"])
         Bad(o, @"unsupported cursor image");
       [d setObject: Number([name isEqual: @"NSIBeamCursor"] ? 1 : 0) forKey: @"NSCursorType"];
@@ -651,7 +669,8 @@ static NSDictionary *UID(NSUInteger n)
       INT(3, @"NSKeyEquivModMask"); INT(5, @"NSState");
       OBJ(6, @"NSImage"); OBJ(7, @"NSOnImage"); OBJ(8, @"NSOffImage");
       OBJ(9, @"NSMixedImage");
-      [d setObject: [self literal: Text(v + 10)] forKey: @"NSAction"];
+      [d setObject: [self literal: Text(v + 10, self->_systemVersion)]
+         forKey: @"NSAction"];
       OBJ(12, @"NSTarget");
       GET("@"); /* popup cell owner */
       if (c->version == 321) { GET("@"); OBJ(0, @"NSSubmenu"); }
@@ -691,7 +710,9 @@ static NSDictionary *UID(NSUInteger n)
     return;
   else if (IS("NSPopUpButton", 24))
     {
-      GET(":"); if (Text(v)) Bad(o, @"unsupported popup selector");
+      GET(":");
+      if (Text(v, self->_systemVersion))
+        Bad(o, @"unsupported popup selector");
       GET("@"); if (Object(v)) OBJ(0, @"NSMenu");
       GET("c"); if (Integer(v)) Bad(o, @"unsupported popup flag");
     }
@@ -719,7 +740,9 @@ static NSDictionary *UID(NSUInteger n)
       GET("@"); OBJ(0, @"NSPreviousKeyView");
       GET("icc@"); INT(0, @"NSTag"); OBJ(3, @"NSCell");
       GET("@"); OBJ(0, @"NSDelegate");
-      GET(":"); if (Text(v)) Bad(o, @"unsupported swapped text selector");
+      GET(":");
+      if (Text(v, self->_systemVersion))
+        Bad(o, @"unsupported swapped text selector");
     }
   else if (IS("NSViewTemplate", 46))
     { GET("@"); /* archived view class name */ }
@@ -750,7 +773,8 @@ static NSDictionary *UID(NSUInteger n)
     }
   else if (IS("NSTextField", 25))
     { GET("@"); OBJ(0, @"NSDelegate"); GET(":");
-      if (Text(v)) Bad(o, @"unsupported text-field validation selector"); }
+      if (Text(v, self->_systemVersion))
+        Bad(o, @"unsupported text-field validation selector"); }
   else if ((IS("NSCell", 60) || IS("NSCell", 62)))
     {
       GET("ii");
@@ -768,7 +792,8 @@ static NSDictionary *UID(NSUInteger n)
   else if (IS("NSActionCell", 17))
     {
       GET("i:"); INT(0, @"NSTag");
-      [d setObject: [self literal: Text(v + 1)] forKey: @"NSAction"];
+      [d setObject: [self literal: Text(v + 1, self->_systemVersion)]
+         forKey: @"NSAction"];
       GET("@");
       if (IsPopUpButtonCell(o)) OBJ(0, @"NSMenu");
       else if (strcmp(o->cls->name.text, "NSMenuItem")) OBJ(0, @"NSTarget");
@@ -865,7 +890,7 @@ static NSDictionary *UID(NSUInteger n)
     {
       size_t n, length;
       const unsigned char *bytes;
-      NSString *fontName;
+      NSString *fontName = nil;
       GET("i"); length = (size_t)Integer(v);
       if (*i >= o->ngroups) Bad(o, @"missing font bytes");
       g = &o->groups[(*i)++]; v = g->vals;
@@ -878,8 +903,13 @@ static NSDictionary *UID(NSUInteger n)
       }
       bytes = (const unsigned char *)v->u.str.p;
       for (n = 8; n < length && bytes[n]; n++) { }
-      fontName = AUTORELEASE([[NSString alloc] initWithBytes: bytes + 8 length: n - 8
-                                                  encoding: NSNEXTSTEPStringEncoding]);
+      if (self->_systemVersion >= 1000)
+        fontName = AUTORELEASE([[NSString alloc]
+            initWithBytes: bytes + 8 length: n - 8
+              encoding: NSUTF8StringEncoding]);
+      if (fontName == nil || self->_systemVersion < 1000)
+        fontName = AUTORELEASE([[NSString alloc] initWithBytes: bytes + 8 length: n - 8
+                                                      encoding: NSNEXTSTEPStringEncoding]);
       if (![fontName length]) Bad(o, @"empty font name");
       [d setObject: [self literal: fontName] forKey: @"NSName"];
       GET("f"); [d setObject: [NSNumber numberWithDouble: Real(v)] forKey: @"NSSize"];
@@ -955,7 +985,7 @@ static NSDictionary *UID(NSUInteger n)
     }
   if ([name isEqual: @"NSString"])
     {
-      ref = [self literal: StringObject(o)];
+      ref = [self literal: StringObject(o, self->_systemVersion)];
       [_references setObject: ref forKey: key];
       return ref;
     }
@@ -1003,6 +1033,9 @@ static NSDictionary *UID(NSUInteger n)
   NSDictionary *top, *plist;
   NSData *data;
   NSString *error = nil;
+  /* The writer toolchain's NXSYSTEMVERSION:  1000 for Rhapsody and Mac OS
+   * X,  930 or below for NeXTSTEP/OpenStep.  Decides the string encoding. */
+  self->_systemVersion = archive->system_version;
   if (archive->nroot != 1 || strcmp(archive->root[0].encoding.text, "@"))
     Bad(NULL, @"expected a single root object");
   root = Object(archive->root[0].vals);
diff --git a/Plugins/Nib/Tests/README.md b/Plugins/Nib/Tests/README.md
index beb7bc33..1fdb8c5a 100644
--- a/Plugins/Nib/Tests/README.md
+++ b/Plugins/Nib/Tests/README.md
@@ -23,6 +23,10 @@ standalone fixtures in `OpenStepFixtures` for manual inspection.
 
 Coverage:
 
+* String decoding per the archive's system version:  UTF-8 preferred (with a
+  per-string NEXTSTEP fallback) in Rhapsody and later archives stamped 1000
+  or above, NEXTSTEP only in earlier ones, so a NEXTSTEP byte that spells a
+  valid UTF-8 sequence is never misread.
 * Streamer versions 3 and 4, both byte orders, window/button graphs, unnamed
   objects, owner custom class, fractional geometry, shared outlet identity,
   window-template replacement, action endpoints, and periodic button timing.
diff --git a/Plugins/Nib/Tests/check.py b/Plugins/Nib/Tests/check.py
index bee97e35..06f3098e 100644
--- a/Plugins/Nib/Tests/check.py
+++ b/Plugins/Nib/Tests/check.py
@@ -102,6 +102,35 @@ def main():
                         # Periodic timing has integer precision in ordinary keyed nibs.
                         # Inspect the other graph invariants after a fresh-process reopen.
                         print(run([exe, reopened, 'roundtrip']), end='')
+        # The reader's string-encoding decision:  Rhapsody and Mac OS X
+        # (system version 1000 or above) wrote strings as UTF-8, so prefer
+        # UTF-8 per string and fall back to NEXTSTEP for one that is not
+        # valid UTF-8;  NeXTSTEP/OpenStep (930 or below) wrote single-byte
+        # NEXTSTEP text, and a NEXTSTEP byte can spell a valid UTF-8
+        # sequence, so never guess UTF-8 there.  The big-endian version 4
+        # header matches every real file of the 1998 corpus.
+        # Expected values follow GNUstep's NEXTSTEP character set, in which
+        # for example 0xE2 is U+00ED (i-acute) and 0xE9 is U+00D8 (O-stroke).
+        # (Loop-local names:  the legacy bundle section below reuses the
+        # matrix's writer and source, so do not clobber them here.)
+        for system_version, title, want_title in (
+            (1000, b"0.0\xe2\x80\x941.0", "0.0\u20141.0"),   # UTF-8 em dash
+            (1000, b"\xdd", "\u00e9"),                       # invalid UTF-8
+            ( 930, b"0.0\xe2\x80\x941.0", "0.0\u00ed\u00a0\u00d41.0"),
+        ):
+            uwriter = fixtures.Writer(">", 4, system_version)
+            uwriter.group("@", [fixtures.document(views=True, title=title)])
+            usource = tmp / f"unicode-v4-{system_version}-{title.hex()[:4]}.nib"
+            usource.write_bytes(uwriter.data)
+            print(run([translator, usource]), end='')
+            print(run([exe, usource, "unicode", want_title]), end='')
+            udestination = tmp / f"unicode-{system_version}-{title.hex()[:4]}.gorm"
+            output = run([ROOT / 'Tools/gormtool/obj/gormtool', '--read', usource, '--write', udestination])
+            assert (udestination / 'objects.gorm').stat().st_size > 0, output
+            ureopened = tmp / f"unicode-reopened-{system_version}-{title.hex()[:4]}.nib"
+            output = run([ROOT / 'Tools/gormtool/obj/gormtool', '--read', udestination, '--write', ureopened])
+            assert (ureopened / 'keyedobjects.nib').stat().st_size > 0, output
+            print(run([exe, ureopened, "unicode", want_title]), end='')
         for name, graph in [('objects', fixtures.document()),
                             ('scroll', fixtures.scroll_document()),
                             ('min-size', fixtures.document(views=True, window_min_size=True)),
diff --git a/Plugins/Nib/Tests/import.m b/Plugins/Nib/Tests/import.m
index 526db139..019589dc 100644
--- a/Plugins/Nib/Tests/import.m
+++ b/Plugins/Nib/Tests/import.m
@@ -26,7 +26,10 @@ int main(int argc, char **argv)
   PASS([pluginPath rangeOfString: @"GormCore/GormCore.framework"].location != NSNotFound,
     "importer comes from checkout framework")
   GormNibWrapperLoader *loader = [loaderClass new];
-  BOOL expected = argc < 3 || strcmp(argv[2], "roundtrip") == 0;
+  /* "unicode <want-title>":  the window title must decode to the bytes the
+   * archive's system version says they are (see the reader's Text()). */
+  BOOL unicode = argc > 2 && strcmp(argv[2], "unicode") == 0;
+  BOOL expected = argc < 3 || strcmp(argv[2], "roundtrip") == 0 || unicode;
   [NSClassSwapper setIsInInterfaceBuilder: YES];
   BOOL loaded = [loader loadFileWrapper: wrapper withDocument: doc];
   PASS(loaded == expected, "import succeeds only for valid preferred payloads")
@@ -52,7 +55,14 @@ int main(int argc, char **argv)
       PASS(window != nil, "unnamed top-level window is imported")
       for (id obj in [[window contentView] subviews])
         if ([obj isKindOfClass: [NSButton class]]) button = obj;
-      PASS([[window title] isEqual: @"OPENSTEP fixture"], "window title survives")
+      if (unicode)
+        {
+          NSString *wantTitle = [NSString stringWithUTF8String: argv[3]];
+          PASS([[window title] isEqual: wantTitle],
+            "window title decodes per the archive's system version")
+        }
+      else
+        PASS([[window title] isEqual: @"OPENSTEP fixture"], "window title survives")
       PASS([[button title] isEqual: @"Run"], "nested button survives")
       PASS(NSEqualRects([button frame], NSMakeRect(12.5,18.25,90.5,24.75)), "fractional geometry survives")
       PASS([[[doc filesOwner] className] isEqual: @"OpenStepTestOwner"], "owner custom class survives")
diff --git a/Plugins/Nib/Tests/make-openstep-fixtures.py b/Plugins/Nib/Tests/make-openstep-fixtures.py
index fc494ff8..330e97db 100644
--- a/Plugins/Nib/Tests/make-openstep-fixtures.py
+++ b/Plugins/Nib/Tests/make-openstep-fixtures.py
@@ -16,7 +16,9 @@ class Obj:
 
 
 def string(s):
-    return Obj([("NSString", 1)], [("+", [s.encode("ascii")])])
+    if not isinstance(s, bytes):
+        s = s.encode("ascii")
+    return Obj([("NSString", 1)], [("+", [s])])
 
 
 def array(items):
@@ -25,13 +27,15 @@ def array(items):
 
 
 class Writer:
-    def __init__(self, endian, version):
+    def __init__(self, endian, version, system_version=1000):
         self.order = endian
         self.data = bytearray([version, 11])
         self.data += b"streamtyped" if endian == "<" else b"typedstream"
         self.slots = 0
         self.objects = {}
-        self.integer(1000)
+        # The writer toolchain's NXSYSTEMVERSION:  1000 for Rhapsody and
+        # Mac OS X,  930 or below for NeXTSTEP/OpenStep.
+        self.integer(system_version)
 
     def integer(self, n):
         if -110 <= n <= 127:
@@ -92,7 +96,8 @@ class Writer:
                 raise ValueError(typ)
 
 
-def document(views=False, bad_version=False, window_min_size=False):
+def document(views=False, bad_version=False, window_min_size=False,
+             title="OPENSTEP fixture"):
     # Match import.m so imports and round trips exercise a custom owner class.
     owner = Obj([("NSCustomObject", 41)], [("@@", [string("OpenStepTestOwner"), None])])
     custom = Obj([("NSCustomObject", 41)],
@@ -121,7 +126,7 @@ def document(views=False, bad_version=False, window_min_size=False):
                         0, 0, 240, 100, 0, 0, 240, 100]),
                        ("@", [None]), ("@", [None]), ("@", [None]), ("@", [None])]
         window_groups = [("iiffffi@@@@@c", [3, 2, 100, 100, 240, 100, 0x40000000,
-                          string("OPENSTEP fixture"), string("NSWindow"),
+                          string(title), string("NSWindow"),
                           string("View"), view, None, 1]),
                          ("ffff", [0, 0, 1024, 768]),
                          ("c", [1 if window_min_size else 0])]
```

**Verified.** Re-converting the corpus's 43 stamped-1000 files with the patched reader changes exactly 11, all inside non-ASCII string payloads (em dash, apostrophe, ≤, π — each now the correct code point, stored wide); the other 32 files and every `data.classes` are byte-identical, and the one 930-stamped file (`WaveBuilder.bad.nib`) is untouched (the reader already rejects its pre-`NS` stream).  Every changed file loads through the real `NSBundle` machinery (61/61 `resoundnib --load`), the menu prints "Resound's Web Page" with a genuine `U+2019`, and the Filter's echo label prints `0.0—1.0 x Current Value` with a genuine em dash; the full `Tests/` suite (5854 checks) passes.
