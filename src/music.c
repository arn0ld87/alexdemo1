// From Noise to Order
// The score is in sixteenths. All voices render into zero-filled RAM at launch.
#include "music.h"
#include <math.h>
#include <stdint.h>
#include <string.h>

typedef struct { float l, r; } Stereo;
static Stereo mix[musicFrames], space[musicFrames];
static uint32_t seed;
static const float tau = 6.28318530718f;

// Four control signals derived from the exact note onsets, at 200 Hz.
enum { tickFrames = sampleRate / 200, ticks = musicFrames / tickFrames };
static float pulses[ticks + 1][4];

static void trigger(int frame, int lane, float level) {
    static const float decay[] = { .966f, .951f, .930f, .981f };
    for (int i = frame / tickFrames; i < ticks && level > .001f; ++i) {
        pulses[i][lane] = fmaxf(level, pulses[i][lane]);
        level *= decay[lane];
    }
}

void musicPulse(unsigned frame, float levels[4]) {
    if (frame >= musicFrames) frame = musicFrames - 1;
    int i = frame / tickFrames;
    float f = (frame % tickFrames) / (float)tickFrames;
    for (int j = 0; j < 4; ++j)
        levels[j] = pulses[i][j] + f * (pulses[i + 1][j] - pulses[i][j]);
}

static float noise(void) {
    seed ^= seed << 13;
    seed ^= seed >> 17;
    seed ^= seed << 5;
    return (int32_t)seed * (1.0f / 2147483648.f);
}

static float ramp(float x) {
    x = fminf(1, fmaxf(0, x));
    return x * x * (3 - 2 * x);
}

static void add(int i, float sample, float pan, float send) {
    float l = sample * (1 - pan), r = sample * (1 + pan);
    mix[i].l += l;
    mix[i].r += r;
    space[i].l += send * l;
    space[i].r += send * r;
}

enum Voice { Pad, Bell, Pluck, Lead, Bass };

// Each instrument has its own pitch, brightness and amplitude envelopes.
static void note(enum Voice voice, int at, float pitch, float steps, float level, float pan) {
    if (voice == Bell || voice == Lead) trigger(at, 3, 7 * level);
    if (voice == Pluck) trigger(at, 2, 9 * level);
    static const float tails[] = { .78f, 1.15f, .22f, .38f, .06f };
    static const float sends[] = { .23f, .72f, .46f, .47f, 0 };
    float hz = 440 * exp2f((pitch - 69) / 12);
    float gate = steps * stepFrames / sampleRate;
    float tail = tails[voice], offset = noise() * 3;
    int end = at + (int)((gate + tail) * sampleRate);
    for (int i = at; i < end && i < musicFrames; ++i) {
        float t = (i - at) * (1.f / sampleRate);
        float p = tau * hz * t;
        float env = ramp((gate + tail - t) / tail);
        float x;
        switch (voice) {
            case Pad: {
                // Two drifting reeds, with their upper partials opening slowly.
                float bend = .33f * sinf(3.2f * t + offset);
                float air = .30f + .18f * sinf(2.4f * t + offset);
                x = .5f * (sinf(p * .998f + bend + air * sinf(p)) +
                           sinf(p * 1.002f - bend + offset)) + .12f * sinf(3 * p);
                env *= ramp(t / .49f);
                break;
            }
            case Bell:
                // A glass strike with inharmonic modes that die before the core.
                x = sinf(p + .38f * expf(-8 * t) * sinf(2.013f * p))
                    + .33f * sinf(2.71f * p) * expf(-5 * t)
                    + .16f * sinf(5.43f * p) * expf(-13 * t);
                env *= ramp(t * 230) * expf(-1.85f * t);
                break;
            case Pluck:
                x = sinf(p + (1.48f * expf(-25 * t) + .21f) * sinf(p))
                    + .24f * sinf(2.006f * p);
                env *= ramp(t * 310) * expf(-10 * t);
                break;
            case Lead: {
                float vibrato = .11f * ramp(t * 4) * sinf(t * 32);
                float edge = .48f * expf(-7 * t);
                x = sinf(p + vibrato + edge * sinf(2 * p))
                    + .32f * sinf(2.003f * p + vibrato)
                    + .20f * sinf(p * .997f) + .13f * sinf(3 * p);
                env *= ramp(t * 74) * (.54f + .46f * expf(-6 * t));
                break;
            }
            case Bass:
                p += .29f * (1 - expf(-80 * t));
                x = tanhf(1.13f * sinf(p) + .54f * sinf(2 * p)
                          + (.17f + .26f * expf(-11 * t)) * sinf(3 * p));
                env *= ramp(t * 165) * (.68f + .32f * expf(-5 * t));
                break;
        }
        add(i, level * env * x, pan, sends[voice]);
    }
}

