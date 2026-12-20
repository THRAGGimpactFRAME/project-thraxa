# Project THRAXA

A 5v5v5 competitive heist mode for GTA VI, built on the VISE Luau runtime (Vodka launcher).

**Guards** defend La Cascara Motel and its loot. **Raiders** break in, bag the loot and escape. **Police** are dispatched to fight both teams. The match is 6 rounds, and Guards and Raiders swap roles every round. Police never swap.

> Status: offline prototype. You play one slot and bots fill the rest. Multiplayer (SixM) is the long-term target.

## Features (prototype)
- 6-round matches with role swaps and a running money total per team
- 100k loot pot per round in 10k bags, 2 bags per raider, spread across random loot spots
- Police dispatch 1 minute after the first real hit: 3 cars with sirens
- Zones: raiders locked in the base until all guards are dead; police locked in the 1 km zone once they enter
- Escape by the roof helicopter or by getting 1 km away on the street
- Police confiscate 25% of what's left if raiders escape past them or they wipe both teams
- No friendly fire; the area is cleared of world peds and vehicles each round
- HUD and map markers

Full rules: [DESIGN.md](DESIGN.md)

## Install
1. Install VISE into your Vodka release folder.
2. Copy `scripts/project_thraxa.luau` into `release\scripts\`.
3. Start the game. VISE hot-reloads scripts.

To remove it, delete the file. Nothing in the game files is modified.

## Controls
| Key | Action |
|---|---|
| 6 | Start / restart a match |
| 7 | Force end the current round |
| 8 | Toggle the HUD |
| 9 | Mark a spot (spawns / loot) |
| 0 | Switch role |
| - | Clear marks |
| = | Flag a vehicle |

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
- **Cash pots:** is the 100k pot, in 10k bags at 2 per raider, rewarding? Is the police's 25% confiscation balanced?
- **Escape zones:** are the roof heli and the 1 km street escape too easy or too hard?

## Author
THRAGG (GitHub: [THRAGGimpactFRAME](https://github.com/THRAGGimpactFRAME), Fluxer: THRAGG). This is the repository for Project THRAXA (formerly "Sierra Heist") referenced in the GTA VI Modding Fluxer ticket THRAGG#5907.

## License
Open source under the [MIT License](LICENSE), and it will stay open source.
