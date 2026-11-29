/*
 * resoundaudio - Phase 5 verification of the SndKit audio layer:
 * the playback path, the global mute, the per-performance fader
 * volume, the buffer meter, and the SndStreamRecorder capture -
 * the device-dependent half of the app's SoundManager flow that
 * the headless contracts (sndsmoke, resoundio, resoundmodule)
 * cannot reach (docs/RESOUND_SNDKIT_PLAN.md, Phase 5).
 *
 * Usage: resoundaudio [input.wav]
 *   input.wav defaults to the test/Tone.wav fixture.
 *
 * 1. Creates the NSApplication object (never run): SndStreamManager
 *    enables its delegate messaging only when the main thread's run
 *    loop is in a mode, or an NSApp exists.  The tool spins the run
 *    loop manually, and GNUstep restores currentMode to nil the
 *    moment a mode run ends, so the mode half can never hold here;
 *    the NSApp half is the branch the real app satisfies.  The
 *    creation connects the window server backend, so the tool needs
 *    a display like the app does (CI runs it under xvfb).
 * 2. Probes portaudio (the backend the built MKPerformSndMIDI is
 *    linked against) directly: host APIs, device count, the
 *    default output and input.
 * 3. Loads the tone as an Snd and plays it ([snd play:], the SndKit
 *    SndPlayer path the app's SndView play: reduces to) with the
 *    app's SoundManager delegate contract (willPlay / didPlay with
 *    the SndPerformance, hadError) and an audio processor chain
 *    carrying the default post-fader plus a small meter processor
 *    that counts the performance buffers and their peak.  The wait
 *    is bounded (the duration plus a margin, hard-capped):
 *      - with an output device: willPlay and didPlay must arrive,
 *        no error, and the meter must have seen the tone (buffers
 *        and peak);
 *      - without: the stream never starts, the bounded wait
 *        expires, the performance never completes; the client is
 *        still welcomed, and its synthesis thread runs the
 *        initial seed buffers before it blocks, so the meter
 *        counts are reported, not asserted - the CI contract is
 *        no crash, no hang, no error delegate.
 * 4. Replays with the global mute ([Snd setMute:]): the mute
 *    zeroes the output buffer after the client processing
 *    (PerformSound's callback), so the meter still sees the tone
 *    and the completion is identical - the mute path runs without
 *    disturbing the performance.  Unmuted afterwards.
 * 5. Replays with the post-fader at 25%: the setAmp/getAmp
 *    round-trip is checked, and the playback must run clean with
 *    the fader in the chain.  The meter sits ahead of the
 *    post-fader (the chain runs the processors, then the fader),
 *    so its peak is the pre-fader level; the level change itself
 *    is what the listener hears, not something a headless meter
 *    can prove.
 * 6. Recording, the app's SoundManager record: flow (unit 1b):
 *    [SndStreamRecorder startRecordingToFile:] - with an input
 *    device: a short capture, the didStartRecording delivery
 *    checked (the delegate carries the zero-argument canary the
 *    upstream didStart guard requires, see the AudioDelegate
 *    notes), stopRecording, the capture reloaded through SndKit,
 *    the frame count asserted, the silence verdict reported (a
 *    phantom input with no real mic captures silence through a
 *    working path); without: the file setup still returns YES
 *    (it is a file verdict, not a device one), but the stream
 *    never opens, the didStart does not fire (reported, not
 *    asserted), and the capture reloads as a header with zero
 *    frames.  didFinishRecording is documented by SndKit but
 *    never sent in this snapshot, so it is not checked.
 *
 * Needs a display (the NSApplication of step 1, as the app does);
 * no audio device is required - without one it runs the
 * no-device contract.  Exit 0 = every assertion of the applicable
 * branch passed.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <SndKit/SndKit.h>
#import "Sound-ResoundSound.h"
#include <portaudio.h>
#import <stdlib.h>
#import <string.h>
#import <math.h>
#import <stdio.h>
#import <unistd.h>

static int failures = 0;

static void check (BOOL ok, const char *what)
{
    if (!ok)
	failures++;
    printf ("  [%s] %s\n", ok ? "ok" : "FAIL", what);
}

/* The wall clock, in the OpenStep reference-date seconds the
   delegate records.  Two steps on purpose: the prefix's gnustep-base
   declares +date with the clang-only instancetype return, and clang
   14 with the gnustep-2.2 runtime mis-parses a selector chained
   straight after such a send (a deterministic "expected ';' after
   expression" error), so the send and the selector stay apart. */
