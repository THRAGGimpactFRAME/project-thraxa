# Project THRAXA

A 5v5v5 competitive heist mode for GTA VI, built on the VISE Luau runtime (Vodka launcher).

**Guards** defend La Cascara Motel and its loot. **Raiders** break in, bag the loot and escape. **Police** are dispatched to fight both teams. The match is 6 rounds, and Guards and Raiders swap roles every round. Police never swap.

> Status: offline prototype. You play one slot and bots fill the rest. Multiplayer (SixM) is the long-term target.

## Features (prototype)
- 6-round matches with role swaps and a running money total per team
- 100k pot per round in drug packages (weed and pills, $5k each) on one of the marked loot spots, picked at random each round; the base's own game loot is removed
- Packages ($5k each, the game's own loot value) are taken through the game's own interaction prompt into the game's bag. A bag holds $20k; each raider carries up to 2 bags, and the team may start 5 bags per round. A dead raider drops their bags for teammates to pick up
- Every guard and raider spawns on their own marked spot (5 per team)
- 30-second setup phase each round: guards fortify inside the building, raiders wait outside
- Police dispatch 1 minute after the first real hit: 3 cars with sirens
- Zones: guards stay inside the building; each raider is locked in from the moment they enter, until all guards are dead; police locked in the 1 km zone once they enter. Anyone who crosses the building line is put back where they stood 1 second earlier
- Bots are armed (guards and raiders: SMG + pistol, police: carbine + pistol) and fight each other and you
- The roof is closed to everyone until all guards are dead, then only raiders may go up
- 3 raider getaway cars, one at each marked car spot, every round, standing level on their wheels; they can't be damaged while empty (the heli, getaway and police cars are made once and reused every round)
- Escape by the roof helicopter or by getting 1 km away on the street
- Police confiscate 25% of what's left if raiders escape past them or they wipe both teams
- No friendly fire, and teammate bots never turn on you; the area is cleared of world peds and vehicles each round
- HUD and map markers with a letter and colour per kind: G guards, R raiders, P police, $ loot, B dropped bags, C cars, H heli

Full rules: [DESIGN.md](DESIGN.md)

## Install
1. Install VISE into your Vodka release folder.
2. Copy `scripts/project_thraxa.luau` into `release\scripts\`, and `scripts/lib/thraxa_objects.luau` into `release\scripts\lib\`.
3. Start the game. VISE hot-reloads scripts.

To remove it, delete the file. Nothing in the game files is modified.

## Controls
| Key | Action |
|---|---|
| 6 | Start / restart a match |
| 7 | Tap: end the current round. Hold 2 s: end the match |
| 8 | Toggle the HUD |
| 9 | Mark a spot (spawns, loot, up to 3 car spots). Building: aim at a corner and press 9 |
| 0 | Switch role |
| Y (hold) + shoot | Building: the spot you shoot is the next corner (one per trigger pull) |
| - | Tap: take back the last mark. Hold 2 s: clear all marks of this role |
| = | Flag a vehicle |

**Marking the building:** pick "building" with 0. Corners join in order, A→B→C→…→back to A, drawn as lines in the world and as dots on the map. Add a corner by holding Y and shooting it (the crosshair spot is the corner; one per trigger pull; no wanted level), by aiming at it and pressing 9, or by putting a waypoint on the map: each waypoint becomes the next corner and is cleared for the next one.

## Contributing
Help is welcome, especially:
- Luau/VISE scripters who know **verified** native signatures (guessed ones can crash the game)
- Multiplayer devs familiar with SixM
- Loadouts and perks (spike traps, flashbangs, C4 on safes, demo packs)
- Playtesters

Open an issue or a pull request.

## Balance testing (needs real players)
The current values were tuned with bots only. Each of these needs testing with real players to make sure no team has an unfair edge:
- **Police dispatch timer:** is 1 minute after the first hit too fast or too slow?
- **Equipment:** are the loadouts and perks fair between Guards, Raiders and Police?
- **Spawns:** does any team get a positional advantage at round start?
- **Zone lockdowns:** are the base lock for raiders and the 1 km lock for police too strict or too loose?
- **Round time:** is 10 minutes the right length?
- **Cash pots:** is the 100k pot, in $5k packages with $20k bags (up to 2 per raider, 5 per round), rewarding? Is the police's 25% confiscation balanced?
- **Escape zones:** are the roof heli and the 1 km street escape too easy or too hard?

## Author
THRAGG (GitHub: [THRAGGimpactFRAME](https://github.com/THRAGGimpactFRAME), Fluxer: THRAGG).

## Credits
The bots' combat settings use numbers from [Kerosene](https://github.com/ACDevkit/Kerosene) (MIT). Native signatures come from [VISE](https://github.com/letilav0/VISE) (MIT).

## License
Open source under the [MIT License](LICENSE), and it will stay open source.
