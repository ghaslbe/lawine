# LAWINE

**Arcade snowboarding, native on the Mac.** Swift and Metal, no game engine. Terrain, trees, riders and effects are all generated in code; only the title picture is an image file. [Deutsch weiter unten](#deutsch)

How it was made: [blog post (in German)](https://www.guentherhaslbeck.de/snowboard-spiel-fuer-den-mac-mit-claude-code-gebaut/)

![LAWINE](docs/title.jpg)

![Gameplay](docs/gameplay.webp)

| | |
|---|---|
| ![Giant Grove](docs/giant-grove.jpg) | ![Giant Grove at night](docs/giant-grove-night.jpg) |
| ![Exit to the next stage](docs/race-exit.jpg) | ![Snowfall in a long race](docs/race-snow.jpg) |
| ![Boundless](docs/boundless.jpg) | ![Pine Rush](docs/pine-rush.jpg) |
| ![Menu](docs/menu.jpg) | ![Fire Gorge](docs/fire-gorge.jpg) |
| ![Neon Park](docs/neon-park.jpg) | ![Lava cave](docs/lava-cave.jpg) |
| ![Powder Dream](docs/powder-dream.jpg) | ![Twin Serpent](docs/twin-serpent.jpg) |
| ![Waterfall and bridge](docs/waterfall.jpg) | ![Ice cave](docs/ice-cave.jpg) |
| ![Avalanche Run](docs/avalanche-run.jpg) | ![Ghost Works](docs/ghost-works.jpg) |
| ![Frozen Sea](docs/frozen-sea.jpg) | ![Storm Ridge](docs/storm-ridge.jpg) |
| ![Blossom Valley](docs/blossom-valley.jpg) | ![Sugar Mountain](docs/sugar-mountain.jpg) |
| ![Mountain hotel](docs/hotel.jpg) | ![Castle](docs/castle.jpg) |
| ![Rider](docs/rider.jpg) | ![Mountain hut](docs/hut.jpg) |

## Features

- Fifteen tracks (2.7 to 5.6 km) with real bends and hairpins up to 180 degrees, kickers, cliffs, rails, thick pipes, shortcuts and blue ice that makes you faster
- Three long races that link three tracks each with a single clock: arrow walls lead you off before the finish and straight onto the next track, from an icy summit down into the forest, with stretches of fog and snowfall
- Giant Grove: a wide open mountain that winds down through fourteen big bends and hairpins, with S-bends to cut across, tall ramps, torches and floodlights at night, broad hills, banked curves, lips shaped from snow, fallen logs to slide and huge trees
- Rails to ride onto or jump on; from the side they deflect you like a guardrail, or you crash if you hit them fast and square on
- Animated arrow walls along the edge that show the way and can be slid; ride off the piste between them, all the way to the edge of the world, which steers you onward
- Open slopes: leave the track before a hairpin and drop down to the part below
- A volcano with lava streams and lava caves, deep powder that keeps your tracks, rivers with waterfalls and bridges, viaducts, a neon city
- An avalanche that chases you down the slope, a haunted mine with rolling carts, ice floes with a shipwreck and a whale, a thunderstorm with gusts and lightning, a cherry blossom valley where the snow melts, and a candy mountain with bouncy jelly
- Mountain hotels, castles, a temple palace and glowing skyscrapers, snow-covered firs that sway in the wind, and cheering fans along the track
- Fireworks beside some of the tracks and at many finish lines
- Glowing ice caves you can ride through, or over the roof
- Track map with all four riders
- Controller support with rumble
- An announcer calls out your tricks when you land them, riders cheer and scream, eleven songs
- Thirteen lighting moods, from alpine morning to polar night with northern lights
- Spins, flips, grabs, grinds, combos and uber tricks. Six uber tricks spell L-A-W-I-N-E and unlock endless boost
- Three AI opponents
- An arrow points the way back when you stray far from the piste; pause menu with resume, restart and main menu
- Demo mode from the menu or after 15 seconds without input, including the keys being pressed
- English and German

## Download

Get `Lawine.zip` from the [latest release](https://github.com/ghaslbe/lawine/releases/latest), unzip it and open `Lawine.app`. Requires an Apple Silicon Mac with macOS 13 or later.

The app is not notarized by Apple, so macOS blocks it the first time. Open System Settings > Privacy & Security and choose "Open Anyway".

## Build and run

Requires macOS 13 or later and Xcode (Swift 5.9+). Developed and tested on an Apple Silicon Mac.

```bash
git clone https://github.com/ghaslbe/lawine.git
cd lawine
./build.sh
open Lawine.app
```

## Controls

| Key | Action |
|---|---|
| Arrows / WASD | Steer, tuck, brake; spins and flips in the air. In the menu: track and light |
| Space | Hold to charge, release to jump. Steer while holding to pre-wind a spin |
| Shift | Boost |
| J K L I | Four grabs, two keys together for six more; with Shift and a full bar: uber tricks |
| R / Esc or P / M / N | Back on track, pause menu, music on/off, next song |
| X | Shuffle on/off: a different song for every ride, including your own |
| F / H | In the menu: start the demo, open the project page in the browser |
| V | Announcer and rider voices on/off |
| C | Hold to look back |
| T / G | In the menu: choose music, switch language |

Holding a grab longer, a grab you have not used in this race, and several grabs in one jump all earn extra points.

**Controller** (for example a PS4 controller, paired over Bluetooth in System Settings): left stick to steer, spin and flip, Cross to jump, L1 R1 L2 R2 for grabs (two together for more), Square to boost and, with a grab, uber tricks, Triangle to reset (in the menu: demo), right stick pressed or pulled down to look back, Options to pause. Tested with a DualShock 4.

Nintendo Switch controllers (Pro Controller or a pair of Joy-Cons) use the same positions: B to jump, Y to boost, X to reset, L R ZL ZR for grabs, + to pause. A single Joy-Con held sideways works with its stick, the four buttons and SL SR. Not yet tested with a real Switch controller.

**Your own music:** put audio files into a folder named `mp3` next to `Lawine.app` and pick them in the menu with T, or let shuffle (X) mix them in.

## Development

| File | Content |
|---|---|
| `Course` | Tracks and terrain |
| `Path` | Bends the world along the track |
| `Rider` | Physics, tricks, autopilot |
| `Scene`, `Buildings`, `Landmarks`, `Worlds`, `Flow` | World, props, buildings, lighting moods, themed worlds |
| `Grand`, `Party` | Large buildings, trees and fans; fireworks and cheering |
| `Hazards` | Avalanche, lightning, carts, whale, ghosts |
| `Figure`, `Loft` | Rider meshes and animation |
| `Renderer`, `Shaders` | Metal rendering |
| `Tour` | Long races: stages, weather, exits |
| `Game`, `HUD`, `Audio`, `Language` | Game flow, interface, sound, texts |

### Rider details

Each rider wears a different emblem on the back of their jacket. Look for mountain peaks on the player, a lightning bolt on Flint, a star on Ronja and a fir tree on Bruno. The same marks appear on the board tips and underneath the boards during jumps.

[`Figure.swift`](Sources/Lawine/Figure.swift) pairs each outfit with an `Emblem` and models the goggle buckles and curved mouth. [`Loft.swift`](Sources/Lawine/Loft.swift) passes the emblem and fabric type to [`Shaders.swift`](Sources/Lawine/Shaders.swift), where `riderMark()` draws the shapes in surface coordinates so they follow the fabric through turns and tricks.

### Buildings along the piste

[`Course.placeSites()`](Sources/Lawine/Course.swift) uses the track theme and seed to choose building types and positions. [`World.buildings()`](Sources/Lawine/Buildings.swift) builds the scenery once when the track loads. Its `Kit` works in local coordinates with the ground at `y = 0` and positive `z` facing the piste.

| Function in `Buildings.swift` | Details to look for |
|---|---|
| `tower()` | Snowy balconies with neon rails alternate between the two sides. |
| `temple()` | Glowing stair edges lead up to gold capitals and a band of diamonds under the roof. |
| `igloo()` | Icicles hang from an arch of ice blocks beside a capped lantern. |
| `station()` | Yellow handrails flank the steps to the airlock. |
| `keep()` | Stone brackets support the battlements above an arched wooden gate. |
| `chapel()` | Three illuminated clock faces show 10:10 above a stone portal. |
| `viaduct()` | A row of lanterns marks the piers above the curved stone arches. |

`Kit.arch()` places individual blocks around a semicircle. The igloo uses it directly, while the keep and chapel share `Kit.portal()`, which adds double doors and iron hinges. Mountain huts are built separately in [`Scene.swift`](Sources/Lawine/Scene.swift).

### Cable cars and parked vehicles

These models are part of the static scenery. In [`Scene.swift`](Sources/Lawine/Scene.swift), `lift()` places the pylons and cables. Each `gondola()` hangs upright and faces along its cable span, with a forked hanger, snow on the roof and skis in exterior racks. Look for red lights above the pulley assemblies.

The first `groomer()` sits on the left about 118 metres from the start. Its hydraulic arms connect the plough to the chassis. From uphill you can see the rear lights, engine grille and toothed tiller. On Twin Serpent, [`viaduct()`](Sources/Lawine/Buildings.swift) builds the train with a raised cab, brass steam dome, couplers and lit carriage doors.

### Tests

Run with `Lawine.app/Contents/MacOS/Lawine`:

- `--shots /tmp --track 0 --at 2 --closeup 0` renders four views of the player. Use `--closeup 1`, `2` or `3` for the other riders.
- `--selftest --track 0-17`: the autopilot rides a full race (15 to 17 are the long races)
- `--tourtest --track 15-17`: exits, stage changes and restarts in the long races
- `--jittertest --track 0-17`: finds sudden jumps of camera and rider
- `--linktest`: the project link in the menu
- `--shuffletest`: shuffle order and demo from the menu
- `--solidtest`: no rail crosses a kicker, kickers are solid from every side
- `--cavetest`: rides through and over every ice cave
- `--railtest`: every rail and arrow wall can be ridden and jumped on, never mounted or crossed from the side
- `--edgetest`: riding far off the piste leads along the edge of the world without a reset
- `--bendtest`: distance between track sections, seams between slopes, riding across hairpins
- `--hazardtest`: avalanche, carts, gaps between floes, jelly, thunderstorm, whale
- `--rumbletest`: controller rumble
- `--grabtest`: grab keys, controller mapping and points
- `--grabsheet <folder>`: renders every grab
- `--icetest`: speed gained on each ice patch
- `--shots <folder> --track 0-17 --mood 0-12 --at 5,12`: renders images

## License

The source code is public under the [PolyForm Noncommercial License 1.0.0](LICENSE): use, change and share it for any noncommercial purpose. Commercial use needs permission. The generated media are subject to the terms of the models that made them:

Music and sound effects were generated with Stable Audio 3; see the [Stability AI license](https://stability.ai/license) for the model's terms.

The announcer is an AI-generated voice (Qwen3-TTS). The title picture was generated with FLUX.3 Klein, whose community license limits commercial use.

Inspired by the arcade snowboarding games of the early 2000s. This is an independent hobby project, not affiliated with any publisher, and contains no assets from other games. Written together with [Claude Code](https://claude.com/claude-code).

## Deutsch

**Snowboard-Arcade, nativ für den Mac.** Swift und Metal, ohne Spiel-Engine. Gelände, Bäume, Fahrer und Effekte entstehen komplett im Code, nur das Titelbild ist eine Bilddatei.

Wie das Spiel entstanden ist: [Blogbeitrag](https://www.guentherhaslbeck.de/snowboard-spiel-fuer-den-mac-mit-claude-code-gebaut/)

Fünfzehn Strecken mit echten Kurven und 180°-Kehren, offene Hänge zum Abkürzen, ein Vulkan mit Lavahöhlen, Tiefschnee mit bleibenden Spuren, Flüsse mit Wasserfall und Brücke, Eishöhlen, eine Neonstadt, dreizehn Lichtstimmungen und elf Lieder. Dazu eine Lawine, die dich den Hang hinunterjagt, eine Geistermine mit fahrenden Loren, Eisschollen mit Schiffswrack und Wal, ein Gewitter mit Böen und Blitzen, ein Kirschblütental, in dem der Schnee schmilzt, und ein Zuckerberg mit federndem Wackelpudding. Am Rand stehen Berghotels, Burgen und jubelnde Zuschauer, auf manchen Strecken gibt es Feuerwerk.

**Fahrer.** Auf deiner Jacke trägst du zwei Berggipfel. Flint erkennst du am Blitz, Ronja am Stern und Bruno an der Tanne. Diese Zeichen findest du auch an den Boardenden und bei Sprüngen auf der Unterseite. In der Nahansicht siehst du die Schnallen am Brillenband, gerötete Wangen, Kontrastnähte und doppelte Streifen an den Ärmelbündchen.

**Gebäude am Pistenrand.** Im Neonpark leuchten die Geländer der verschneiten Balkone. Am Feuertempel führen glühende Treppenränder zu goldenen Säulenkapitellen. Auf dem Gletscher hängen Eiszapfen über den Iglueingängen, und gelbe Handläufe führen zur Schleuse der Forschungsstation. Die Wehrtürme tragen Schnee auf den Zinnen. Die Kapellenuhr zeigt auf drei Seiten zehn nach zehn. An den Viadukten markieren Laternen die Pfeiler über den Steinbögen.

[`Course.swift`](Sources/Lawine/Course.swift) legt die Standorte fest. [`Buildings.swift`](Sources/Lawine/Buildings.swift) setzt die Bauwerke beim Laden der Strecke aus einfachen 3D-Formen zusammen. So entsteht aus demselben Rundbogen je nach Material ein Iglueingang oder ein Steinportal mit hölzerner Doppeltür.

**Seilbahn und Fahrzeuge.** Die Gondeln richten sich entlang der Seile aus. Außen stecken bunte Ski in Halterungen, auf den Masten leuchten rote Positionslichter. Etwa 118 Meter nach dem Start steht links die erste Pistenraupe. Von oben sieht man die Rückleuchten und die Zähne der Heckfräse, von der Seite die Hydraulikarme des Räumschilds. Auf der Doppelschlange steht ein Zug mit erhöhtem Führerstand und Messingdom auf dem Viadukt. Die Fahrzeuge und Gondeln gehören zur unbeweglichen Kulisse.

Auf Rails kommst du gerade über den Anfang oder mit einem Sprung; von der Seite lenken sie dich ab, schnell und quer dagegen stürzt du. Leuchtende Pfeilwände am Rand zeigen den Weg, und auch auf ihnen kannst du sliden. Dazwischen geht es neben die Piste, bis zum Rand der Welt, der dich wieder in Fahrtrichtung lenkt.

Drei lange Rennen verbinden je drei Strecken mit einer einzigen Uhr: Vor dem Ziel leiten Pfeilwände auf eine Ausfahrt und weiter auf die nächste Strecke, vom vereisten Gipfel bis in den Wald, mit Abschnitten voller Nebel oder Schneefall.

Der „Riesenwald“: ein weiter, offener Berg, der sich in vierzehn großen Kurven und Kehren nach unten windet, mit S-Kurven zum Abkürzen, hohen Rampen, Fackeln und Flutlicht bei Nacht, breiten Hügeln, überhöhten Kurven, Schanzen aus Schnee, Baumstämmen zum Sliden und Riesenbäumen.

Fertige App: `Lawine.zip` aus dem [neuesten Release](https://github.com/ghaslbe/lawine/releases/latest) laden und entpacken (Apple-Silicon-Mac, macOS 13 oder neuer). Sie ist nicht von Apple beglaubigt, deshalb beim ersten Start unter Systemeinstellungen > Datenschutz & Sicherheit auf „Dennoch öffnen“ klicken.

Selbst bauen und starten: `./build.sh`, danach `open Lawine.app` (macOS 13 oder neuer, Xcode).

| Taste | Aktion |
|---|---|
| Pfeile / WASD | Lenken, Hocke, Bremsen; in der Luft Spins und Flips. Im Menü: Strecke und Licht |
| Leertaste | Halten zum Aufladen, loslassen zum Springen. Dabei lenken spannt die Drehung vor |
| Shift | Boost |
| J K L I | Vier Grabs, zwei Tasten zusammen ergeben sechs weitere; mit Shift und voller Leiste Über-Tricks |
| R / Esc oder P / M / N | Zurück auf die Piste, Pausenmenü, Musik an/aus, nächstes Lied |
| X | Zufallsmusik an/aus: bei jeder Fahrt ein anderes Lied, auch eigene |
| F / H | Im Menü: Vorführung starten, Projektseite im Browser öffnen |
| V | Ansager und Rufe der Fahrer an/aus |
| C | Halten: Blick zurück |
| T / G | Im Menü: Musik wählen, Sprache wechseln |

PS4-Controller (Bluetooth): Stick lenkt, Kreuz springt, L1 R1 L2 R2 greifen, Quadrat boostet und löst mit einem Grab Über-Tricks aus, Dreieck setzt zurück (im Menü: Vorführung), rechter Stick gedrückt oder nach unten schaut zurück, Options macht Pause. Getestet mit einem DualShock 4.

Switch-Controller (Pro Controller oder Joy-Con-Paar): B springt, Y boostet, X setzt zurück, L R ZL ZR greifen, + macht Pause. Ein einzelner Joy-Con quer gehalten geht mit Stick, den vier Knöpfen und SL SR. Noch nicht mit einem echten Switch-Controller getestet.

Eigene Musik: Dateien in einen Ordner `mp3` neben `Lawine.app` legen und im Menü mit T auswählen oder mit X zufällig untermischen lassen.

Der Code steht unter der [PolyForm Noncommercial License 1.0.0](LICENSE): private und andere nicht kommerzielle Nutzung, Änderung und Weitergabe sind erlaubt, kommerzielle Nutzung nur mit Genehmigung. Für Musik, Geräusche, Stimme und Titelbild gelten die Bedingungen der KI-Modelle, mit denen sie erzeugt wurden (siehe [License](#license)).