static double nowTime (void)
{
    NSDate *now = [NSDate date];
    return [now timeIntervalSinceReferenceDate];
}

/* The performance delegate: the app's SoundManager contract
   (willPlay / didPlay with the SndPerformance argument, the
   SndKit form; hadError on failure) plus the SndStreamRecorder
   pair (didStartRecording, the one-argument form; the zero-
   argument canary for the upstream guard).  The performance
   messages land on the main thread, delivered through the stream
   manager's main-thread connection; the recorder messages are
   sent directly from the stream (synth) thread.  main reads the
   counts only after the respective run has been allowed to
   settle, like the meter. */
@interface AudioDelegate : NSObject
{
@public
    int willPlayCount;
    int didPlayCount;
    int errorCount;
    int recordStartCount;
    int recordFinishCount;
    double willPlayTime;
    double didPlayTime;
}
- (void) didStartRecording;
@end

@implementation AudioDelegate
- init
{
    if ((self = [super init])) {
	willPlayCount = 0;
	didPlayCount = 0;
	errorCount = 0;
	recordStartCount = 0;
	recordFinishCount = 0;
	willPlayTime = 0.0;
	didPlayTime = 0.0;
    }
    return self;
}

- (void) resetPerfCounts
{
    willPlayCount = 0;
    didPlayCount = 0;
	errorCount = 0;
}

- (void) willPlay: (id) snd duringPerformance: (SndPerformance *) perf
{
    willPlayCount++;
    willPlayTime = nowTime ();
}

- (void) didPlay: (id) snd duringPerformance: (SndPerformance *) perf
{
    didPlayCount++;
    didPlayTime = nowTime ();
}

- (void) hadError: (id) snd
{
    errorCount++;
}

/* The zero-argument canary: SndStreamRecorder's didStart guard
   (SndStreamRecorder.m) checks
   @selector(didStartRecording) without the colon, so a delegate
   implementing only the documented one-argument method fails the
   check and never receives the send - an upstream selector typo
   (docs/GNUSTEP_BUILD.md, resoundaudio).  The canary satisfies the
   guard; the one-argument delivery below is what the check then
   verifies.  The app's SoundManager does not carry the canary
   (its no-op never fires), which is exactly why the app's
   completion is timer/stop-driven, not delegate-driven. */
- (void) didStartRecording
{
}

- (void) didStartRecording: (id) sender
{
    recordStartCount++;
}

- (void) didFinishRecording: (id) sender
{
    recordFinishCount++;
}
@end

/* The meter: a passive processor in the audio processor chain the
   performance buffers pass through (SndPerformance hands its
   filled buffer to the chain, the chain runs each active
   processor, the post-fader last).  It counts the buffers and
   tracks the peak amplitude - what the app's console meter is a
   view on.  The chain asks each processor to replace the buffer
   (processReplacingInputBuffer:outputBuffer:); the meter meters
   the input and returns NO, the base class's "no processing"
   answer, so the data passes through unaltered.  The callback
   runs on the stream thread; main reads the counts after the
   performance is done (a short settle spin first). */
@interface BufferMeter : SndAudioProcessor
{
@public
    long bufferCount;
    float peak;
}
- (void) resetMeter;
- (BOOL) processReplacingInputBuffer: (SndAudioBuffer *) inB
                        outputBuffer: (SndAudioBuffer *) outB;
@end

@implementation BufferMeter
- init
{
    if ((self = [super init])) {
	/* The base init leaves the processor inactive, and the
	   chain skips inactive processors. */
	[self setActive: YES];
	bufferCount = 0;
	peak = 0.0f;
    }
    return self;
}

- (void) resetMeter
{
    bufferCount = 0;
    peak = 0.0f;
}

- (BOOL) processReplacingInputBuffer: (SndAudioBuffer *) inB
                        outputBuffer: (SndAudioBuffer *) outB
{
    long frames = [inB lengthInSampleFrames];
    int channels = [inB channelCount];
    long f;
    int c;
    if (frames > 0 && channels > 0) {
	for (f = 0; f < frames; f++) {
	    for (c = 0; c < channels; c++) {
		float v = [inB sampleAtFrameIndex: (unsigned long) f
					   channel: c];
		if (v < 0.0f)
		    v = -v;
		if (v > peak)
		    peak = v;
	    }
	}
    }
    bufferCount++;
    return NO; /* the data is untouched */
}
@end