enum Drum { Kick, Snare, Hat, OpenHat, Tick };

static void drum(enum Drum drum, int at, float level, float pan) {
    if (drum == Kick) trigger(at, 0, level / .42f);
    if (drum == Snare) trigger(at, 1, level / .265f);
    if (drum == Tick || drum == OpenHat) trigger(at, 2, 7 * level);
    static const float lengths[] = { .48f, .38f, .087f, .29f, .043f };
    float low = 0, mid = 0;
    int end = at + (int)(lengths[drum] * sampleRate);
    if (drum == Kick) {
        // Make room for the transient without a hard gain change at the beat.
        for (int i = at - 240; i < end && i < musicFrames; ++i) {
            if (i < 0) continue;
            float t = (i - at) * (1.f / sampleRate);
            float g = 1 - 1.42f * level * ramp(1 + t * 200) * expf(-14 * fabsf(t));
            mix[i].l *= g;
            mix[i].r *= g;
        }
    }
    for (int i = at; i < end && i < musicFrames; ++i) {
        float t = (i - at) * (1.f / sampleRate), n = noise();
        low += .105f * (n - low);
        mid += .49f * (n - mid);
        float x;
        if (drum == Kick) {
            float p = tau * (49 * t + 2.45f * (1 - expf(-44 * t))
                              + .58f * (1 - expf(-330 * t)));
            x = tanhf(1.48f * sinf(p)) * expf(-9.8f * t)
                + .42f * mid * expf(-220 * t);
        } else if (drum == Snare) {
            float clap = t < .033f ? expf(-150 * fmodf(t, .011f)) : expf(-19 * (t - .033f));
            x = 1.45f * (mid - low) * clap
                + .64f * sinf(tau * (182 * t + 1 - expf(-65 * t))) * expf(-24 * t);
        } else if (drum == Tick) {
            x = (sinf(tau * (1370 + pan * 830) * t) + mid) * expf(-193 * t);
        } else {
            x = (n - mid + .33f * (mid - low)) * expf(-(drum == Hat ? 75 : 19) * t);
        }
        float env = ramp(t * 2200) * ramp((end - i) / 240.f);
        add(i, level * x * env, pan, drum == Kick ? 0 : .27f);
    }
}

// Filtered air rises into each transition and leaves a much darker wash behind.
static void swell(int center, float rise, float fall, float level) {
    int begin = center - (int)(rise * sampleRate), end = center + (int)(fall * sampleRate);
    for (int side = -1; side <= 1; side += 2) {
        float lo = 0, hi = 0;
        for (int i = begin; i < end && i < musicFrames; ++i) {
            if (i < 0) continue;
            float t = (i - center) * (1.f / sampleRate);
            float a = ramp(1 + (t < 0 ? t / rise : -t / fall));
            float color = t < 0 ? a * a : expf(-2 * t);
            float n = noise();
            lo += (.012f + .092f * color) * (n - lo);
            hi += (.072f + .45f * color) * (n - hi);
            add(i, (hi - lo) * level * a, .65f * side, .39f);
        }
    }
}

