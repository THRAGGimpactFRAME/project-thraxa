# PROJECT THRAXA — Design Spec (Phase 1)
A 5v5v5 competitive mode for GTA VI (1.0.2.1, vodka/VISE), inspired by Rainbow Six Siege.
Offline prototype with bots first; multiplayer (SixM) later.

## Match structure
- Location: La Cascara Motel (Kolt & Associates crime operation base).
- 3 teams x 5: GUARDS (defend base + loot), RAIDERS (steal loot), POLICE (sabotage both).
- 6 rounds. Guards and Raiders SWAP roles each round. Police never swap.
- Dead players stay dead until the round ends.

## Loot
- Round pot: 100,000 in goods (drugs / jewelry / marked bills) inside the base, on ONE of the marked loot spots (picked at random each round). The base's own game loot is removed.
- Goods are weed/pills packages worth $5k each (a value the mode keeps, not the game); the game's own pickup prompt takes them and the game puts its shoulder bag on you. The mode shows no bag counter; it only says when your bags are full. Packages have physics: they fall on the table or floor under the mark, and a kicked one stays loot.
- A bag holds 20k. A raider carries 0, 1 or 2 bags (up to 40k); a full bag stops filling and the next package starts the second bag. Each bag keeps its own amount; a dropped bag keeps what was in it.
- Only 5 bags may be started per round across the whole raider team (5 x 20k = the 100k pot).
- A raider who dies drops their bags on the floor (map marker); any raider with a free hand picks one up by walking over it, bots fetch nearby ones.
- Filling a bag takes time (full 100k ≈ 1–2 min across the team).
- The game's shoulder bag comes off when the next round starts or the match ends; each round's money is added to the match totals.
- Raiders may leave early with whatever they bagged. Their take adds to their 6-round total.
- Pot resets to 100k every round.

## Zones
- PREP ZONE (optional, its own marked outline): for the 30 s prep guards may use all of it and raiders are kept out; then it is gone and guards are locked in the BASE ZONE.
- A see-through pink wall shows the zone line in force (' hides or shows it).
- CLOSED FLOOR ZONES (optional, up to 3): marked areas nobody may enter, on one floor only.
- ROAD BLOCKS and SPIKE TRAPS stand at their marks (up to 2 each) from the start of the round.
- BASE ZONE: the motel building, outlined by marked corners joined in order (A->B->C->...->A). Raiders who enter cannot leave until ALL 5 guards are dead.
- Crossing the line (a vault, a slide) puts the player back where they stood 1 second earlier.
- POLICE ZONE: 1 km radius centered on the base. Once police enter it (in a car or on foot)
  they cannot leave it for the rest of the round.

## Police dispatch
- Timer starts at the FIRST REAL HIT (first bullet or melee that damages a player of either
  team; missed shots do not count).
- 1 minute after that, police spawn at the marked police spot (2 km away if none is marked) in marked police Buffalo sedans and drive to the scene with sirens on.
- Police players + vehicles are always shown on the map to the other teams.
- Police may wait outside or push in; they fight both teams.
- Confiscation: police can bank at most 25% of what is LEFT in the base
  (e.g. 50k left -> 12.5k). Confiscated money is only credited when police "win"
  (all raiders and guards dead or raiders escaped).

## Extraction (raiders, after all 5 guards are dead)
- Roof: the mod spawns a helicopter at the motel roof; reaching it = escape.
- Street: cross the 1 km police-zone boundary on foot/vehicle; police lose them there.

## Win conditions
- After 6 rounds: RAIDERS total vs GUARDS total (they swap roles, so totals follow the
  players through both roles) — most money wins.
- POLICE win if their confiscated total is higher than both other teams' totals.
- Every team has a final pot after 6 rounds.

## Loadouts (fully modded, suppressors excluded by default)
- POLICE: handgun + one primary (AR/tactical/shotgun/SMG); 1 spike trap each;
  exactly 1 flashbang in the team (one designated player).
- RAIDERS: handgun + one primary; C4 usable on safes only (no throwing);
  exactly 1 raider gets suppressors on both guns (team perk).
- GUARDS: handgun + one primary (AR/tactical/shotgun/SMG/LMG);
  exactly 2 guards get a demo pack (1 molotov, 1 grenade, 1 C4).

## Round end conditions (any one)
- All 5 guards dead (raiders may then loot freely + extract).
- All raiders dead or escaped (police may then confiscate).
- Round timer (default 10 min) expires — see open questions.

## Prototype scope (offline, bots)
- Player plays one slot; bots fill the other 14 (5 v 5 v 5 total).
- State machine: IDLE -> LOBBY -> ROUND_ACTIVE -> ROUND_END -> (swap) -> ... -> MATCH_END.
- Bot teams use relationship groups (guards vs raiders vs police hostile to both).
- Bots carry guns as game items: guards and raiders an SMG + pistol, police a carbine + pistol.
- Bag collection via interaction prompt at loot spots; HUD shows round, pot, timers.
- Map blips: a letter and colour per kind (G guards, R raiders, P police, $ loot, B dropped bags, C cars, H heli).
- Raider getaway cars stand on the ground on their wheels, facing the way they were marked, and can't be damaged while empty.

## Open questions (defaults chosen for prototype)
1. Round timer: 10 min default.  2. Same base all 6 rounds: yes (La Cascara Motel).
3. Police confiscation window: until round end.  4. Bots respawn: never mid-round.

## Safety
- Drop-in files only: `project_thraxa.luau` in release\scripts and `thraxa_objects.luau` in release\scripts\lib. No game files touched.
- Disabled by default; key 6 starts/restarts a match, 7 ends the round (hold 2 s: the match). Delete/rename the file (or run
  disable.bat) to remove it fully. VISE hot-reloads scripts, so changes apply live.