/* The device probe, through portaudio directly (the exact backend
   the built MKPerformSndMIDI is linked against; the tool links it
   itself rather than digging into the framework's C API). */
static int probeHostApis (void)
{
    int count;
    if (Pa_Initialize () != paNoError) {
	printf ("  [FAIL] Pa_Initialize\n");
	failures++;
	return -1;
    }
    count = Pa_GetHostApiCount ();
    printf ("  host APIs: %d", count);
    {
	int i;
	for (i = 0; i < count; i++) {
	    const PaHostApiInfo *info = Pa_GetHostApiInfo (i);
	    if (info != NULL)
		printf (" (%d: %s, %d devices)", i, info->name, info->deviceCount);
	}
	    printf (count > 0 ? "\n" : " - none\n");
    }
    return count;
}

static void probeDevices (void)
{
    int count = Pa_GetDeviceCount ();
    int outDev = Pa_GetDefaultOutputDevice ();
    int inDev = Pa_GetDefaultInputDevice ();
    printf ("  devices: %d", count);
    if (outDev != paNoDevice && outDev >= 0 && outDev < count)
	printf ("; default output: %s", Pa_GetDeviceInfo (outDev)->name);
    if (inDev != paNoDevice && inDev >= 0 && inDev < count)
	printf ("; default input: %s", Pa_GetDeviceInfo (inDev)->name);
    printf ("\n");
}

/* One bounded playback: primes mute/fader, plays, spins the run
   loop until the delegate says done or the deadline passes.
   Returns YES when the performance completed (didPlay). */