// Two bowed partials converge on a stable pitch from opposite sides.
static void reverseBell(int end, float pitch, int steps, float level) {
    float hz = 440 * exp2f((pitch - 69) / 12);
    int length = steps * stepFrames;
    for (int n = 1; n < length; ++n) {
        float t = n * (1.f / sampleRate), p = tau * hz * t;
        float amp = level * ramp(1 - n / (float)length) * ramp(t * 21);
        float bend = t * t * 5;
        add(end - n, amp * sinf(p - bend), -.66f, .59f);
        add(end - n, amp * sinf(p + bend + .7f), .66f, .59f);
    }
}

// Chords use close upper voices so that common tones survive the bass changes.
typedef struct { int bass, tones[4]; } Chord;
enum Harmony { Dm, Bb, FoverA, C, Gm, Asus, A7, D };
static const Chord chords[] = {
    {38, {53, 57, 62, 64}}, {34, {53, 57, 60, 62}},
    {33, {53, 57, 60, 67}}, {36, {52, 55, 60, 62}},
    {31, {53, 58, 62, 69}}, {33, {52, 55, 57, 62}},
    {33, {52, 55, 61, 64}}, {38, {54, 57, 62, 64}}
};
static const uint8_t score[32] = {
    Dm, Dm, Dm, Dm, Bb, C, Dm, Asus,
    Dm, Bb, FoverA, C, Gm, Bb, Asus, A7,
    Dm, C, Bb, A7, Dm, Bb, FoverA, C,
    Gm, Bb, Asus, A7, D, D, D, D
};

// Each row is a phrase of the main melody. Triples are onset, pitch and gate.
static const uint8_t theme[8][18] = {
    {0,69,2, 3,74,2, 6,76,1, 8,77,4, 14,76,1},
    {0,74,5, 7,69,2, 10,65,2, 14,67,1},
    {0,69,2, 3,72,2, 6,76,1, 8,77,4, 13,76,2},
    {0,79,4, 6,76,3, 10,74,3},
    {0,70,2, 3,74,2, 6,77,1, 8,81,4, 14,79,1},
    {0,77,4, 6,74,3, 11,69,1, 13,72,1},
    {0,76,5, 7,69,2, 10,74,4},
    {0,73,4, 6,76,2, 9,69,2}
};

