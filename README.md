# AlexDemo 64k · From Noise to Order

**Stand nach Stufe 3** · Eine Minute Musik und Echtzeitgrafik für Apple Silicon.
Aus einem unruhigen Partikelstrom entstehen ein Knoten, eine rotierende Kugel
und sieben Schleifen. Im Schlussakkord bilden dieselben Partikel „Alex“.
64 KiB sind der Zielwert. Der aktuelle Build darf darüber liegen.

## Bauen und starten

Im Projektordner mit dem in [ENVIRONMENT.md](ENVIRONMENT.md) beschriebenen Xcode
ausführen. Der Build benötigt keine Downloads.

```sh
/usr/bin/make clean
/usr/bin/make
./alexdemo-64k
```

Das randlose Fenster füllt den Hauptbildschirm. **Escape** beendet die Demo
jederzeit. Nach 60 Sekunden schließt sie sich automatisch.

Für eine Hörprobe ohne Vollbild erzeugt `/usr/bin/make preview` die Datei
`/tmp/alexdemo/alexdemo-64k.wav` in Stereo mit 48 kHz und 16 Bit. Dieser
optionale Export verwendet denselben Synthesizer wie die Demo. Die Demo
selbst braucht nur die ausführbare Datei.

## Quellcode

In VS Code den Projektordner öffnen. Nach Änderungen baut `make` das
arm64-Mach-O neu, signiert es ad hoc und prüft die Signatur.

| Datei | Aufgabe |
| --- | --- |
| [src/main.m](src/main.m) | Objective-C für das AppKit-Fenster, den Core-Audio-Callback und den zeitlichen Abgleich von Ton und Bild |
| [src/music.c](src/music.c) | C für die Synthese von 32 Takten bei 128 BPM, Stereodelay, Hall und Steuersignale für die Grafik |
| [src/scene.m](src/scene.m) | Objective-C für die Metal-Pipeline und die Leuchteffekte |
| [src/scene.metal](src/scene.metal) | Metal Shading Language für 196.608 Partikel, Licht, Kameraprojektion und die Buchstabenbahnen |

Beim Start entsteht die gesamte Musik im Arbeitsspeicher. Die Grafik reagiert
auf die Einsätze von Kick, Snare, gezupften Tönen und Melodie. Der Compiler
bettet den Shader mit C23 `#embed` ein. Die Demo liest keine Medien, Schriften
oder Shader vom Datenträger.

## Herkunft und Lizenz

Prompt und Aufgabenidee stammen von
[TheMorpheus407](https://github.com/TheMorpheus407) (Cedric Mössner, The Morpheus)
aus dem Projekt
[morphdemo-benchmark](https://github.com/TheMorpheus407/morphdemo-benchmark).
[Spec.md](Spec.md) ist eine für macOS und eine einzelne 64k-Demo angepasste
Fassung der dortigen Spezifikation.

AlexDemo steht unter der [MIT-Lizenz](LICENSE). Für die übernommenen Teile aus
MorphDemo gilt deren [MIT-Lizenz](LICENSE-MorphDemo).
