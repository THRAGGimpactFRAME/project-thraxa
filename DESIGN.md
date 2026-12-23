# PROJECT THRAXA — Design Spec (Phase 1)
A 5v5v5 competitive mode for GTA VI (1.0.2.1, vodka/VISE), inspired by Rainbow Six Siege.
Offline prototype with bots first; multiplayer (SixM) later.

## Match structure
- Location: the setup in use. Setup 1 is La Cascara Motel (Kolt & Associates crime operation base); build mode makes others anywhere on the map.
- 3 teams x 5: GUARDS (defend base + loot), RAIDERS (steal loot), POLICE (sabotage both).
- 6 rounds. Guards and Raiders SWAP roles each round. Police never swap.
- Dead players stay dead until the round ends.

## Knock-downs and revives
- A bot of any team that falls to about a third of its health goes down in the game's own way (yellow hit marker) instead of dying. A hit in the head can still kill at once.
- Down they cannot fight and bots leave them alone. More hits kill them. They die after 45 s, and at once when nobody of their team is left standing, so a round never waits for them.
- A teammate revives them by holding F (Triangle / Y) within 3 m for 5 s without letting go; they get up with 90 of 150 health. Their marker is yellow while down, and a bar shows the hold and the seconds left.
- A downed guard still counts as alive for the lock-in and the roof. A downed raider keeps their bags until they die.
- You go down too: at about 45% of your health, as long as a teammate is standing. Down you lie flat and cannot shoot or loot; bots leave you alone. 45 s, then you are out. A single very big hit can still kill at once.
- A teammate bot with no enemy in sight and within 25 m revives you or another bot (5 s next to them).
- Arrest: an officer holds F for 3 s on a downed guard or raider. They are out for the round, their bags drop, and the police get $5,000 (a first number, easy to change). F order: revive, then arrest, then loot.

## Loot
- Round pot: 100,000 in goods (drugs / jewelry / marked bills) inside the base, on ONE of the marked loot spots (picked at random each round). The base's own game loot is removed.
- Goods are weed and pill packages. 12 of them really fill the game's bag, so each is worth a twelfth of $20k (about $1,667) and 60 make the $100k pot. The value is the mode's, not the game's: the game prices weed at $600 and pills at $1,050 and scripts can't change that, so the mode draws its own bag row over the game's: the money per package and a ring per bag that is full at 20k. The packs stay in the game's bag during the round and are removed when the next round starts or the match ends. Packages have physics: they fall on the table or floor under the mark, and a kicked one stays loot.
- A bag holds 20k. A raider carries 0, 1 or 2 bags (up to 40k). The second bag is the game's own: when the first is full the character pulls it out and holds it in the left hand while it fills. Each bag keeps its own amount; a dropped bag keeps what was in it.
- Only 5 bags may be started per round across the whole raider team (5 x 20k = the 100k pot).
- A raider who dies drops their bags on the floor (map marker); any raider with a free hand picks one up by walking over it, bots fetch nearby ones.
- Filling a bag takes time (full 100k ≈ 1–2 min across the team).
- The game's shoulder bag comes off when the next round starts or the match ends; each round's money is added to the match totals.
- Raiders may leave early with whatever they bagged. Their take adds to their 6-round total.
- Pot resets to 100k every round.

