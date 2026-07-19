# BIG EARS from THE DEEP
A small Nuclear Submarine Simulation game in Odin

## Description
A modern nuclear‑submarine (SSN) hunting game built for **headphones**. You
command a silent submarine against an enemy surface action group, diesel
submarines, ASW helicopters, and patrol aircraft. The ocean is dark and your
screens are limited — **sound is your primary sensor**. Screw cavitation,
whale song, rotor thumps, active sonar pings, torpedo hisses and missile
whooshes are all synthesised in real time and panned by bearing, so a contact
that is loud and centred is close and ahead. <br>
<br>
Play it with headphones. Listen first, shoot second.

## Screen shoot

![./images/big_ears_from_the_deep.png](./images/big_ears_from_the_deep.png)

## Features

- **Real‑time procedural audio** (no samples): sea bed, screw cavitation,
  whale song, helicopter rotor thump, active pings + echoes, explosions,
  incoming‑missile whoosh, and a threat warning tone — all synthesised with
  Odin `vendor:miniaudio` and panned by relative bearing for true directional
  hearing.
- **Plausible engagement ranges** (see `src/config.odin`): torpedo ~25 km,
  air‑to‑ship missile ~60 km, air‑to‑air missile ~90 km, sonobuoy ~10 km,
  ship cavitation detectable to ~25 km passively, active sonar ~30 km.
- **Multiple entity classes**: surface warships, merchant/cargo ships,
  enemy submarines, ASW helicopters, friendly maritime patrol aircraft,
  whales, sonar buoys, torpedoes, air‑to‑air and air‑to‑ship missiles,
  and player‑deployed noisemaker decoys.
- **Interactive sound tutorial** on first launch: explains the sensors and plays each signature sound (cavitation, whale, helo, ping, torpedo, explosion, missile, warning) so you learn to recognise them by ear.
- **Crisp Linux UI font** (Noto Sans / DejaVu) rendered larger via raylib `DrawTextEx`, in a normal resizable desktop window.
- **Layered sensors** (passive/active/ESM/visual) and deployable sonobuoys.
- **Directional sonar ear** — press **Q/E** to rotate a 3‑line sonar cone around your boat; contacts inside the cone are heard much better (louder, more centred), and even more so with the **towed hydrophone array** (H) streamed. Every contact shows a **bearing, distance, course, speed and depth** in the colour‑coded right‑hand target panel (red=threat, orange=enemy, blue=friendly).
  (exact range, but reveals you), ESM (radar detection), visual (short
  range, surfaced only), and deployable sonobuoys that extend your hearing.
- **Enemy AI**: surface groups and subs hunt the player, helicopters and
  MPAs launch torpedoes / anti‑ship / anti‑air missiles, and threats are
  assessed into a warning tone.
- **Headphone‑first HUD**: ocean map, a directional sonar PPI scope, contact
  table, message log, and a threat banner.

## Requirements

- The **Odin** compiler (developed and tested with `~/odin/Odin/odin`).
- `vendor:raylib` and `vendor:miniaudio` (both shipped with this Odin
  distribution) plus a system `libraylib`.
- A **display** (the game opens a raylib window) and an **audio device**
  (the game degrades gracefully to "silent" if none is found).
- **Headphones** — the game is designed around binaural directional audio.


## Build and Run

```bash
make clean      # remove the previous binary
make            # compile -> ./submarine_game  (needs -custom-attribute:contextless)
make run        # build and launch
```

or directly:

```bash
~/odin/Odin/odin build src -custom-attribute:contextless -out:submarine_game
./submarine_game
```

### Headless self test

A display is not required to validate the simulation logic:

```bash
SUB_HEADLESS=1 ./submarine_game
```

This runs the full simulation (sensors, AI, weapons, scoring, win/lose state
machine) for five minutes of game time with an auto‑engaging player and prints
periodic diagnostics and a final summary. It is useful for confirming there
are no runtime crashes without a window or audio device.

---

## Controls

Full reference in [`controls.txt`](controls.txt); tactics in
[`strategy_to_play.txt`](strategy_to_play.txt).

| Key | Action |
|-----|--------|
| `W` / `S` | tap to raise / lower ordered speed (holds; `S` = reverse) |
| `A` / `D` | rudder left / right (turns even at low speed) |
| `Q` / `E` | rotate the **directional sonar ear** (a 3‑line cone) — focus hearing on one bearing; louder and more centred there, even more with the towed array |
| `H` | extend / collect the towed hydrophone array — when streamed it shows as a yellow line with dots behind the boat, is far more sensitive than the bow sonar, and caps top speed at half |
| `R` / `F` | tap to rise / deepen (set & hold) |
| `Z` / `C` / `X` | periscope depth / crash dive / surface |
| `P` | active sonar ping (reveals range, reveals you) |
| `SPACE` | fire the **selected** weapon (torpedo / Tomahawk / SAM / buoy / decoy) |
| `B` | deploy sonobuoy (extends passive sonar) |
| `N` | deploy noisemaker decoy (astern) |
| `TAB` / LEFT‑CLICK | cycle / pick target contact (map, scope or list) |
| `1`…`5` | select weapon: 1 torpedo, 2 sonobuoy, 3 decoy, 4 **Tomahawk** (sub→ship), 5 **SAM** (sub→air) |
| `T` | cycle time compression (1/2/4/8×) |
| Arrows / mouse‑drag | pan map (drag empty water; click a contact selects it) |
| Mouse wheel / `[` / `]` | zoom |
| `G` | recenter on your submarine |
| `F1` | toggle help |
| `F10` | exit the program |
| `ESC` | close help / skip tutorial (never pauses or ends the game) |

## Project Layout

```
submarine_game_2/
├── Makefile
├── README.md
├── controls.txt          # key reference
├── strategy_to_play.txt  # tactics
└── src/
    ├── config.odin       # ranges, speeds, acoustic and combat constants
    ├── mathx.odin        # Vec2 math, bearings, helpers
    ├── audio.odin        # procedural synthesis + miniaudio mix callback
    ├── world.odin        # entities, contacts, tracks, scenario setup
    ├── sensors.odin      # passive/active/ESM/visual sensing + tracking
    ├── sim.odin          # player control, enemy AI, weapons, scoring
    ├── render.odin       # raylib rendering (map, scope, HUD)
    ├── input.odin        # key bindings
    └── main.odin         # loop and headless test mode
```

## Design Notes

- **Audio as the primary sensor.** The mix callback is a `proc "c"` miniaudio
  routine; all synthesis is inlined there using only `core:math` calls (helper
  procs cannot be invoked from a C calling convention callback in this Odin
  version). Voices are panned by bearing so headphones give true direction.
- **Realistic stealth.** Speed produces cavitation that raises your detected
  source level; depth trades your own hearing (deep = quiet but deaf) against
  concealment. Active sonar trades silence for certainty.
- **Plausible scales.** Distances are in metres, speeds in m/s (converted to
  knots for display), and detection uses a transmission loss model so
  engagement ranges match modern naval intuition.

In the deep, the silent boat lives. Make them hear you last.

## License
MIT Open Source

## Have fun
Best regards, <br>
Joao Carvalho
