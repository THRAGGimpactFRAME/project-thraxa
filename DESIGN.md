# PROJECT THRAXA — Design Spec (Phase 1)
A 5v5v5 competitive mode for GTA VI (1.0.2.1, vodka/VISE), inspired by Rainbow Six Siege.
Offline prototype with bots first; multiplayer (SixM) later.

## Match structure
- Location: La Cascara Motel (Kolt & Associates crime operation base).
- 3 teams x 5: GUARDS (defend base + loot), RAIDERS (steal loot), POLICE (sabotage both).
- 6 rounds. Guards and Raiders SWAP roles each round. Police never swap.
- Dead players stay dead until the round ends.

## Loot
- Round pot: 100,000 in goods (drugs / jewelry / marked bills) inside the base.
- 5 raiders x 2 bags, 10k per bag => 20k per raider, 100k per round max.
- Filling a bag takes time (full 100k ≈ 1–2 min across the team).
- Raiders may leave early with whatever they bagged. Their take adds to their 6-round total.
- Pot resets to 100k every round.

## Zones
- BASE ZONE: the motel grounds. Raiders who enter cannot leave until ALL 5 guards are dead.
- POLICE ZONE: 1 km radius centered on the base. Once police enter it (in a car or on foot)
  they cannot leave it for the rest of the round.

## Police dispatch
- Timer starts at the FIRST REAL HIT (first bullet or melee that damages a player of either
  team; missed shots do not count).
- 1 minute after that, police spawn 2 km away and drive to the scene.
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
- Bag collection via interaction prompt at loot spots; HUD shows round, pot, bags, timers.
- Map blips: base radius, police (always), loot spots (raiders only).

## Open questions (defaults chosen for prototype)
1. Round timer: 10 min default.  2. Same base all 6 rounds: yes (La Cascara Motel).
3. Police confiscation window: until round end.  4. Bots respawn: never mid-round.

## Safety
- Single drop-in file `project_thraxa.luau` in release\scripts. No game files touched.
- Disabled by default; key 6 starts/restarts a match. Delete/rename the file (or run
  disable.bat) to remove it fully. VISE hot-reloads scripts, so changes apply live.
