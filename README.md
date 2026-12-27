# LAWINE

**Arcade snowboarding, native on the Mac.** Swift and Metal, no game engine. Terrain, trees, riders and effects are all generated in code. [Deutsch weiter unten](#deutsch)

![Pine Rush](docs/pine-rush.jpg)

| | |
|---|---|
| ![Menu](docs/menu.jpg) | ![Neon Park](docs/neon-park.jpg) |
| ![Glacier Drop](docs/glacier-drop.jpg) | ![Rider](docs/rider.jpg) |

## Features

- Four tracks (2.7 to 4.2 km) with kickers, cliffs, rails, shortcuts and blue ice that makes you faster
- Four lighting moods, from alpine morning to polar night with northern lights
- Spins, flips, grabs, grinds, combos and uber tricks. Six uber tricks spell L-A-W-I-N-E and unlock endless boost
- Three AI opponents
- Demo mode after 15 seconds without input, including the keys being pressed
- English and German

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
| J K L I | Grabs; with Shift and a full bar: uber tricks |
| R / P / M / N | Back on track, pause, music on/off, next song |
| T / G | In the menu: choose music, switch language |

Game controllers are supported in code but have not been tested yet.

**Your own music:** put audio files into a folder named `mp3` next to `Lawine.app` and pick them in the menu with T.

## Development

| File | Content |
|---|---|
| `Course` | Tracks and terrain |
| `Rider` | Physics, tricks, autopilot |
| `Scene` | World, props, lighting moods |
| `Figure`, `Loft` | Rider meshes and animation |
| `Renderer`, `Shaders` | Metal rendering |
| `Game`, `HUD`, `Audio`, `Language` | Game flow, interface, sound, texts |

Tests, run with `Lawine.app/Contents/MacOS/Lawine`:

- `--selftest --track 0-3`: the autopilot rides a full race
- `--solidtest`: no rail crosses a kicker, kickers are solid from every side
- `--icetest`: speed gained on each ice patch
- `--shots <folder> --track 0-3 --mood 0-3 --at 5,12`: renders images

Music and sound effects were generated with Stable Audio 3 (`tools/gen_audio.py`, `tools/prep_audio.sh`); see the [Stability AI license](https://stability.ai/license) for the model's terms.

Inspired by the arcade snowboarding games of the early 2000s. This is an independent hobby project, not affiliated with any publisher, and contains no assets from other games. Written together with [Claude Code](https://claude.com/claude-code).

## Deutsch

**Snowboard-Arcade, nativ für den Mac.** Swift und Metal, ohne Spiel-Engine. Gelände, Bäume, Fahrer und Effekte entstehen komplett im Code.

Bauen und starten: `./build.sh`, danach `open Lawine.app` (macOS 13 oder neuer, Xcode).

| Taste | Aktion |
|---|---|
| Pfeile / WASD | Lenken, Hocke, Bremsen; in der Luft Spins und Flips. Im Menü: Strecke und Licht |
| Leertaste | Halten zum Aufladen, loslassen zum Springen. Dabei lenken spannt die Drehung vor |
| Shift | Boost |
| J K L I | Grabs; mit Shift und voller Leiste Über-Tricks |
| R / P / M / N | Zurück auf die Piste, Pause, Musik an/aus, nächstes Lied |
| T / G | Im Menü: Musik wählen, Sprache wechseln |

Eigene Musik: Dateien in einen Ordner `mp3` neben `Lawine.app` legen und im Menü mit T auswählen.