static void arrange(int bar) {
    int at = bar * barFrames;
    Chord chord = chords[score[bar]];
    int full = bar >= 20 && bar < 28;
    int groove = full || (bar >= 8 && bar < 16);
    int bridge = bar >= 16 && bar < 20;
    if (bar >= 2 && bar <= 28) {
        float sustain = bar == 28 ? 45 : bar == 19 || bar == 27 ? 11 : 15;
        float gain = bar < 4 ? .022f : full ? .050f : .039f;
        for (int j = 0; j < 4; ++j) {
            note(Pad, at + j * 620, chord.tones[j], sustain, gain, (j & 1 ? .42f : -.42f));
        }
    }
    if (bar < 4) {
        // Unpitched flecks gradually lock to the grid and the D-minor motif.
        for (int j = 1; j < 16; ++j) {
            float scatter = (4 - bar) * .11f;
            int hit = at + (int)((j + scatter * noise()) * stepFrames);
            float gain = .025f + .021f * noise();
            drum(Tick, hit, gain, noise() * .85f);
            if (j % 4 == 2) {
                float pitch = chord.tones[(j / 4 + bar) % 4] + 12 + scatter * noise();
                note(Bell, hit, pitch, 3, .035f, .6f * noise());
            }
        }
        static const int motif[] = {57, 62, 64, 65};
        note(Bell, at + 2 * stepFrames, motif[bar], 12, .13f, .15f - bar * .09f);
        return;
    }
    if (bar >= 28) return;

    // The broken chord grows from a few isolated notes into a spinning pattern.
    static const uint8_t arp[] = {0,2,1,3, 1,2,3,2, 0,3,1,2, 3,1,2,1};
    int stop = bar == 19 || bar == 27 ? 12 : 16;
    for (int j = 0; j < stop; ++j) {
        if (bar < 8 && j % 4 != 2 && j % 8 != 0) continue;
        if (bridge && j % 3 != 0) continue;
        if (groove && !full && j % 2 && j != 7 && j != 13) continue;
        int pitch = chord.tones[arp[j]] + ((j == 7 || j == 12) ? 12 : 0);
        int hit = at + j * stepFrames + (j % 2 ? 270 : 0);
        note(Pluck, hit, pitch, 1.3f, (j % 3 ? .058f : .085f), .46f * sinf(j * 2.1f));
    }
    if (groove) {
        const uint8_t *phrase = theme[bar - (full ? 20 : 8)];
        for (int n = 0; n < 18 && phrase[n + 1]; n += 3) {
            int hit = at + phrase[n] * stepFrames;
            int pitch = phrase[n + 1], gate = phrase[n + 2];
            if (full && (bar == 22 || bar == 26) && n == 0) pitch += 12;
            note(full ? Lead : Bell, hit, pitch, gate * .85f,
                 (full ? .122f : .108f) * (gate == 1 ? .74f : 1), .05f);
            if (full && gate >= 3)
                note(Bell, hit + 520, pitch - 12, gate, .103f, -.19f);
            if (full && gate >= 2)
                note(Lead, hit + 845, pitch + .064f, gate * .68f, .029f,
                     bar & 1 ? .78f : -.78f);
        }
        static const int bassSteps[] = {0, 3, 6, 8, 11, 14};
        for (int j = 0; j < 6 && bassSteps[j] < stop; ++j) {
            if (!full && (j == 1 || j == 4)) continue;
            int octave = j == 5 && bar % 2 ? 12 : 0;
            note(Bass, at + bassSteps[j] * stepFrames, chord.bass + octave,
                 full ? 1.68f : (j % 3 ? 1.4f : 4.7f), .188f, 0);
        }
    } else {
        note(Bass, at, chord.bass, bridge ? 10 : 6, .142f, 0);
        if (bar < 8) note(Bass, at + 9 * stepFrames, chord.bass, 3, .12f, 0);
        if (bridge) {
            static const int answer[] = {77, 76, 74, 73};
            note(Lead, at, answer[bar - 16], 7, .093f, -.18f);
            note(Bell, at + 6 * stepFrames, chord.tones[1] + 12, 4, .11f, .26f);
        }
    }
}

static void rhythm(int bar) {
    int at = bar * barFrames;
    if (bar == 28) {
        drum(Kick, at, .39f, 0);
        return;
    }
    if (bar >= 16 && bar < 20) {
        if (bar >= 18) {
            int spacing = bar == 18 ? 4 : 1;
            for (int j = 0; j < (bar == 19 ? 13 : 16); j += spacing)
                drum(Snare, at + j * stepFrames, .035f + (j + (bar - 18) * 16) * .004f, .17f * noise());
        }
        return;
    }
    for (int j = 0; j < 16; ++j) {
        if (bar == 27 && j >= 12) break;
        int hit = at + j * stepFrames;
        if (bar < 8) {
            if (j % 8 == 0) drum(Kick, hit, .19f + .03f * (bar - 4), 0);
            if (j % 4 == 2) drum(Hat, hit, .058f, .32f);
        } else {
            int four = bar >= 20;
            if (four ? j % 4 == 0 : (j == 0 || j == 6 || j == 10 || (bar % 2 && j == 13)))
                drum(Kick, hit, four ? .42f : .38f, 0);
            if (four ? j % 8 == 4 : j == 8) drum(Snare, hit + 172, .265f, -.04f);
            if (j % 4 == 2)
                drum(four ? OpenHat : Hat, hit, .12f, .28f);
            if ((j % 2 && four) || j == 7 || j == 15)
                drum(Hat, hit + 290, .064f + .019f * noise(), -.39f);
        }
    }
    if (bar == 7 || bar == 15 || bar == 23) {
        for (int j = 12; j < 16; ++j)
            drum(Snare, at + j * stepFrames, .08f + (j - 12) * .042f, (j - 14) * .19f);
    }
}

