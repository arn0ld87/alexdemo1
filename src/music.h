#pragma once

// 32 bars of 4/4 at 128 BPM. A sixteenth is exactly 5,625 stereo frames.
enum {
    sampleRate = 48000,
    bpm = 128,
    stepFrames = sampleRate * 60 / (4 * bpm),
    barFrames = 16 * stepFrames,
    musicFrames = 32 * barFrames,
    duration = musicFrames / sampleRate
};

void renderMusic(void);
void readMusic(float *stereo, unsigned first, unsigned count);
void musicPulse(unsigned frame, float levels[4]);
