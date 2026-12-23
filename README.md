# Project THRAXA

A 5v5v5 competitive heist mode for GTA VI, built on the VISE Luau runtime (Vodka launcher).

**Guards** defend La Cascara Motel and its loot. **Raiders** break in, bag the loot and escape. **Police** are dispatched to fight both teams. The match is 6 rounds, and Guards and Raiders swap roles every round. Police never swap.

> Status: offline prototype. You play one slot and bots fill the rest. Multiplayer (SixM) is the long-term target.

## Features (prototype)
- 6-round matches with role swaps and a running money total per team
- 100k pot per round in drug packages (weed and pills) on one of the marked loot spots, picked at random each round; the base's own game loot is removed
- 12 packages fill a bag to exactly $20k (about $1,667 each, shown by the mod's own bag row over the game's). They are taken with the game's own prompt. When the first bag is full the character pulls out the game's second bag and carries it in the left hand: up to 2 bags and $40k per raider, 5 bags per round for the team. A dead raider drops their bags for teammates to pick up
- Every guard and raider spawns on their own marked spot (5 per team)
- 30-second prep each round: guards fortify inside the building, or anywhere in the marked prep zone if there is one; raiders wait outside. After it guards are locked in the building
- A see-through pink wall shows the zone line in force: the prep zone (or building) during the prep, then the building line when you are close to it. It is an overlay, so it also shows through things in front of it
- Marked road blocks (two police SUVs nose to nose, headlights on; their roof lights do not flash in this game version) and spike traps (strips across the road with a police car beside them; they burst the tyres of your car and the raiders' vans), there from the start of the round
- Up to 3 closed floor zones: areas nobody may enter, each on one floor only; the floors above and below stay open
- Police are called 1 minute after the first real hit or the first package taken (loot alarm): 3 marked police Buffalo sedans with sirens, from the marked police spot
- Zones: guards stay inside the building; each raider is locked in from the moment they enter, until all guards are dead; police locked in the 1 km zone once they enter. Anyone who crosses a line sees "Get back!" for 2 seconds, then is put back where they stood
- Bots are armed (guards and raiders: SMG + pistol, police: carbine + pistol) and fight each other and you. The game drops the damage one bot does to another, so the mod aims them and rolls each shot itself. Raiders hunt the last guards on every floor
- Knock-downs, for bots and for you: whoever loses most of their health goes down (the yellow hit marker) instead of dying. Hold F next to a teammate for 5 seconds to get them back up; a free teammate bot does the same for you. After 45 seconds, or at once when nobody of the team is left standing, they are out. One very big hit, or one in the head, can still kill
- Arrest: as police, hold F for 3 seconds on a downed guard or raider. They are out for the round and the police get $5,000
- After you die the camera follows a living teammate
- Prep: raiders pick which marked spot to start from, guards put down up to three barricades
- Build mode: set up a match anywhere on the map, step by step, and keep several setups
- Report after every round (money, kills, bags, best player, who won and why) and records per setup
- Its own menu (Ctrl+2) to make a custom match: your side, police on (5v5v5) or off (5v5, guards against raiders only), rounds, round time, police delay, pot, practice without enemies or with bots that don't shoot, time of day, weather, guns per side, and switches for most features. The VISE menu (Insert) shows the same
- Hotkeys of one key or two keys together, changed in that menu
- Special gear for bots: 2 guards get a demo pack (molotov, grenade, C4) and 1 officer a flashbang
- The roof is closed to everyone until all guards are dead, then only raiders may go up
- 3 raider getaway vans (Sojourn, room for the whole team), one at each marked car spot, every round, standing level on their wheels; the vans and the helicopter can't be damaged until a raider sits in them (the heli, getaway and police cars are made once and reused every round)
- Escape by the roof helicopter or by getting 1 km away on the street
- Police confiscate 25% of what's left if raiders escape past them or they wipe both teams
- No friendly fire, and teammate bots never turn on you; the area is cleared of world peds and vehicles each round
- HUD and map markers with a letter and colour per kind: $ loot, B dropped bags, C cars, H heli; police are blue dots. Guards and raiders do not see each other on the map, and police see neither. For testing, `X.TEST_VIEW` in `thraxa_zones.luau` is on and also marks every enemy through walls; set it to `false` for a real match. A green marker with a down arrow, drawn by the game, marks each teammate

Full rules: [DESIGN.md](DESIGN.md)

## Install
1. Install VISE into your Vodka release folder.
2. Copy `scripts/project_thraxa.luau` into `release\scripts\`, and all files in `scripts/lib/` into `release\scripts\lib\`.
3. Start the game. VISE hot-reloads scripts.

To remove it, delete those files. Nothing in the game files is modified.

## Controls
| Key | Action |
|---|---|
| F (hold 5 s) | Next to a knocked-down teammate: get them back up. Triangle / Y on a controller |
| F (hold 3 s) | As police, next to a knocked-down guard or raider: arrest them |
| Ctrl+3 | Before a match: choose your side (raider, guard or police). In prep as a raider: start from another spot. After you die: watch the next teammate |
| Ctrl+2 | The Thraxa menu: custom match, hotkeys, guns. Arrows move and change, Enter changes, Backspace closes |
| Insert | VISE menu: the same settings and hotkeys with the mouse |
| Ctrl+7 | Start / restart a match |
| Ctrl+0 | Tap: end the current round. Hold 2 s: end the match |
| Delete | Show / hide the text on screen |
| ' | Pink wall on/off (the zones still work) |
| Ctrl+9 | Mark a spot (spawns, loot, up to 3 car spots). Building and prep zone: aim at a corner first. Road block and spike trap (up to 2 each): stand in the middle of the road, face along it |
| Ctrl+9 in prep, as a guard | Put down a barricade |
| Ctrl+8 | Tap: next kind of mark. Hold: build mode (Ctrl+0 next step, Ctrl+7 back, Ctrl+9 mark, / undo, Ctrl+8 close) |
| / | Tap: take back the last mark. Hold 2 s: clear all marks of this kind |
| Ctrl+6 | Remove the vehicle you sit in, or the goods next to you, every round |
| Y (hold) + shoot | Building or prep zone: the spot you shoot is the next corner (one per trigger pull) |

These are the defaults. Change any of them in the menu under Hotkeys: pick one, press Enter, then press one key or hold two. A hotkey another one already has is swapped, and a key that the game or a known mod also uses is shown in orange. Ctrl+1, Ctrl+4 and Ctrl+5 are left out because Kerosene can have hotkeys on 1, 4 and 5, and its hotkeys also run while Ctrl is held. The list of defaults is in `scripts/lib/thraxa_keys.luau`.

Mods that also use F or Triangle on bodies (for example The Contractor's "Take Disguise") get in the way of reviving; switch that part off.

## Not in yet
- Multiplayer
- Suppressors, safes, jewelry and marked bills
- Guns you do not own: the gun choice only puts guns in your hand that you already carry

**Closed floor zones** (`floor1` to `floor3`): stand on the floor you want to close and mark at least 3 corners; the zone covers only the floor you stood on.

**Marking the building** (the prep zone works the same way: pick "prepzone"): pick "building" with Ctrl+8. Corners join in order, A→B→C→…→back to A, drawn as lines in the world and as dots on the map. Add a corner by holding Y and shooting it (the crosshair spot is the corner; one per trigger pull; no wanted level), by aiming at it and pressing Ctrl+9, or by putting a waypoint on the map: each waypoint becomes the next corner and is cleared for the next one.

## Contributing
Help is welcome, especially:
- Luau/VISE scripters who know **verified** native signatures (guessed ones can crash the game)
- Multiplayer devs familiar with SixM
- Loadouts and perks (suppressors, safes to blow open with C4)
- Playtesters

Open an issue or a pull request.

## Balance testing (needs real players)
The current values were tuned with bots only. Each of these needs testing with real players to make sure no team has an unfair edge:
- **Police dispatch timer:** is 1 minute after the first hit too fast or too slow?
- **Equipment:** are the loadouts and perks fair between Guards, Raiders and Police?
- **Spawns:** does any team get a positional advantage at round start?
- **Zone lockdowns:** are the base lock for raiders and the 1 km lock for police too strict or too loose?
- **Knock-downs:** are 5 seconds to revive and 45 seconds to live right?
- **Arrests:** is $5,000 for the police right?
- **Round time:** is 10 minutes the right length?
- **Cash pots:** is the 100k pot, with $20k bags of 12 packages (up to 2 per raider, 5 per round), rewarding? Is the police's 25% confiscation balanced?
- **Escape zones:** are the roof heli and the 1 km street escape too easy or too hard?

## Author
THRAGG (GitHub: [THRAGGimpactFRAME](https://github.com/THRAGGimpactFRAME), Fluxer: THRAGG).

## Credits
The bots' combat settings use numbers from [Kerosene](https://github.com/ACDevkit/Kerosene) (MIT), and the way the mode reads the game's inventory follows it too. Native signatures come from [VISE](https://github.com/letilav0/VISE) (MIT).

## License
Open source under the [MIT License](LICENSE), and it will stay open source.