static void resolve(void) {
    int at = 28 * barFrames;
    // The first phrase returns with F sharp in place of F natural.
    static const int close[][3] = {
        {0, 69, 4}, {6, 74, 4}, {12, 76, 3}, {16, 78, 8}, {26, 76, 4}, {32, 74, 11}
    };
    note(Bass, at, 38, 29, .20f, 0);
    note(Pad, at, 50, 44, .083f, 0);
    for (int n = 0; n < 6; ++n) {
        int hit = at + close[n][0] * stepFrames;
        note(Bell, hit, close[n][1], close[n][2], .168f, .12f);
        note(Lead, hit, close[n][1] - 12, close[n][2], .077f, -.16f);
    }
}

// A dotted-eighth cross delay feeds four mutually coupled, damped room taps.
static void master(void) {
    static const int lengths[] = { 1559, 2053, 2539, 3049 };
    float room[4][3050] = {{0}}, tap[4] = {0}, dc[2] = {0};
    int pos[4] = {0};
    Stereo echo = {0};
    for (int i = 0; i < musicFrames; ++i) {
        int past = i - 3 * stepFrames;
        if (past >= 0) {
            echo.l += .31f * (space[past].r - echo.l);
            echo.r += .31f * (space[past].l - echo.r);
        }
        space[i].l += .39f * echo.l;
        space[i].r += .39f * echo.r;
        float sum = 0;
        for (int j = 0; j < 4; ++j) {
            tap[j] += .42f * (room[j][pos[j]] - tap[j]);
            sum += tap[j];
        }
        for (int j = 0; j < 4; ++j) {
            float input = j & 1 ? space[i].r : space[i].l;
            room[j][pos[j]] = (j < 2 ? input : -input) + .81f * (.5f * sum - tap[j]);
            if (++pos[j] == lengths[j]) pos[j] = 0;
        }
        float l = mix[i].l + .44f * echo.l + .20f * (tap[0] - tap[3]);
        float r = mix[i].r + .44f * echo.r + .20f * (tap[1] - tap[2]);
        dc[0] += .002f * (l - dc[0]);
        dc[1] += .002f * (r - dc[1]);
        float fade = ramp(i / 2400.f) * ramp((musicFrames - 1 - i) / (2.1f * sampleRate));
        mix[i].l = .93f * fade * tanhf(1.45f * (l - dc[0]));
        mix[i].r = .93f * fade * tanhf(1.45f * (r - dc[1]));
    }
}

void renderMusic(void) {
    seed = 0xa17e53u;
    memset(pulses, 0, sizeof pulses);
    memset(mix, 0, sizeof mix);
    memset(space, 0, sizeof space);
    swell(sampleRate / 2, .5f, 6.5f, .073f);
    reverseBell(4 * barFrames, 69, 19, .046f);
    reverseBell(4 * barFrames, 74, 12, .030f);
    swell(8 * barFrames, 2, 1.75f, .103f);
    reverseBell(16 * barFrames, 69, 20, .051f);
    swell(16 * barFrames, .28f, 2.7f, .067f);
    swell(20 * barFrames - 2 * stepFrames, 4, .18f, .127f);
    reverseBell(20 * barFrames - 2 * stepFrames, 76, 25, .040f);
    swell(20 * barFrames, .14f, 3.3f, .121f);
    reverseBell(28 * barFrames, 62, 16, .052f);
    reverseBell(28 * barFrames, 81, 10, .026f);
    swell(28 * barFrames, 1, 3, .058f);
    for (int bar = 0; bar <= 28; ++bar) arrange(bar);
    resolve();
    for (int bar = 4; bar <= 28; ++bar) rhythm(bar);
    master();
}

void readMusic(float *stereo, unsigned first, unsigned count) {
    unsigned n = first < musicFrames ? musicFrames - first : 0;
    if (n > count) n = count;
    if (n) memcpy(stereo, mix + first, n * sizeof(Stereo));
    if (n < count) memset(stereo + 2 * n, 0, (count - n) * sizeof(Stereo));
}