## Zones
- PREP ZONE (optional, its own marked outline): for the prep guards may use all of it and raiders are kept out; then it is gone and guards are locked in the BASE ZONE.
- A see-through pink wall shows the zone line in force (' hides or shows it).
- FLAT BLOCKS (optional, up to 3): marked areas nobody may enter, on one floor, roof or piece of ground only.
- ROAD BLOCKS and SPIKE TRAPS stand at their marks (up to 10 marked each, 2 used per round unless the menu says otherwise) from the start of the round.
- BASE ZONE: the motel building, outlined by marked lines (two points each, in any order, not necessarily touching; open stretches between them are closed straight). Raiders who enter cannot leave until ALL 5 guards are dead.
- Crossing the line (a vault, a slide): "Get back!" for 2 s, with no looting or shooting, then the player is put back where they stood 1 second earlier. Bots are put back at once.
- POLICE ZONE: marked corner by corner, or a 1 km radius centered on the base if not marked. Once police enter it (in a car or on foot)
  they cannot leave it for the rest of the round.

## Police dispatch
- Timer starts at the FIRST REAL HIT (first bullet or melee that damages a player of either
  team; missed shots do not count) or at the first package a raider takes (loot alarm, can be switched off).
- 1 minute after that, police spawn at the marked police spot (2 km away if none is marked) in marked police Buffalo sedans and drive to the scene with sirens on.
- Map: guards and raiders see the police as blue dots, but never each other. The police see neither team. Your own team is always shown; getaway cars only to raiders.
- Testing view (`X.TEST_VIEW` in thraxa_zones.luau, on for now): every enemy is also marked through walls, guards and raiders red, police blue. Set it to false for a real match.
- The building lock does not apply to police: they go in and out freely, and fight both teams.
- Confiscation: police can bank a share of what is LEFT in the base: 25%, changed in the menu (Police cut, 0 to 100%)
  (e.g. 50k left -> 12.5k). Confiscated money is only credited when police "win"
  (all raiders and guards dead or raiders escaped).

## Extraction (raiders, after all 5 guards are dead)
- Roof: the mod spawns a helicopter at the motel roof; reaching it = escape.
- Street: cross the marked escape line (1 km from the base if not marked) on foot/vehicle; police lose them there.

## Win conditions
- After 6 rounds: RAIDERS total vs GUARDS total (they swap roles, so totals follow the
  players through both roles) — most money wins.
- POLICE win if their confiscated total is higher than both other teams' totals.
- Every team has a final pot after 6 rounds.

## Loadouts (fully modded, suppressors excluded by default)
- POLICE: handgun + one primary (AR/tactical/shotgun/SMG);
  exactly 1 flashbang in the team (one designated player).
- RAIDERS: handgun + one primary; C4 usable on safes only (no throwing);
  exactly 1 raider gets suppressors on both guns (team perk).
- GUARDS: handgun + one primary (AR/tactical/shotgun/SMG/LMG);
  exactly 2 guards get a demo pack (1 molotov, 1 grenade, 1 C4).

## Spawn selector
- 15 s before each prep (menu, not part of the prep time): each player picks a marked spot, else it is random.
- Police also pick the road block and spike trap spots.
- The menu limits how many loot spots, getaway cars, road blocks and spike traps appear per round.

## Round end conditions (any one)
- All 5 guards dead (raiders may then loot freely + extract).
- All raiders dead or escaped (police may then confiscate).
- Round timer (default 10 min) expires — see open questions.

## Prototype scope (offline, bots)
- Player plays one slot; bots fill the other 14 (5 v 5 v 5 total). The side is chosen before the match (T): raider, guard or police. Guards and raiders still swap each round.
- As police the player waits outside until the call (1 minute after the prep, no first hit needed), then sits in their own police car at the police mark and drives in.
- State machine: IDLE -> LOBBY -> ROUND_ACTIVE -> ROUND_END -> (swap) -> ... -> MATCH_END.
- Bot teams use relationship groups (guards vs raiders vs police hostile to both).
- Bots carry guns as game items: guards and raiders an SMG + pistol, police a carbine + pistol.
- Bot against bot: the game never takes another bot as a target and drops the damage, so the mod does it: the bot is sent to aim and shoot (a new spot every 2 s), and each shot rolls for a hit (about 1 in 3 close by, less far away, only with a clear view; pistol 24, SMG 20, carbine 28 of 150 health). Fights with the player are the game's own. With nobody near, raiders in the building go after the nearest guard on any floor. Where the game has no way up for bots, a raider or officer who got nowhere for 12 s is put on the enemy's floor, never while the player can see it.
- Raider cars and the helicopter cannot be damaged until a raider sits in them, and again after the last raider gets out. A guard or an officer inside changes nothing.
- The bots' special gear (demo packs, police flashbang) is handed out; bots do not throw it at each other. The one raider with the suppressor is chosen (and handed on in the prep); bots carry standard guns. Safes: none. The player gets the chosen guns for the match and has their own back after it.
- Bag collection via interaction prompt at loot spots; HUD shows round, pot, timers.
- Every living teammate has a green marker with a down arrow over their head, also seen through walls and shown on the map. The game draws it; on another floor it becomes a green up or down arrow.
- Doors of the building that the game keeps locked, barred or jammed are opened up during a match and given back afterwards.
- Loot spots also show in the world and through walls ($); the marker goes when the spot is empty.
- Map blips: a letter and colour per kind ($ loot, B dropped bags, C cars, H heli).
- Game cars without seat data (sometimes a Baller ST-D near the motel) are left alone: looking for one closes the game. A model that did it once is remembered and never looked for again.
- Raider getaway cars stand on the ground on their wheels, facing the way they were marked, and can't be damaged while empty.

## Before and around a match
- BUILD MODE (hold Ctrl+8 with no match running): walks through building lines, roof helicopter, guard spawns, loot, raider spawns, getaway cars, police spot and the optional parts. Ctrl+9 marks, / takes back, Ctrl+0 next, Ctrl+7 back. Walk tour and drive-the-route fill in spots for you. Setups are saved by name; a match can't start while something needed is missing.
- COUNTDOWN at the top middle: prep time, then the seconds until the police come. White, bold, italic, outlined, no background.
- LOADOUT during the prep (Ctrl+2): a gun and a pistol you carry, and who in the team holds the special items (demo packs, flashbang). They can be passed on until the prep ends.
- TEST LIST (menu, A to Z): each test makes its own match without changing your settings or marks.
- PREP (30 s, 5 to 300 s in the menu): a raider picks which raider spawn to start from (Ctrl+3); guards put down three barricades (Ctrl+9).
- MENU (Ctrl+2, or Insert for the VISE menu with the mouse): custom match, hotkeys, loadouts. Settings: police on or off, round time, prep time, police delay, rounds, pot, enemy markers, practice (no enemies, or bots that don't shoot), time of day, weather, loot alarm, barricades, your own knock-down, guns per side, team perks (guards with a demo pack, officers with a flashbang; 0 to 5 each). They count from the next match.
- POLICE OFF makes it a 5v5: guards against raiders only. No officers, no police cars, no road blocks or spike traps, no loot alarm, nothing is seized, and the police side can't be chosen. The setup then needs no police spot.
- HOTKEYS: one key or two held together, changed in the menu. Two actions never share one: a taken hotkey is swapped. Ctrl, Shift, Alt, Enter, Space, W, A, S or D alone are refused.
- REPORT after each round: money moved, kills, bags, best player, who won and why, with the records of that setup.
- Guns: a primary and a handgun per side. Bots get them; you can hold yours only if you carry it already. Nothing is added to or removed from the save.
- After you die the camera follows a living teammate; Ctrl+3 goes to the next one, and after the last back to your own view.

## Open questions (defaults chosen for prototype)
1. Round timer: 10 min default.  2. Same base all 6 rounds: yes, the setup in use.
3. Police confiscation window: until round end.  4. Bots respawn: never mid-round.

## Safety
- Drop-in files only: `project_thraxa.luau` in release\scripts and the `thraxa_*.luau` files in release\scripts\lib. No game files touched.
- Disabled by default; Ctrl+7 starts/restarts a match, Ctrl+0 ends the round (hold 2 s: the match). Delete/rename the file (or run
  disable.bat) to remove it fully. VISE hot-reloads scripts, so changes apply live.