static BOOL runPlayback (Snd *snd, AudioDelegate *del, BufferMeter *meter,
			 SndAudioProcessorChain *chain,
			 BOOL mute, float faderAmp, double deadline,
			 int *completedOut)
{
    NSDate *t0;
    double elapsed;
    BOOL completed;

    [del resetPerfCounts];
    [meter resetMeter];
    [Snd setMute: mute];
    [[chain postFader] setAmp: faderAmp clearingEnvelope: NO];

    /* SndView play: first stops, then sets the delegate and plays;
       the sender argument is not used by the Snd methods. */
    [snd stop: snd];
    [snd setDelegate: del];
    [snd play: del];

    t0 = [NSDate date];
    completed = NO;
    do {
	elapsed = nowTime () - [t0 timeIntervalSinceReferenceDate];
	if (del->didPlayCount > 0)
	    completed = YES;
	if (elapsed >= deadline)
	    break;
	[[NSRunLoop currentRunLoop] runUntilDate:
	    [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    } while (!completed && elapsed < deadline);
    [Snd setMute: NO];

    /* Buffers in flight when the performance ends are still being
       processed on the stream thread; let them settle before main
       reads the meter. */
    [[NSRunLoop currentRunLoop] runUntilDate:
	[NSDate dateWithTimeIntervalSinceNow: 0.3]];
    *completedOut = completed ? 1 : 0;
    return completed;
}

int main (int argc, char **argv)
{
    NSAutoreleasePool *pool;
    NSString *tonePath;
    Snd *tone;
    AudioDelegate *del;
    BufferMeter *meter;
    SndAudioProcessorChain *chain;
    SndStreamRecorder *recorder;
    NSString *recPath;
    Snd *capture;
    int outDev;
    int inDev;
    double duration;
    double deadline;
    int completed = 0;
    int completed2 = 0;
    BOOL ok;
    BOOL hasInput;

    pool = [[NSAutoreleasePool alloc] init];

    tonePath = (argc > 1)
	? [NSString stringWithUTF8String: argv[1]]
	: nil;
    if (tonePath == nil) {
	tonePath = ( [[NSFileManager defaultManager] fileExistsAtPath: @"test/Tone.wav"] )
	    ? @"test/Tone.wav"
	    : @"Tone.wav";
    }
    printf ("resoundaudio: %s\n", [tonePath UTF8String]);

    /* 1. The application object, created but never run - the same
       condition the app satisfies when it plays.  SndStreamManager
       enables its delegate messaging (willPlay / didPlay / the
       recorder's did*) only when the main thread's run loop is in
       a mode, or an NSApp exists.  The tool spins the run loop
       manually, and GNUstep restores currentMode to nil the moment
       a mode run ends, so the mode half can never hold here; the
       NSApp half is the stable branch.  The creation connects the
       window server backend, so this needs a display like the app
       does (CI runs the tool under xvfb). */
    [[NSApplication alloc] init];
    check (NSApp != nil, "NSApplication created (the delegate messaging branch)");

    /* 2. The device probe. */
    printf ("== devices ==\n");
    if (probeHostApis () < 0)
	return 1;
    probeDevices ();
    outDev = Pa_GetDefaultOutputDevice ();
    inDev = Pa_GetDefaultInputDevice ();
    hasInput = !(inDev == paNoDevice || inDev < 0);

    /* 3. The tone, loaded the way resoundio loads its fixtures. */
    tone = [[Snd alloc] initFromForeignSoundFile: tonePath convert: NO];
    check (tone != nil, "tone loads as an Snd");
    if (tone == nil) {
	Pa_Terminate ();
	return 1;
    }
    check ([tone lengthInSampleFrames] > 0, "tone has frames");
    duration = [tone duration];
    printf ("  tone: %lu frames, %d ch, %.1f Hz, %.3f s\n",
	    (unsigned long) [tone lengthInSampleFrames],
	    [tone channelCount], (double) [tone samplingRate], duration);

    /* The performance chain: the default post-fader plus the meter. */
    meter = [[BufferMeter alloc] init];
    chain = [[SndAudioProcessorChain alloc] init];
    [chain addAudioProcessor: meter];
    check ([chain postFader] != nil, "the chain carries the default post-fader");
    [tone setAudioProcessorChain: chain];
    del = [[AudioDelegate alloc] init];

    if (outDev == paNoDevice || outDev < 0) {
	/* No output: the CI contract.  The PortAudio stream can never
	   start (Pa_OpenStream fails with no device), so the SndKit
	   client is welcomed and seeded with its initial buffers, its
	   synthesis thread runs them through the chain (the meter
	   sees the tone) and then blocks, because the dead stream
	   never feeds it more buffers.  The tone therefore never
	   reaches a DAC and the performance never completes.  The
	   gate is: run clean, no error delegate, no completion.  The
	   meter and the delegate counts are reported, not asserted -
	   they are the internal seed, not the contract. */
	printf ("== playback (no output device) ==\n");
	deadline = 3.0;
	runPlayback (tone, del, meter, chain, NO, 1.0f, deadline, &completed);
	check (!completed, "no output: the performance does not complete");
	check (del->errorCount == 0, "no output: no error delegate");
	printf ("  no output: willPlay=%d didPlay=%d error=%d, meter %ld buffers peak %.4f\n",
		del->willPlayCount, del->didPlayCount, del->errorCount,
		meter->bufferCount, (double) meter->peak);
    }
    else {
	printf ("== playback ==\n");
	deadline = duration + 8.0;
	runPlayback (tone, del, meter, chain, NO, 1.0f, deadline, &completed);
	check (completed, "didPlay arrived");
	check (del->willPlayCount >= 1, "willPlay arrived");
	check (del->errorCount == 0, "no error delegate");
	check (meter->bufferCount > 0, "the meter saw performance buffers");
	check (meter->peak > 0.01f, "the meter saw the tone (peak above silence)");
	printf ("  played %.3f s, %ld buffers, peak %.4f\n",
		(completed && del->willPlayTime > 0.0)
		    ? del->didPlayTime - del->willPlayTime : duration,
		meter->bufferCount, (double) meter->peak);

	printf ("== playback (global mute) ==\n");
	runPlayback (tone, del, meter, chain, YES, 1.0f, deadline, &completed2);
	check (completed2, "muted: didPlay arrived");
	check (del->errorCount == 0, "muted: no error delegate");
	check (meter->bufferCount > 0, "muted: the client still sees the tone");

	printf ("== playback (post-fader 25%%) ==\n");
	runPlayback (tone, del, meter, chain, NO, 0.25f, deadline, &completed2);
	check ([[chain postFader] getAmp] > 0.24f && [[chain postFader] getAmp] < 0.26f,
	       "the fader carries the 25% setting (setAmp/getAmp round-trip)");
	check (completed2, "faded: didPlay arrived");
	check (meter->bufferCount > 0, "faded: the meter saw the tone");
	check (meter->peak > 0.0f, "faded: the tone is not gone");
	printf ("  faded run: %ld buffers, pre-fader peak %.4f\n",
		meter->bufferCount, (double) meter->peak);
	/* The meter sits ahead of the post-fader in the chain (the
	   chain runs the processors, then the fader), so the peak it
	   reports is the pre-fader level; the level change itself is
	   what the listener hears - a headless meter cannot prove it. */
    }

    /* 6. Recording, the SoundManager record: flow (unit 1b).  The
       return of startRecordingToFile is a file verdict, not a device
       one (it succeeds wherever the file opens).  The capture is a
       device verdict: the stream opens only with a valid input, and
       the portaudio backend keeps the input stream parameter
       non-NULL (the paNoDevice default lands in an unsigned index
       and becomes an invalid device, so Pa_OpenStream fails), which
       means: no input device - the stream never starts, the recorder
       is welcomed and then blocks, and the capture file is a header
       with zero frames.  The assertions branch on the input device;
       the content verdict is a report in both cases. */
    printf ("== recording ==\n");
    recPath = [NSString stringWithFormat:
	       @"resoundaudio-record-%d.wav", (int) getpid ()];
    recorder = [[SndStreamRecorder alloc] init];
    [recorder setDelegate: del];
    [recorder setStartTriggerThreshold: -1.0f];
    if (!hasInput)
	printf ("  (no input device)\n");
    ok = [recorder startRecordingToFile: recPath];
    check (ok, "startRecordingToFile (the file setup)");
    if (ok) {
	/* Capture half a second, stop, let the flush settle.
	   SndKit documents didFinishRecording in the protocol
	   header, but no code in this snapshot ever sends it
	   (the app's unit 1b works around it with its own
	   duration timer and stop:); the app's flow is stop
	   plus a read-back, so that is what the test does. */
	[[NSRunLoop currentRunLoop] runUntilDate:
	    [NSDate dateWithTimeIntervalSinceNow: 0.5]];
	[recorder stopRecording];
	[[NSRunLoop currentRunLoop] runUntilDate:
	    [NSDate dateWithTimeIntervalSinceNow: 1.0]];
	if (hasInput) {
	    /* The didStart send fires on the first captured buffer
	       (while the internal recorder's framesRecorded is still
	       0), so it must have landed by now. */
	    check (del->recordStartCount >= 1, "didStartRecording arrived");
	}
	else
	    printf ("  no input: didStart did not fire (the stream is dead)\n");
	capture = [[Snd alloc] initFromForeignSoundFile: recPath convert: NO];
	check (capture != nil, "the capture reloads as an Snd");
	if (capture != nil) {
	    if (hasInput)
		check ([capture lengthInSampleFrames] > 0, "the capture has frames");
	    /* A view over the sound's samples through SndKit's own
	       buffer machinery; sampleAtFrameIndex reads in the
	       buffer's format, so the scan is format agnostic. */
	    {
		SndAudioBuffer *view = [SndAudioBuffer audioBufferWithSnd: capture
						inRange: NSMakeRange (0,
								    [capture lengthInSampleFrames])];
		long frames = [view lengthInSampleFrames];
		int channels = [view channelCount];
		long f;
		int c;
		int anyNonZero = 0;
		for (f = 0; f < frames && !anyNonZero; f++) {
		    for (c = 0; c < channels; c++) {
			float v = [view sampleAtFrameIndex: (unsigned long) f
						   channel: c];
			if (v != 0.0f) {
			    anyNonZero = 1;
			    break;
			}
		    }
		}
		/* A report, not a check: with no real microphone
		   behind the input (no input device at all, or a
		   phantom one) the capture is digital silence
		   through a fully working path; on a machine with a
		   real mic this is where the sound would show. */
		printf ("  capture: %lu frames, %d ch - %s\n",
			(unsigned long) frames, channels,
			anyNonZero != 0
			    ? "sound present"
			    : !hasInput
				? "digital silence (no input device)"
				: "digital silence (phantom input?)");
	    }
	}
	[[NSFileManager defaultManager] removeItemAtPath: recPath error: nil];
    }

    Pa_Terminate ();
    printf ("resoundaudio: %d failure%s\n", failures, failures == 1 ? "" : "s");
    [pool drain];
    return failures == 0 ? 0 : 1;
}
