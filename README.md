# AlexDemo 64k · From Noise to Order

**Stufe 1 von 4** prüft Fenster, Metal und Audioausgabe auf dem Apple-Silicon-Mac.
Der aktuelle Build enthält ein Testbild und zwei kurze Prüftöne. Musik, die
animierten Szenen und die exakte Dateigröße folgen in den nächsten Stufen.

## Bauen und starten

Im Projektordner mit dem in [ENVIRONMENT.md](ENVIRONMENT.md) beschriebenen Xcode
ausführen. Der Build benötigt keine Downloads.

```sh
/usr/bin/make clean
/usr/bin/make
./alexdemo-64k
```

Das randlose Fenster füllt den Hauptbildschirm. Der helle Strich wandert in
60 Sekunden über die Skala. Zu Beginn erklingt links ein leiser Ton mit
440 Hz, dann rechts einer mit 660 Hz. Anschließend bleibt der Ton aus.
**Escape** beendet den Test jederzeit. Nach einer Minute schließt sich das
Fenster automatisch.

## Technik

[src/main.m](src/main.m) enthält das AppKit-Fenster, einen eingebetteten
Metal-Shader und einen Audio-Unit-Callback für Stereo mit 48 kHz. Ein
Display-Link steuert die Bildausgabe, ein unabhängiger Timer das Ende.
Das Makefile baut ein natives arm64-Mach-O, signiert es ad hoc und prüft
die Signatur. Es werden keine externen Medien oder Shaderdateien benötigt.
