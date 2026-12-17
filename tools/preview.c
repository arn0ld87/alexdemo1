#include "music.h"
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static int16_t pcm[2 * musicFrames];

static int writeWave(const char *path) {
    // Both the header fields and the PCM samples are little endian on Apple Silicon.
    const struct {
        char riff[4];
        uint32_t size;
        char waveFmt[8];
        uint32_t fmtSize;
        uint16_t format, channels;
        uint32_t rate, byteRate;
        uint16_t alignment, bits;
        char data[4];
        uint32_t dataSize;
    } header = {
        {'R','I','F','F'}, 36 + sizeof pcm, {'W','A','V','E','f','m','t',' '},
        16, 1, 2, sampleRate, 4 * sampleRate, 4, 16, {'d','a','t','a'}, sizeof pcm
    };
    _Static_assert(sizeof header == 44, "Unexpected WAV header layout");
    FILE *f = fopen(path, "wb");
    if (!f) return 0;
    int ok = fwrite(&header, sizeof header, 1, f) && fwrite(pcm, sizeof pcm, 1, f);
    return fclose(f) == 0 && ok;
}

int main(int argc, char **argv) {
    if (argc != 2) {
        fprintf(stderr, "Usage: %s output.wav\n", argv[0]);
        return 2;
    }
    clock_t start = clock();
    renderMusic();
    double seconds = (double)(clock() - start) / CLOCKS_PER_SEC;

    // Exercise the same reads as Core Audio, including a partial and a fully silent block.
    const unsigned blocks[] = { 17, 512, 127, 1024, 257 };
    float buffer[2 * 1024], peak = 0;
    for (unsigned first = 0, k = 0; first < musicFrames + 1024; ++k) {
        unsigned count = blocks[k % (sizeof blocks / sizeof *blocks)];
        if (first + count == musicFrames) --count; // force a read across the end
        for (unsigned i = 0; i < 2 * count; ++i) buffer[i] = NAN;
        readMusic(buffer, first, count);
        if (first < musicFrames && first + count > musicFrames) {
            float tail[2 * 1024];
            readMusic(tail, first, musicFrames - first);
            if (memcmp(tail, buffer, 2 * (musicFrames - first) * sizeof(float))) {
                fputs("Inconsistent final audio block\n", stderr);
                return 1;
            }
        }
        for (unsigned i = 0; i < 2 * count; ++i) {
            unsigned index = 2 * first + i;
            float x = buffer[i];
            if (!isfinite(x) || fabsf(x) >= 1 || (index >= 2 * musicFrames && x != 0)) {
                fprintf(stderr, "Invalid sample at frame %u: %g\n", index / 2, x);
                return 1;
            }
            if (index < 2 * musicFrames) {
                peak = fmaxf(peak, fabsf(x));
                pcm[index] = (int16_t)lrintf(x * 32767);
            }
        }
        first += count;
    }
    if (peak < 1.f / 32767) {
        fputs("Silent mix\n", stderr);
        return 1;
    }
    if (!writeWave(argv[1])) {
        perror(argv[1]);
        return 1;
    }
    printf("%s: %.3f s, peak %.2f dBFS, synthesis %.3f CPU s\n",
           argv[1], (double)musicFrames / sampleRate, 20 * log10(peak), seconds);
    return 0;
}
