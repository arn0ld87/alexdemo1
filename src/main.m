#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/CADisplayLink.h>
#import <AudioToolbox/AudioToolbox.h>
#include "scene.h"
#include <stdatomic.h>
#include <mach/mach_time.h>
#include <math.h>
#include "music.h"

static AudioUnit output;
static atomic_uint audioFrames;
static _Atomic double songStart;
static double secondsPerTick;

// The output thread only copies interleaved stereo frames from the finished mix.
static OSStatus play(void *context, AudioUnitRenderActionFlags *flags,
                     const AudioTimeStamp *stamp, UInt32 bus, UInt32 count,
                     AudioBufferList *buffers) {
    (void)context; (void)flags; (void)bus;
    unsigned frame = atomic_load_explicit(&audioFrames, memory_order_relaxed);
    // Both the audio presentation timestamp and CADisplayLink use host time.
    if (stamp && (stamp->mFlags & kAudioTimeStampHostTimeValid)) {
        double origin = stamp->mHostTime * secondsPerTick - (double)frame / sampleRate;
        atomic_store_explicit(&songStart, origin, memory_order_relaxed);
    }
    readMusic(buffers->mBuffers[0].mData, frame, count);
    atomic_store_explicit(&audioFrames, frame + count, memory_order_relaxed);
    return noErr;
}

static void check(OSStatus status, const char *operation) {
    if (status != noErr) {
        fprintf(stderr, "%s failed (OSStatus %d)\n", operation, (int)status);
        exit(1);
    }
}

static void prepareAudio(void) {
    mach_timebase_info_data_t clock;
    mach_timebase_info(&clock);
    secondsPerTick = 1e-9 * clock.numer / clock.denom;
    AudioComponentDescription desc = {
        .componentType = kAudioUnitType_Output,
        .componentSubType = kAudioUnitSubType_DefaultOutput,
        .componentManufacturer = kAudioUnitManufacturer_Apple
    };
    AudioComponent component = AudioComponentFindNext(NULL, &desc);
    if (!component) {
        fputs("No default audio output component\n", stderr);
        exit(1);
    }
    check(AudioComponentInstanceNew(component, &output), "AudioComponentInstanceNew");
    AudioStreamBasicDescription format = {
        .mSampleRate = sampleRate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked,
        .mBytesPerPacket = 8, .mFramesPerPacket = 1, .mBytesPerFrame = 8,
        .mChannelsPerFrame = 2, .mBitsPerChannel = 32
    };
    check(AudioUnitSetProperty(output, kAudioUnitProperty_StreamFormat,
          kAudioUnitScope_Input, 0, &format, sizeof format), "Stereo format");
    AURenderCallbackStruct callback = { play, NULL };
    check(AudioUnitSetProperty(output, kAudioUnitProperty_SetRenderCallback,
          kAudioUnitScope_Input, 0, &callback, sizeof callback), "Render callback");
    check(AudioUnitInitialize(output), "AudioUnitInitialize");
}

@interface DemoWindow : NSWindow <NSApplicationDelegate>
@end

@implementation DemoWindow {
    CAMetalLayer *surface;
    id<MTLCommandQueue> queue;
    id<MTLRenderPipelineState> pipeline;
    CADisplayLink *link;
    unsigned frames;
}

- (BOOL)canBecomeKeyWindow { return YES; }

- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53) [NSApp terminate:nil]; // Escape
}

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    queue = [device newCommandQueue];
    if (!queue) {
        fputs("Metal device or command queue unavailable\n", stderr);
        exit(1);
    }
    surface = [CAMetalLayer layer];
    surface.device = device;
    surface.pixelFormat = MTLPixelFormatBGRA8Unorm;
    surface.contentsScale = self.backingScaleFactor;
    self.contentView.layer = surface;
    self.contentView.wantsLayer = YES;
    surface.drawableSize = [self.contentView convertRectToBacking:self.contentView.bounds].size;

    pipeline = makePipeline(device);
    if (!pipeline) exit(1);
    renderMusic();
    prepareAudio();
    self.backgroundColor = NSColor.blackColor;
    self.level = NSMainMenuWindowLevel + 1;
    self.collectionBehavior = NSWindowCollectionBehaviorMoveToActiveSpace;
    [self makeKeyAndOrderFront:nil];
    // A standalone command-line launch has no app launcher to transfer focus.
    [NSApp activateIgnoringOtherApps:YES];
    [NSCursor hide];

    link = [self displayLinkWithTarget:self selector:@selector(draw:)];
    [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    check(AudioOutputUnitStart(output), "AudioOutputUnitStart");
    [NSTimer scheduledTimerWithTimeInterval:duration target:NSApp
                                  selector:@selector(terminate:) userInfo:nil repeats:NO];
}

- (void)draw:(CADisplayLink *)display {
    @autoreleasepool {
        id<CAMetalDrawable> image = [surface nextDrawable];
        if (!image) return;
        id<MTLCommandBuffer> commands = [queue commandBuffer];
        unsigned sample = atomic_load_explicit(&audioFrames, memory_order_relaxed);
        // Interpolate across sound buffers for smooth motion between callbacks.
        double origin = atomic_load_explicit(&songStart, memory_order_relaxed);
        double at = (display.targetTimestamp - origin) * sampleRate;
        if (origin && fabs(at - sample) < .15 * sampleRate)
            sample = (unsigned)fmax(0, at);
        encodeScene(commands, pipeline, image.texture, sample);
        [commands presentDrawable:image];
        [commands commit];
        ++frames;
    }
}

- (void)applicationWillTerminate:(NSNotification *)note {
    [link invalidate];
    [NSCursor unhide];
    check(AudioOutputUnitStop(output), "AudioOutputUnitStop");
    check(AudioUnitUninitialize(output), "AudioUnitUninitialize");
    check(AudioComponentInstanceDispose(output), "AudioComponentInstanceDispose");
    fprintf(stderr, "%u Metal frames, %u stereo frames at %d Hz\n",
            frames, atomic_load(&audioFrames), sampleRate);
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        __attribute__((objc_precise_lifetime)) DemoWindow *window =
            [[DemoWindow alloc] initWithContentRect:NSScreen.mainScreen.frame
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        app.delegate = window;
        [app run];
    }
    return 0;
}
