PROGRAM := alexdemo-64k
CC := xcrun --sdk macosx clang
CFLAGS := -arch arm64 -mmacosx-version-min=14.0 -std=c23 -Oz -Wall -Wextra
FRAMEWORKS := -framework Cocoa -framework Metal -framework QuartzCore -framework AudioToolbox
SOURCES := src/main.m src/scene.m src/music.c

.DELETE_ON_ERROR:
.PHONY: all clean preview
all: $(PROGRAM)

$(PROGRAM): $(SOURCES) src/music.h src/scene.h src/scene.metal Makefile
	$(CC) $(CFLAGS) -fobjc-arc $(SOURCES) -o $@ -Wl,-dead_strip -Wl,-x $(FRAMEWORKS)
	/usr/bin/codesign --force --sign - --timestamp=none $@
	/usr/bin/codesign -v $@

preview:
	mkdir -p /tmp/alexdemo
	$(CC) $(CFLAGS) -Isrc tools/preview.c src/music.c -o /tmp/alexdemo/preview
	/tmp/alexdemo/preview /tmp/alexdemo/alexdemo-64k.wav

clean:
	@test ! -f $(PROGRAM) || rm $(PROGRAM)
