--!strict
-- ============================================================================
-- PROJECT THRAXA — offline prototype (Phase 1)
-- 5v5v5: Guards (defend base + loot) vs Raiders (steal) vs Police (sabotage).
-- Location: La Cascara Motel, Port Gellhorn (-6866.5, 3958.5).
-- 6 rounds; Guards & Raiders swap roles each round; Police never swap.
--
-- Controls:
--   6 = start / restart a match (15 bots; you spectate & can take a slot later)
--   7 = tap: end the current round | hold 2 s: end the whole match
--   8 = toggle this HUD
--   9 = save a mark here | 0 = next mark type | - = clear that type's marks
--   = = in a vehicle: remove that vehicle model every round
--       on foot, next to game goods: remove that goods model every round
--
-- Safe removal: delete or rename this file. VISE hot-reloads; nothing in the
-- game is modified. On unload every spawned bot/vehicle/blip is cleaned up.
-- ============================================================================
local WorldNav = require("world_nav")
local SpawnHooks = require("spawn_hooks")
local OBJECT_NAMES = require("thraxa_objects")
local Prompt = require("prompt_helpers") -- the game's own interaction prompt (VISE library)
local function dbg(msg: string)
	vise.log("project_thraxa: " .. msg)
end
dbg("script loaded")

local CFG = {
	MOTEL = { x = -6866.5, y = 3958.5, z = 0.0 }, -- z 0 => snap to ground
	BASE_RADIUS = 60.0, -- motel grounds (raider lock-in zone)
	POLICE_ZONE = 1000.0, -- 1 km ring police cannot leave once entered
	POLICE_STANDOFF = 2000.0, -- police spawn distance
	ROUNDS = 6,
	POT = 100000,
	BAG_MAX = 20000, -- one bag holds at most this much (4 packages)
	-- Bot guns, as game items (VISE::_GIVE_ITEM_TO_PED, then put in the hand). The first is held.
	-- Hashes from the game's item catalog (Kerosene weapons.txt); tested in game 2026-12-21: the
	-- old police loadout gave bots nothing, so they fought bare-handed and never fired.
	GUNS = {
		guard = { 0x9B877501, 0x5875B5DC }, -- Vom Feuer VF5 SMG + Klose K17 pistol
		raider = { 0x9B877501, 0x5875B5DC }, -- the same as the guards: a fair fight
		police = { 0x298D4E30, 0x5875B5DC }, -- Duke 556 carbine + Klose K17
	} :: { [string]: { number } },
	BAGS_PER_PLAYER = 2, -- a raider carries up to 2 bags (0, 1 or 2)
	BAGS_PER_ROUND = 5, -- bags the raiders may start per round, all of them together (5 x 20k = the pot)
	ITEM_VALUE = 5000, -- each weed / pills package in the base
	TAKE_SECONDS = 1.4, -- the player stops this long to put a package in the bag
	BOT_TAKE_SECONDS = 3.0, -- a raider bot takes one package this often
	POLICE_DELAY = 60.0, -- 1 min after first real hit
	ROUND_TIME = 600.0, -- 10 min safety cap
	CONFISCATE_PCT = 0.25,
	HELI_OFFSET = { x = 0.0, y = 0.0, z = 18.0 }, -- above motel roof
	CLEAR_RADIUS = 100.0, -- peds/animals/vehicles/helis/planes removed around the base each round
	POLICE_CARS = 3, -- officers 1+2, 3+4, 5
	BLDG_MARGIN = 0.3, -- the lock-in wall sits this far outside the marked outline (1.5 let players vault out; -0.4 was too tight)
	SETUP_MARGIN = 0.5, -- setup phase: raiders count as "in" this close to the walls (spawns sit by the doors)
	ROADBLOCKS = 2, -- road block marks used (two police cars each)
	SPIKE_TRAPS = 2, -- spike trap marks used (a strip and one police car each)
	SETUP_TIME = 30.0, -- setup phase: guards fortify inside, raiders wait outside the building
	ROOF_DROP = 1.0, -- the roof zone starts this far below the heli mark's height
	RAIDER_CARS = 3, -- getaway cars: one at each "car" mark, all of them every round
}

-- Ped model keys = low 64 bits of MurmurHash3_x64_128(seed 0) of the lower-case name
-- (Kerosene's rule; checked against granger/buzzard). Fixed models so the sweep never
-- mistakes a bot for the base's own gang.
local ROLE_MODEL: { [string]: string } = {
	-- Not cmp_hotel_m_00 (the motel cartel's own model) nor the security guard: the game turned
	-- both on the player inside the motel (security/compound behaviour), whatever the team.
	guard = "0xC6B3819144CF441A", -- vise-validate: model-hash  cartel bodyguard (spawned by contractor_crew)
	raider = "0x108784DACF931E96", -- vise-validate: model-hash  cartel gunman (spawned by contractor_crew)
	police = "0x9A48388B0AD1E29F", -- vise-validate: model-hash  s_m_x_pg_policeambient_00 (Port Gellhorn PD)
}
local MODEL_LOAD_WAIT = 6.0 -- create anyway after this (HAS_MODEL_LOADED can lag; contractor_crew does the same)

-- Simple N() caller: pcall'd native by name+sig.
local function N(name: string, sig: string, ...: any): (boolean, ...any)
	return pcall(vise.native.call, name, sig, ...)
end
local function ask(name: string, sig: string, ...: any): boolean
	local ok, v = N(name, sig, ...)
	return ok and v == true
end
local function valid(h: any): boolean
	return type(h) == "string" and #h == 16 and h ~= string.rep("\0", 16)
		and ask("ENTITY::DOES_ENTITY_EXIST", "h->b", h)
end

local function model_key(v: any): string?
	if type(v) == "string" and string.match(v, "^0[xX]%x+$") then
		local hex = string.upper(string.sub(v, 3))
		return "0x" .. string.rep("0", 16 - #hex) .. hex
	elseif type(v) == "number" then
		return string.format("0x%016X", math.floor(v))
	end
	return nil
end

-- ============================================================================
-- Match state
-- ============================================================================
-- left = packages still here (ITEM_VALUE each); props = the package objects; kind = what this place holds
type LootSpot = { x: number, y: number, z: number, left: number, props: { string }, kind: string }

type Bot = {
	team: string, -- "A" | "B" (swap roles each round) | "P" (police, never swap)
	idx: number, -- 1..5 inside its team
	handle: string?, -- ped handle once claimed
	veh: string?, -- vehicle handle (police car)
	bag: number, -- money in this raider's bags (0..bags * BAG_MAX)
	bags: number, -- bags this raider carries (0..BAGS_PER_PLAYER)
	fill: { number }?, -- money in each of those bags (read it through Icons.fills)
	takeT: number, -- bots: seconds toward the next package
	spawn: { x: number, y: number, z: number },
	escaped: boolean,
	dead: boolean,
	health: number, -- last seen health (first-hit detection)
	entered: boolean, -- raider has entered the base zone (lock-in)
	wentIn: boolean?, -- police: this officer has been in the building this round
	inZone: boolean?, -- police: this officer has been inside the 1 km zone (and may not leave it)
	shotAt: number?, -- when this ped last fired (S.clock)
	hitAt: number?, -- the player: when an enemy last hurt them (S.clock)
	isPlayer: boolean, -- the human player's slot (never spawned/deleted)
	blip: number?, -- moving map marker (coords blip refreshed each second)
	target: string?, -- current combat target (re-task only when it changes)
	last: { x: number, y: number, z: number }?, -- last allowed position (building lock-in)
	lastOut: { x: number, y: number, z: number }?, -- last spot outside the building (setup phase)
	spawnMarked: boolean?, -- spawn comes from a player-made mark (safe to move the player there)
	seen: { x: number, y: number, z: number }?, -- last place seen alive (where a dropped bag falls)
	hist: { { x: number, y: number, z: number, t: number, inside: boolean } }?, -- last ~2 s of positions (snap-back)
	armT: number?, -- last gun-in-hand check
	armN: number?, -- gun-in-hand checks that found it unarmed
	down: boolean?, -- knocked down (thraxa_down.luau)
}

-- Something parked out of sight under the base (could not be deleted). ours = created by this
-- mod (never given back to the game); otherwise it is returned to x/y/z when the match ends.
type HiddenInfo = { x: number, y: number, z: number, ped: boolean, ours: boolean }

type CarState = { started: boolean, fallback: boolean, checkT: number, checkD: number, arrived: boolean, born: number, arrivedAt: number }

local S = {
	active = false,
	state = "idle", -- idle | spawning | active | round_end | match_end
	round = 0,
	t_round = 0.0, -- seconds elapsed this round
	pot = CFG.POT, -- money left in base this round
	banked = { A = 0, B = 0, P = 0 } :: { [string]: number }, -- 6-round totals (A/B are the player teams, P police)
	roundBanked = { A = 0, B = 0, P = 0 } :: { [string]: number },
	firstHit = false,
	policeTimer = -1.0, -- counts up after firstHit; spawns at POLICE_DELAY
	policeArrived = false,
	dispatchStarted = false,
	heliSpawned = false,
	policeInZone = false,
	roundEndTimer = 0.0,
	guardTeam = "A",
	raiderTeam = "B",
	aiClock = 0.0,
	policeMoveClock = 0.0,
	raidersIn = false, -- any raider inside base zone
	guardsDead = false,
	hudOn = true,
	roundTag = "", -- announce text
	bots = {} :: { Bot },
	relG = 0, relR = 0, relP = 0, -- relationship group hashes
	blips = {} :: { number },
	heli = nil :: string?,
	heliPos = { x = 0.0, y = 0.0, z = 0.0 },
	armed = false,
	lootSpots = {} :: { LootSpot },
	policeCars = {} :: { [number]: string },
	carState = {} :: { [number]: CarState },
	raiderCars = {} :: { [number]: string }, -- getaway car per "car" mark
	raiderCarDone = {} :: { [number]: boolean },
	setupLeft = 0.0, -- setup phase seconds left (guards fortify, raiders kept out of the building)
	raiderLock = false, -- every raider is inside the building: nobody leaves until the guards are dead
	vehProtect = {} :: { [string]: boolean },
	carSettle = {} :: { [string]: number }, -- raider car -> keep putting it on its wheels until then
	carFixes = 0, -- raider cars put back level (tilted/hanging), for the log and self-test
	vlookPause = 0.0, -- no GET_CLOSEST_VEHICLE before this time (after an area clear, or a fault)
	vlookFaults = 0, -- GET_CLOSEST_VEHICLE calls that faulted (log / self-test)
	walkModels = {} :: { [string]: boolean }, -- game ped models removed at the base this match (false = spawn rule not made yet)
	cash = { last = -1, t = 0.0, takeT = -100.0, back = 0 }, -- wallet guard: goods go in the bag, never the wallet
	protectT = 0.0,
	sweepDone = false,
	prompts = {} :: { number },
	stateClock = 0.0,
	clock = 0.0,
	clearClock = 0.0,
	policeDist = CFG.POLICE_STANDOFF,
	policeOut = false,
	origGroup = 0,
	gangModel = nil :: string?,
	guardsSeen = false,
	lootPlaced = false, -- loot practice: you were put at the goods
	lootTest = false, -- loot practice: you alone, put at the goods, no bots
	driveStarted = false,
	driveFallback = false,
	driveCheckT = 0.0,
	driveCheckD = 0.0,
	blipClock = 0.0,
	modelT = {} :: { [string]: number },
	hidden = {} :: { string },
	hiddenInfo = {} :: { [string]: HiddenInfo },
	statClock = 0.0,
	cnt = { g = 0, r = 0, p = 0 },
	winner = "",
	ffHits = 0, -- teammate hits on the player (refunded), counted for the self-test
	fightWanted = false, -- self-test "fight": leave the game wanted level alone
	ffCalm = 0, -- teammate bots stopped from fighting the player
	forceTake = false, -- self-test: act as if the nearest package's prompt was pressed
	prompts_up = 0, -- package prompts the game has up right now (self-test)
	bagsOut = 0, -- bags started this round (carried, dropped or escaped)
	promptsMade = 0, -- package prompts made so far (self-test: they must not be remade every tick)
	lastSweep = { found = -1, back = 0, near = 0, n = 0 }, -- last full clear_gang sweep (self-test)
}

-- Our own spawns pass the spawn blocker for 3 s after we ask for them (see spawn_filter).
local allowUntil: { [string]: number } = {}
local function allow_spawn(model: string)
	local k = model_key(model)
	if k ~= nil then
		allowUntil[k] = S.clock + 3.0
	end
end

-- ============================================================================
-- World helpers
-- ============================================================================
local function dist2d(ax: number, ay: number, bx: number, by: number): number
	local dx, dy = ax - bx, ay - by
	return math.sqrt(dx * dx + dy * dy)
end

-- x is nil when the entity is unreadable; y/z are only meaningful when x ~= nil.
local function coords(h: any): (number?, any, any)
	local ok, x, y, z = N("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
	if ok and type(x) == "number" then
		return x, y, z
	end
	return nil, 0.0, 0.0
end

local function player_ped(): string?
	local ok, p = N("PLAYER::PLAYER_PED_ID", "->h")
	if ok and valid(p) then
		return p
	end
	return nil
end

-- Blip styles/colours verified by world_nav.luau (1.0.2.1).
local STYLE_WAYPOINT = 0x85C4987B
local COL = { RED = 0x333FC632, WHITE = 0x41DD2EAF, YELLOW = 0x96085F9C, OBJECTIVE = 0x0490DEB3 }

-- Map icons: a coloured disc with a white letter for each kind of marker, baked as RGBA into
-- a custom map sprite + blip style (VISE game_ui; tested live: shows on the map, radar and in
-- the world). One icon is baked per tick (the pixel loop is heavy); until then a plain marker.
local Icons = {
	fightOn = {} :: { number },
	fightOff = {} :: { number },
	fightNum = {} :: { { number } },
	carNear = {} :: { [string]: boolean },
	carTries = {} :: { [string]: number }, -- getaway car -> times put back on its wheels this round
	sweepAgain = false, -- the vehicle sweep runs once more in the running round (a getaway car is pushed off its mark)
	landing = {} :: { [string]: { x: number, y: number, z: number, at: number, tries: number, pass: number?, rest: number? } },
	putBack = {} :: { [string]: boolean }, -- packages the mod itself just moved: not a pickup
	wokeSpot = {} :: { [any]: boolean }, -- loot spots whose packages were woken because you came near, and packages held in place -- loot still falling into place
	lootResets = 0,
	leftovers = {} :: { [string]: number }, -- packages already in a bag: their object goes at this time
	hintT = 0.0,
	shutT = -10.0, -- when the pickup button was last kept from the game
	shutSaid = false,
	pressed = "", -- loot practice: the pickup controls held now
	blockT = 0.0,
	x = require("thraxa_zones") :: any, -- road blocks, spike traps, prep zone, pink wall (scripts/lib/thraxa_zones.luau)
	SUV = "0x0969E976D376E60B", -- vise-validate: model-hash landstalker2 (Police Landstalker: road blocks)
	-- Police cars on the way to the base, in turn: model and police version (all with working light bars) (Kerosene's vehicle list, MIT).
	POLICE = {
		{ model = "0x006FB8715D528CAE", preset = 0x845C4327 }, -- vise-validate: model-hash buffalo6
		{ model = "0x006FB8715D528CAE", preset = 0x6FCFC207 }, -- vise-validate: model-hash buffalo6
	},
	kick = nil :: { h: string, x: number, y: number, n: number }?,
	restZ = nil :: { [string]: number }?,
	restXY = {} :: { [string]: { number } }, -- self-test: where each package lay before the push
	prey = nil :: Bot?, -- fight self-test: the weakened raider
	fightAt = 0.0,
	hpDrops = 0, -- times the player lost health (self-test)
	firstHitBy = "", -- what started the police timer (log / self-test)
	lab = require("thraxa_lab") :: any, -- test ground, only for tools/lab.sh
	gear = require("thraxa_gear") :: any, -- your guns and the special gear (scripts/lib/thraxa_gear.luau)
	ui = require("game_ui"),
	dd = require("debug_draw"), -- world lines on the VISE overlay (building outline while marking)
	style = {} :: { [string]: number },
	tried = {} :: { [string]: boolean },
	FONT = {
		G = { "01110", "10001", "10000", "10111", "10001", "10001", "01110" },
		R = { "11110", "10001", "10001", "11110", "10100", "10010", "10001" },
		P = { "11110", "10001", "10001", "11110", "10000", "10000", "10000" },
		["$"] = { "00100", "01111", "10100", "01110", "00101", "11110", "00100" },
		B = { "11110", "10001", "10001", "11110", "10001", "10001", "11110" },
		C = { "01111", "10000", "10000", "10000", "10000", "10000", "01111" },
		H = { "10001", "10001", "10001", "11111", "10001", "10001", "10001" },
		["+"] = { "00000", "00100", "00100", "11111", "00100", "00100", "00000" },
		["."] = { "00000", "00000", "00000", "00000", "00000", "00000", "00000" },
	} :: { [string]: { string } },
	-- kind -> letter, r, g, b
	KINDS = {
		mate = { "v", 70, 225, 95 }, -- your team: over their heads and on the map
		foe = { "v", 235, 45, 45 }, -- testing only (Icons.x.TEST_VIEW): the other team, through walls
		cop = { "v", 45, 123, 255 }, -- testing only: police, through walls
		down = { "v", 255, 200, 0 }, -- a knocked-down teammate
		loot = { "$", 30, 170, 60 },
		bag = { "B", 15, 110, 40 },
		rcar = { "C", 240, 120, 0 },
		pcar = { "C", 30, 90, 235 },
		heli = { "H", 150, 60, 205 },
		corner = { "+", 70, 70, 70 }, -- a saved building corner (while marking)
		aim = { "+", 230, 0, 200 }, -- where the next corner goes (while marking)
		line = { ".", 0, 200, 230 }, -- a dot on the outline between two corners (map)
		close = { ".", 240, 120, 0 }, -- a dot on the closing side, last corner back to A (map)
	} :: { [string]: { any } },
	prev = { corners = {} :: { number }, dots = {} :: { number }, aim = nil :: number?, n = -1, t = 0.0, on = false, sig = "", ax = nil :: number?, ay = 0.0, az = 0.0 },
	-- Hold Y + shoot = a building corner. fakeUntil / fakeShot: the self-test holds Y and fires
	-- (fakeUntil is a time, so a stopped test can never leave Y "held").
	shot = { last = -10.0, yWas = false, calm = 0.0, fakeUntil = 0.0, fakeShot = false },
}

local function add_blip_at(x: number, y: number, z: number, colour: number, scale: number?, kind: string?): number?
	local icon = if kind ~= nil then Icons.style[kind] else nil
	local ok, id = N("MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", icon or STYLE_WAYPOINT, x, y, z)
	if ok and type(id) == "number" and id ~= 0 then
		if icon == nil then
			pcall(vise.native.call, "MAP::_BLIP_OVERRIDE_COLOUR", "i32,b,u32->b", id, true, colour)
		end
		if scale then
			pcall(vise.native.call, "HUD::SET_BLIP_SCALE", "i32,f32->b", id, scale)
		end
		table.insert(S.blips, id)
		return id
	end
	return nil
end

local function add_radius_blip(x: number, y: number, z: number, r: number, colour: number, scale: number?): number?
	local ok, id = N("MAP::BLIP_ADD_FOR_RADIUS", "u32,v3,f32,b->i32", STYLE_WAYPOINT, x, y, z, r, false)
	if ok and type(id) == "number" and id ~= 0 then
		pcall(vise.native.call, "MAP::_BLIP_OVERRIDE_COLOUR", "i32,b,u32->b", id, true, colour)
		if scale then
			pcall(vise.native.call, "HUD::SET_BLIP_SCALE", "i32,f32->b", id, scale)
		end
		table.insert(S.blips, id)
		return id
	end
	return nil
end

local function add_entity_blip(h: any, colour: number, scale: number?): number?
	local ok, id = N("MAP::BLIP_ADD_FOR_ENTITY", "u32,h,u32,i32,v3,b->i32", STYLE_WAYPOINT, h, 0, 0, 0.0, 0.0, 0.0, false)
	if ok and type(id) == "number" and id ~= 0 then
		pcall(vise.native.call, "MAP::_BLIP_OVERRIDE_COLOUR", "i32,b,u32->b", id, true, colour)
		if scale then
			pcall(vise.native.call, "HUD::SET_BLIP_SCALE", "i32,f32->b", id, scale)
		end
		table.insert(S.blips, id)
		return id
	end
	return nil
end

local function remove_blip(id: number)
	local b = buffer.create(4)
	buffer.writei32(b, 0, id)
	pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
	for i, v in S.blips do
		if v == id then
			table.remove(S.blips, i)
			break
		end
	end
end

local function clear_blips()
	for _, id in S.blips do
		local b = buffer.create(4)
		buffer.writei32(b, 0, id)
		pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
	end
	S.blips = {}
	Icons.x.markers = {}
end

-- ============================================================================
-- Async spawn helpers (pattern from contractor_crew.luau): VISE::_CREATE_* only
-- QUEUES the entity; it appears a few seconds later and is then found by position.
-- ============================================================================
local function delete_entity(h: string?)
	if h == nil or not valid(h) then
		return
	end
	pcall(vise.native.call, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	local b = buffer.create(16)
	buffer.writestring(b, 0, h)
	pcall(vise.native.call, "ENTITY::DELETE_ENTITY", "buf->", b)
end

local PARK_DEPTH = 120.0 -- deeper than any search radius, so parked things never block a search

-- Out of sight: 120 m under where it stood, frozen and invisible. Peds are kept ALIVE and
-- invincible: killing the motel gang made the game send replacements every few seconds.
local function park(h: string, isPed: boolean, ours: boolean)
	local info = S.hiddenInfo[h]
	if info == nil then
		local x, y, z = coords(h)
		if x == nil then
			return
		end
		info = { x = x, y = y, z = z, ped = isPed, ours = ours }
		S.hiddenInfo[h] = info
		table.insert(S.hidden, h)
	elseif ours then
		info.ours = true
	end
	local hi = info :: HiddenInfo
	if isPed then
		pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", h, true)
	end
	pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, hi.x, hi.y, hi.z - PARK_DEPTH, false, false, false, 0.0)
	pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
	pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
end

-- Delete; if the game refuses, park it. Returns true when it is really gone.
local function remove_entity(h: string?, isPed: boolean, ours: boolean): boolean
	if h == nil or not valid(h) then
		return true
	end
	delete_entity(h)
	if not valid(h) then
		return true
	end
	park(h, isPed, ours)
	return false
end

-- Match over: our own leftovers stay gone (deleted, or parked for good); the game's own
-- peds/vehicles go back where they stood.
local function restore_hidden()
	local keep: { string } = {}
	local back = 0
	for _, h in S.hidden do
		local info = S.hiddenInfo[h]
		if valid(h) then
			if info == nil or info.ours then
				delete_entity(h)
				if valid(h) then
					table.insert(keep, h) -- stays parked (never dropped back into the world)
				end
			else
				pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, info.x, info.y, info.z, false, false, false, 0.0)
				pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
				pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
				if info.ped then
					pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", h, false)
				end
				back += 1
			end
		end
	end
	local newInfo: { [string]: HiddenInfo } = {}
	for _, h in keep do
		newInfo[h] = S.hiddenInfo[h]
	end
	S.hidden = keep
	S.hiddenInfo = newInfo
	dbg(string.format("restore: %d world entities given back, %d of ours stay parked", back, #keep))
end

local FIND_RADIUS = 6.0
local FIND_WAIT = 14.0
local LOOK_EVERY = 0.25

type Pending = { bot: Bot, model: string, x: number, y: number, z: number, t: number, nextLook: number }
local pending: { Pending } = {}

local function claimed_set(): { [string]: boolean }
	local c: { [string]: boolean } = {}
	for _, b in S.bots do
		if b.handle ~= nil then
			c[b.handle] = true
		end
	end
	for _, car in S.policeCars do
		c[car] = true
	end
	for _, car in S.raiderCars do
		c[car] = true
	end
	for _, car in Icons.x.block.cars do
		c[car] = true
	end
	if S.heli ~= nil then
		c[S.heli] = true
	end
	return c
end

local function find_ped_near(x: number, y: number, z: number, claimed: { [string]: boolean }, model: string): string?
	local out = buffer.create(16)
	local ok, found = N(
		"PED::GET_CLOSEST_PED",
		"v3,f32,b,b,buf,b,b,b,b->b",
		x,
		y,
		z,
		FIND_RADIUS,
		true,
		true,
		out,
		false,
		false,
		false,
		false
	)
	if ok and found == true then
		local h = buffer.readstring(out, 0, 16)
		if valid(h) and not claimed[h] and h ~= player_ped() then
			local okm, mv = N("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
			if okm and model_key(mv) == model then
				return h
			end
		end
	end
	return nil
end

type VSlot = { x: number, y: number, z: number, t: number, nextLook: number, tries: number, failed: boolean }
local vslots: { [string]: VSlot } = {}
-- Creations the game refused (VISE gave back something other than 1): asked again a little later.
local CREATE_TRIES = 5
local vrefused: { [string]: { n: number, at: number } } = {}
local V_FLAGS = { 0, 0x7000, 0x2, 0x40, 0x42, 0x1000, 0x1002, 0x1040, 0x1042 } -- 0x1000 = helicopters

-- Every GET_CLOSEST_VEHICLE goes through here. The game's lookup reads each nearby vehicle's data with no
-- null check (disassembly: [vehicle+0x9c] -> object -> [+8]), so a vehicle the game is half-way through
-- deleting faults it, and a few faults in a row brought the game down (3 crashes, each just after the area
-- clear at a round change). So: no lookups while S.vlookPause is ahead (set by every area clear), and after
-- one fault none for 30 s. ok=false (paused or faulted) means "try again later", never "nothing there".
-- (Kept on the Icons table: the main chunk is at Luau's 200-local limit.)
function Icons.closest_vehicle(x: number, y: number, z: number, r: number, model: string, flag: number): (boolean, any)
	if S.clock < S.vlookPause then
		return false, nil
	end
	local ok, v = N("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", x, y, z, r, model, flag)
	if not ok then
		S.vlookPause = S.clock + 30.0
		S.vlookFaults += 1
		dbg(string.format("vehicle lookup failed (%s): no vehicle lookups for 30 s", tostring(v)))
	end
	return ok, v
end

-- Pitch and roll in degrees.
function Icons.tilt(v: string): (number, number)
	local ok, pitch, roll = N("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", v, 2)
	if ok and type(pitch) == "number" and type(roll) == "number" then
		return math.deg(pitch), math.deg(roll)
	end
	return 0.0, 0.0
end

-- How high a vehicle's middle is above the ground under it (a getaway car on its wheels: 0.6 m;
-- nil when the ground can't be read). IS_VEHICLE_ON_ALL_WHEELS says yes to a car hanging in the air.
function Icons.height(v: string): number?
	local x, y, z = coords(v)
	if x == nil then
		return nil
	end
	local gz, hit = WorldNav.resolve_ground_z(x, y, z, z, { fallback_heights = {}, use_approx_fallback = false })
	return if hit then z - gz else nil
end

-- A vehicle upright, facing hd (radians), its wheels at ground height. The game runs no physics on a
-- car far from the player, so it must be right already; Icons.settle lets it sink in once you are near.
-- (SET_VEHICLE_ON_GROUND_PROPERLY right after the storage left cars tilted and asleep in the air.)
function Icons.on_wheels(v: string, x: number, y: number, z: number, hd: number)
	local gz, hit = WorldNav.resolve_ground_z(x, y, z, z, { fallback_heights = {}, use_approx_fallback = false })
	pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", v, false)
	pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", v, x, y, if hit then gz + 0.03 else z, false, false, false, 0.0)
	pcall(N, "ENTITY::SET_ENTITY_HEADING", "h,f32->", v, hd % (2.0 * math.pi))
	pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", v, 0.0, 0.0, -1.0)
end

-- Getaway cars you come near (40 m) for the first time: a push down wakes their physics.
function Icons.settle(v: string)
	local me = player_ped()
	if me == nil or Icons.carNear[v] then
		return
	end
	local px, py = coords(me)
	local x, y = coords(v)
	if px ~= nil and x ~= nil and dist2d(px, py, x, y) < 40.0 then
		Icons.carNear[v] = true
		pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", v, 0.0, 0.0, -1.0)
	end
end

-- An object let go: it falls on whatever is under it (the push wakes it).
function Icons.let_fall(h: string)
	pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
	pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, -1.0)
end

-- Call every tick until it returns the vehicle handle (nil while loading/pending).
-- Set by the vehicle pool below: a kept vehicle of this model put on the spot (nil when none).
type VpoolMade = (string, string) -> ()
type VpoolTake = (string, number, number, number, number) -> string?
-- Diagnostics: who/what of the game's own is still at the base (logged each round).
local census: { past: { [string]: boolean }, peds: ((string) -> ())?, goods: ((string) -> ())?, tick: (() -> ())?, last: number, oldLeft: number } = { past = {}, last = -1, oldLeft = 0 }
local vpoolHook: { made: VpoolMade?, take: VpoolTake?, ret: ((string?) -> boolean)?, tick: ((string?) -> ())?, centres: (() -> { { number } })? } = {}
-- Ours (a getaway car, the heli, a police car) back into the pool: true when it went.
local function return_vehicle(v: string?): boolean
	local f = vpoolHook.ret
	return f ~= nil and f(v)
end

local function get_vehicle(key: string, model: string, x: number, y: number, z: number, heading: number): string?
	local slot = vslots[key]
	if slot == nil then
		local take = vpoolHook.take
		local kept = if take ~= nil then take(model, x, y, z, heading) else nil
		if kept ~= nil then
			dbg(string.format("vehicle %s: a kept one put back on its spot", key))
			return kept
		end
		local rf = vrefused[key]
		if rf ~= nil and S.clock < rf.at then
			return nil -- refused a moment ago: wait before asking again
		end
		pcall(N, "STREAMING::REQUEST_MODEL", "u64->", model)
		if not ask("STREAMING::HAS_MODEL_LOADED", "u64->b", model) then
			return nil
		end
		allow_spawn(model)
		local ok, r = N("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", model, x, y, z, math.rad(heading))
		local accepted = ok and r == 1
		local n = if rf ~= nil then rf.n + 1 else 1
		dbg(string.format("create vehicle %s at %.0f,%.0f,%.0f -> ok=%s r=%s%s", key, x, y, z, tostring(ok), tostring(r),
			if accepted then "" else string.format(" (refused %d/%d)", n, CREATE_TRIES)))
		if not accepted and n < CREATE_TRIES then
			vrefused[key] = { n = n, at = S.clock + 2.0 }
			return nil
		end
		vslots[key] = { x = x, y = y, z = z, t = S.clock, nextLook = 0.0, tries = 0, failed = not accepted }
		return nil
	end
	if slot.failed or S.clock < slot.nextLook then
		return nil
	end
	if S.clock < S.vlookPause then
		slot.t = S.clock -- lookups paused: the find window starts again afterwards
		return nil
	end
	slot.nextLook = S.clock + LOOK_EVERY
	slot.tries += 1
	local claimed = claimed_set()
	local flag = V_FLAGS[(slot.tries % #V_FLAGS) + 1]
	-- Every other look asks for any model (0) and checks the model itself.
	local want = if slot.tries % 2 == 0 then model else "0x0000000000000000"
	local ok, v = Icons.closest_vehicle(slot.x, slot.y, slot.z, 25.0, want, flag)
	if not ok then
		return nil
	end
	local okm, mv = N("ENTITY::GET_ENTITY_MODEL", "h->u64", v)
	if ok and valid(v) and not claimed[v] and okm and model_key(mv) == model_key(model) then
		pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", v, true, true)
		pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", v, true)
		pcall(N, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", model)
		dbg(string.format("vehicle %s found after %.1fs (flag 0x%X)", key, S.clock - slot.t, flag))
		local made = vpoolHook.made
		if made ~= nil then
			made(v, model)
		end
		return v
	end
	if S.clock - slot.t > FIND_WAIT then
		slot.failed = true
		dbg(string.format("vehicle %s NOT found after %d looks", key, slot.tries))
	end
	return nil
end

local function vehicle_failed(key: string): boolean
	local slot = vslots[key]
	return slot ~= nil and slot.failed
end

-- ============================================================================
-- Teams, relationship groups, roster  (chunk 3)
-- ============================================================================
local MODEL_POLICE_CAR = "0x006FB8715D528CAE" -- vise-validate: model-hash buffalo6 (Police Buffalo, the modern sedan; Kerosene vehicles list)
local MODEL_HELI = "0x964E35F77D2E6F77" -- vise-validate: model-hash buzzard (Kerosene vehicles list)
local MODEL_RAIDER_CAR = "0xAFB9906D03F76A66" -- vise-validate: model-hash minivan (the Sojourn van; the whole raider team must fit)
-- Vehicles this mod spawns: never given back to the game when a match ends.
local OUR_VEHICLES: { [string]: boolean } = { [MODEL_POLICE_CAR] = true, [Icons.SUV] = true, [MODEL_HELI] = true, [MODEL_RAIDER_CAR] = true }

local REL_COMPANION, REL_HATE, REL_NEUTRAL = 0, 5, 3

local function hash32(name: string): number
	local ok, h = pcall(vise.joaat, name)
	return (ok and type(h) == "number") and h or 0
end

-- One real group per TEAM (A, B, police): roles swap every round, teams never do, so a team's
-- friends and enemies stay the same all match. The game only knows groups made with
-- ADD_RELATIONSHIP_GROUP (u32 name hash, out u32) -> bool (layout read from its handler, tested
-- live): putting a ped in a group it never made silently does nothing, which is why the old
-- made-up groups never took and teammates kept the game's own feelings about the player.
local function setup_relationships()
	local grp: { [string]: number } = {}
	for _, t in { "A", "B", "P" } do
		local name = hash32("THRAXA_TEAM_" .. t)
		local out = buffer.create(8)
		local ok, made = N("PED::ADD_RELATIONSHIP_GROUP", "u32,buf->b", name, out)
		local g = buffer.readu32(out, 0)
		if not (ok and made == true and g ~= 0) then
			dbg(string.format("relationship group %s not made (%s %s): using the name hash", t, tostring(ok), tostring(made)))
			g = name
		end
		grp[t] = g
	end
	S.relG = grp[S.guardTeam] or grp.A
	S.relR = grp[S.raiderTeam] or grp.B
	S.relP = grp.P
	local a, b, p = grp.A, grp.B, grp.P
	for _, pair in { { a, b }, { a, p }, { b, p }, { b, a }, { p, a }, { p, b } } do
		pcall(N, "PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", REL_HATE, pair[1], pair[2])
	end
	for _, g in { a, b, p } do
		pcall(N, "PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", REL_COMPANION, g, g)
	end
	-- The player is a team slot: remember their own group so it can be restored on stop.
	local me = player_ped()
	if me ~= nil and S.origGroup == 0 then
		local ok, pg = N("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", me)
		if ok and type(pg) == "number" then
			S.origGroup = pg
		end
	end
end

local function bot_role(b: Bot): string
	if b.team == "P" then
		return "police"
	end
	return if b.team == S.guardTeam then "guard" else "raider"
end

local function group_of(role: string): number
	if role == "guard" then
		return S.relG
	elseif role == "raider" then
		return S.relR
	end
	return S.relP
end

local function circle_point(cx: number, cy: number, radius: number, deg: number): (number, number)
	local a = math.rad(deg)
	return cx + math.cos(a) * radius, cy + math.sin(a) * radius
end

-- Ground height at the motel: the player's z if standing nearby, otherwise a guess.
local function base_z(): number
	local m = CFG.MOTEL
	if m.z ~= 0.0 then
		return m.z
	end
	local me = player_ped()
	if me ~= nil then
		local x, y, z = coords(me)
		if x ~= nil and z ~= nil and dist2d(x, y, m.x, m.y) < 800.0 then
			return z
		end
	end
	return 4.0
end

local function build_roster()
	S.bots = {}
	for _, team in { "A", "B", "P" } do
		for i = 1, 5 do
			S.bots[#S.bots + 1] = {
				team = team,
				idx = i,
				handle = nil,
				veh = nil,
				bag = 0,
				bags = 0,
				takeT = 0.0,
				spawn = { x = 0.0, y = 0.0, z = 0.0 },
				escaped = false,
				dead = false,
				health = -1,
				entered = false,
				isPlayer = Icons.x.is_you(team, i),
				blip = nil,
				target = nil,
				last = nil,
			}
		end
	end
	if S.lootTest then -- loot practice: only you
		local mine = {}
		for _, b in S.bots do
			if b.isPlayer then
				table.insert(mine, b)
			end
		end
		S.bots = mine
	end
end

-- ---- Spawn marks: the player stands on a spot and saves it per team (persisted) ----

do
-- ---- Vehicle pool --------------------------------------------------------------------------
-- The game never lets us delete a vehicle we made, and after ~100 made in one game session it
-- refuses to make any more (every round used to make new getaway cars, a heli and police
-- cars). So each one is made once and kept: at the end of a round it is stashed (frozen and
-- hidden under the base), and the next round takes it back out, repaired, onto its mark.
-- The list is kept in storage, so a reloaded script finds its vehicles again.
local VPOOL_STORE = "vehicle_pool"
local STASH_DEPTH = 140.0 -- under the base: deeper than every search around the base
local vspare: { [string]: { string } } = {} -- model key -> stashed vehicles waiting for a round
local vinuse: { [string]: string } = {} -- handle -> model key (out on a mark this round)
local vstashed: { [string]: boolean } = {}
-- Just put out: watched a while, because the game may snap a vehicle that sat under the world
-- back to where it last stood (that piled up old getaway cars on one mark). A jump no car can
-- drive in one tick puts it straight back on its spot.
type VWatch = { x: number, y: number, z: number, hd: number, lx: number, ly: number, untilT: number }
local vwatch: { [string]: VWatch } = {}

local function hex_of(h: string): string
	return string.format(string.rep("%02x", 16), string.byte(h, 1, 16))
end

local function bin_of(x: string): string?
	if #x ~= 32 or not string.match(x, "^%x+$") then
		return nil
	end
	local t: { number } = table.create(16, 0)
	for i = 1, 16 do
		t[i] = tonumber(string.sub(x, i * 2 - 1, i * 2), 16) :: number
	end
	return string.char(table.unpack(t))
end

local function vehicle_model(v: string): string?
	local ok, m = N("ENTITY::GET_ENTITY_MODEL", "h->u64", v)
	return if ok then model_key(m) else nil
end

local function our_vehicle_model(v: string): string?
	local mk = vehicle_model(v)
	if mk ~= nil and (mk == model_key(MODEL_POLICE_CAR) or mk == model_key(Icons.SUV) or mk == model_key(MODEL_HELI) or mk == model_key(MODEL_RAIDER_CAR)) then
		return mk
	end
	return nil
end

local vdirty = false
local vsaveAt = 0.0

local function vpool_write()
	local list: { { h: string, m: string } } = {}
	for mk, l in vspare do
		for _, h in l do
			table.insert(list, { h = hex_of(h), m = mk })
		end
	end
	for h, mk in vinuse do
		table.insert(list, { h = hex_of(h), m = mk })
	end
	pcall(vise.storage.set, VPOOL_STORE, list)
	vdirty = false
end

local function vpool_save()
	vdirty = true
end

local function pooled(v: string): boolean
	return vstashed[v] == true or vinuse[v] ~= nil
end

-- Frozen, hidden and unbreakable under the base. False when the game would not move it.
local function stash_vehicle(v: string, mk: string): boolean
	local m = CFG.MOTEL
	local n = 0
	for _, l in vspare do
		n += #l
	end
	local sx, sy, sz = m.x + (n % 6) * 8.0, m.y + math.floor(n / 6) * 8.0, base_z() - STASH_DEPTH
	pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", v, true, true)
	pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", v, 0.0, 0.0, 0.0)
	pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", v, sx, sy, sz, false, false, false, 0.0)
	pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", v, true)
	pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", v, false)
	pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", v, true)
	local _, _, z = coords(v)
	vinuse[v] = nil
	vwatch[v] = nil
	if type(z) ~= "number" or math.abs(z - sz) > 5.0 then
		vstashed[v] = nil
		dbg(string.format("pool: a %s would not move (z %s)", mk, tostring(z)))
		vpool_save()
		return false
	end
	if not vstashed[v] then
		vstashed[v] = true
		vspare[mk] = vspare[mk] or {}
		table.insert(vspare[mk], v)
	end
	vpool_save()
	return true
end

-- A stashed one of this model, out on (x, y, z), repaired. Nil when none is left.
local function unstash_vehicle(model: string, x: number, y: number, z: number, heading: number): string?
	local mk = model_key(model)
	if mk == nil then
		return nil
	end
	local l = vspare[mk]
	while l ~= nil and #l > 0 do
		local v = table.remove(l, 1) :: string
		vstashed[v] = nil
		if valid(v) and vehicle_model(v) == mk then
			pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", v, true, true) -- ours: the game must not tidy it away
			pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", v, x, y, z, false, false, false, 0.0)
			pcall(N, "ENTITY::SET_ENTITY_HEADING", "h,f32->", v, math.rad(heading % 360.0)) -- radians: degrees are ignored
			pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", v, false)
			pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", v, true)
			pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", v, false)
			pcall(N, "VEHICLE::SET_VEHICLE_FIXED", "h->", v)
			pcall(N, "VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", v, 1000.0)
			pcall(N, "VEHICLE::SET_VEHICLE_BODY_HEALTH", "h,f32->", v, 1000.0)
			pcall(N, "VEHICLE::SET_VEHICLE_PETROL_TANK_HEALTH", "h,f32->", v, 1000.0)
			pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", v, 0.0, 0.0, 0.0)
			if mk ~= model_key(MODEL_HELI) then
				pcall(N, "VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", v, true, 0, true)
			end
			local vx, vy, vz = coords(v)
			if vx ~= nil and math.abs(vx - x) < 4.0 and math.abs(vy - y) < 4.0 and type(vz) == "number" and math.abs(vz - z) < 6.0 then
				vinuse[v] = mk
				if mk ~= model_key(MODEL_POLICE_CAR) and mk ~= model_key(Icons.SUV) then -- police cars are moved along car 1's trail on purpose
					vwatch[v] = { x = x, y = y, z = z, hd = heading, lx = vx, ly = vy, untilT = S.clock + 20.0 }
				end
				vpool_save()
				return v
			end
			dbg(string.format("pool: a stashed %s would not come back out (at %.0f,%.0f,%s); dropped", mk, vx or 0, vy or 0, tostring(vz)))
		end
	end
	vpool_save()
	return nil
end

-- End of a round (or a stray found by a sweep): ours go back to the stash, kept for reuse.
-- True when it was one of ours and is stashed now.
local function return_vehicle(v: string?): boolean
	if v == nil or not valid(v) then
		return false
	end
	local mk = our_vehicle_model(v)
	if mk == nil then
		return false
	end
	return stash_vehicle(v, mk)
end

vpoolHook.take = unstash_vehicle
vpoolHook.ret = return_vehicle
vpoolHook.made = function(v: string, model: string): ()
	local mk = model_key(model)
	if mk ~= nil then
		vinuse[v] = mk
		vpool_save()
	end
end

-- Script start: the vehicles kept in storage, and strays of our models around the base, the
-- roof, the police start and the car marks (an older version left them there), all stashed.
-- Script start, a little per tick (it is a lot of searching): the vehicles kept in storage, then
-- strays of our models around the base, the roof, the police start and each car mark (an older
-- version left them there), all stashed. Afterwards it only writes the list when it changed.
local vload = { step = 0, kept = 0, strays = 0, stuck = 0, centres = {} :: { { number } }, seen = {} :: { [string]: boolean } }
vpoolHook.tick = function(mine: string?)
	for v, w in vwatch do
		if S.clock > w.untilT or vinuse[v] == nil or not valid(v) then
			vwatch[v] = nil
		else
			local vx, vy = coords(v)
			if vx ~= nil then
				if math.abs(vx - w.lx) + math.abs(vy - w.ly) > 15.0 and v ~= mine then
					pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", v, w.x, w.y, w.z, false, false, false, 0.0)
					pcall(N, "ENTITY::SET_ENTITY_HEADING", "h,f32->", v, math.rad(w.hd % 360.0))
					pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", v, 0.0, 0.0, 0.0)
					dbg(string.format("pool: a kept vehicle jumped to %.0f,%.0f; put back on %.0f,%.0f", vx, vy, w.x, w.y))
					w.lx, w.ly = w.x, w.y
				else
					w.lx, w.ly = vx, vy
				end
			end
		end
	end
	if vload.step < 0 then
		if vdirty and S.clock >= vsaveAt then
			vsaveAt = S.clock + 1.0
			vpool_write()
		end
		return
	end
	if vload.step == 0 then
		local ok, saved = pcall(vise.storage.get, VPOOL_STORE)
		if ok and type(saved) == "table" then
			for _, e in saved :: { any } do
				local h = if type(e) == "table" and type(e.h) == "string" then bin_of(e.h) else nil
				if h ~= nil and h ~= mine and valid(h) and not pooled(h) then
					local mk = our_vehicle_model(h)
					if mk ~= nil and stash_vehicle(h, mk) then
						vload.kept += 1
					end
				end
			end
		end
		local cf = vpoolHook.centres
		vload.centres = if cf ~= nil then cf() else {}
		vload.step = 1
		return
	end
	-- one centre and one model per tick
	if S.clock < S.vlookPause then
		return
	end
	local ci = math.floor((vload.step - 1) / 4) + 1
	local c = vload.centres[ci]
	if c ~= nil then
		local mdl = ({ MODEL_POLICE_CAR, Icons.SUV, MODEL_HELI, MODEL_RAIDER_CAR })[((vload.step - 1) % 4) + 1]
		for _, flag in V_FLAGS do
			for _ = 1, 12 do
				local okv, v = Icons.closest_vehicle(c[1], c[2], c[3], c[4], mdl, flag)
				if not okv then
					return -- paused or faulted: this centre and model again later
				end
				if not valid(v) or v == mine or vload.seen[v] or pooled(v) then
					break
				end
				vload.seen[v] = true
				local mk = our_vehicle_model(v)
				if mk ~= nil and stash_vehicle(v, mk) then
					vload.strays += 1
				else
					vload.stuck += 1
					break
				end
			end
		end
		vload.step += 1
		return
	end
	local n = 0
	for _, l in vspare do
		n += #l
	end
	dbg(string.format("pool: %d kept from before, %d strays stashed, %d would not move; %d ready", vload.kept, vload.strays, vload.stuck, n))
	vload.step = -1
	vload.seen = {}
end
end

type Spot = { x: number, y: number, z: number, h: number? }
-- "car" = raiders' getaway cars (up to 3 spots, heading kept; a 4th mark replaces the oldest);
-- "building" = the motel outline: walk around the outer walls on the ground floor and save each
-- corner in order (the zone joins them in that order).
local MARK_ROLES = { "raider", "police", "guard", "heli", "car", "building", "loot", "roadblock", "spikes", "prepzone", "floor1", "floor2", "floor3" }
local SINGLE_MARK: { [string]: boolean } = { heli = true }
local MARK_CAP: { [string]: number } = { car = CFG.RAIDER_CARS, roadblock = CFG.ROADBLOCKS, spikes = CFG.SPIKE_TRAPS }
local marks: { [string]: { Spot } } = { raider = {}, police = {}, guard = {}, heli = {}, car = {}, building = {}, loot = {}, roadblock = {}, spikes = {}, prepzone = {}, floor1 = {}, floor2 = {}, floor3 = {} }
local markRole = 1

local function load_marks()
	local ok, saved = pcall(vise.storage.get, "spawn_marks")
	if ok and type(saved) == "table" then
		for _, role in MARK_ROLES do
			local list = (saved :: any)[role]
			if type(list) == "table" then
				marks[role] = {}
				for _, p in list do
					if type(p) == "table" and type(p.x) == "number" and type(p.y) == "number" and type(p.z) == "number" then
						local hd: number? = if type(p.h) == "number" then p.h else nil
						table.insert(marks[role], { x = p.x, y = p.y, z = p.z, h = hd })
					end
				end
			end
		end
	end
end

local function save_marks()
	pcall(vise.storage.set, "spawn_marks", marks)
end

local function mark_here()
	local me = player_ped()
	if me == nil then
		return
	end
	local x, y, z = coords(me)
	if x == nil then
		return
	end
	local role = MARK_ROLES[markRole]
	if Icons.x.OUTLINE[role] then
		-- The corner is where your crosshair hits (aim at the outer corner of the wall); your own
		-- height is kept (the ground floor). Nothing hit within 60 m: where you stand.
		local ax, ay = Icons.aim()
		if ax ~= nil then
			x, y = ax, ay
		end
	end
	if SINGLE_MARK[role] then
		marks[role] = {} -- a single spot
	end
	local cap = MARK_CAP[role]
	if cap ~= nil and #marks[role] >= cap then
		table.remove(marks[role], 1) -- keep the newest `cap` spots
	end
	local okh, hd = N("ENTITY::GET_ENTITY_HEADING", "h->f32", me)
	local heading: number? = if okh and type(hd) == "number" then hd else nil
	table.insert(marks[role], { x = x, y = y, z = z, h = heading })
	save_marks()
	S.roundTag = string.format("Saved %s %s #%d", role, if Icons.x.OUTLINE[role] then "corner " .. Icons.letter(#marks[role]) else "spawn", #marks[role])
	dbg(string.format("MARK %s #%d %.2f,%.2f,%.2f h=%s", role, #marks[role], x, y, z, tostring(heading)))
end

-- Corner names: A, B, C ... Z, then A2, B2 ...
function Icons.letter(i: number): string
	local l = string.char(65 + (i - 1) % 26)
	return if i > 26 then l .. tostring((i - 1) // 26 + 1) else l
end

-- The point your crosshair is on (the game's ray from the camera, 60 m, you left out).
local rayBufs = { hit = buffer.create(8), at = buffer.create(32), n = buffer.create(32), e = buffer.create(32) }
function Icons.aim(): (number?, number, number)
	local okc, cx, cy, cz = N("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
	local okr, rx, _, rz = N("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
	if not okc or not okr or type(cx) ~= "number" or type(rx) ~= "number" then
		return nil, 0.0, 0.0
	end
	local pitch, yaw = rx, rz -- GTA VI gives the camera rotation in radians (measured in-game), not degrees
	local dx, dy, dz = -math.sin(yaw) * math.cos(pitch), math.cos(yaw) * math.cos(pitch), math.sin(pitch)
	local me = player_ped() or string.rep("\0", 16)
	local ok, id = N("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,u32,h,u32->i32",
		cx, cy, cz, cx + dx * 60.0, cy + dy * 60.0, cz + dz * 60.0, 0xFFFFFFFF, me, 0)
	if not ok or type(id) ~= "number" or id == 0 then
		return nil, 0.0, 0.0
	end
	buffer.writei32(rayBufs.hit, 0, 0)
	local ok2, st = N("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", id, rayBufs.hit, rayBufs.at, rayBufs.n, rayBufs.e, false)
	if not ok2 or st ~= 2 or buffer.readi32(rayBufs.hit, 0) == 0 then
		return nil, 0.0, 0.0
	end
	return buffer.readf32(rayBufs.at, 0), buffer.readf32(rayBufs.at, 4), buffer.readf32(rayBufs.at, 8)
end

-- Hold Y (no match on) and shoot a corner: the spot your crosshair is on becomes the next building
-- corner (your own height is kept, as with 9). One corner per trigger pull: a burst counts once.
-- Pressing Y switches the marking to the building (lines, map, - takes back the last).
-- A marking shot does not bring the police: the wanted level is cleared for 8 s after it.
function Icons.shot_tick()
	local sh = Icons.shot
	local me = player_ped()
	if S.active or me == nil then
		sh.yWas = false
		return
	end
	if S.clock < sh.calm then
		pcall(N, "PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", me)
	end
	local yDown = S.clock < sh.fakeUntil or vise.input.is_down("Y")
	if yDown and not sh.yWas and not Icons.x.OUTLINE[MARK_ROLES[markRole]] then
		markRole = table.find(MARK_ROLES, "building") or markRole
		S.roundTag = "Building marking: hold Y and shoot a corner (each shot = the next corner). / takes back the last"
	end
	sh.yWas = yDown
	local fired = yDown and (sh.fakeShot or ask("PED::IS_PED_SHOOTING", "h->b", me)
		or (vise.input.just_pressed("LMB") and ask("WEAPON::IS_PED_ARMED", "h,i32->b", me, 4)))
	sh.fakeShot = false
	if not fired then
		return
	end
	local fresh = S.clock - sh.last > 0.35
	sh.last = S.clock
	if not fresh then
		return
	end
	sh.calm = S.clock + 8.0
	local ax, ay = Icons.aim()
	local _, _, z = coords(me)
	if ax == nil or z == nil then
		S.roundTag = "Shot not marked: nothing hit within 60 m. Aim at the wall corner"
		return
	end
	local role = MARK_ROLES[markRole]
	local poly = marks[role]
	table.insert(poly, { x = ax, y = ay, z = z, h = nil })
	save_marks()
	S.roundTag = string.format("Saved %s corner %s from your shot (#%d)", role, Icons.letter(#poly), #poly)
	dbg(string.format("MARK %s #%d %.2f,%.2f,%.2f from a shot", role, #poly, ax, ay, z))
end

-- While marking the building (and no match is on):
--  * in the world: the outline as lines A->B->C->... (cyan) and the closing side back to A (orange),
--    a letter over each corner, and a magenta line from the last corner to your crosshair;
--  * on the map and radar: a "+" on each corner and dots along every side;
--  * from the map: put a waypoint where the next corner goes; it is saved as the next corner and
--    the waypoint is cleared, so you can click the corners one after another.
function Icons.mark_tick()
	local pv = Icons.prev
	local role = MARK_ROLES[markRole]
	local want = not S.active and Icons.x.OUTLINE[role] == true
	local function drop_map()
		for _, id in pv.corners do
			remove_blip(id)
		end
		for _, id in pv.dots do
			remove_blip(id)
		end
		pv.corners, pv.dots = {}, {}
	end
	if not want then
		if pv.on then
			drop_map()
			if pv.aim ~= nil then
				remove_blip(pv.aim :: number)
			end
			pv.aim, pv.n, pv.on, pv.sig, pv.ax = nil, -1, false, "", nil
		end
		return
	end
	if not pv.on then
		pv.on = true
		-- A waypoint already on the map when marking starts is not a corner.
		if ask("MAP::IS_WAYPOINT_ACTIVE", "->b") then
			pcall(N, "MAP::SET_WAYPOINT_OFF", "->")
		end
	end
	local poly = marks[role]
	-- A waypoint put on the map = the next corner.
	if ask("MAP::IS_WAYPOINT_ACTIVE", "->b") then
		local okw, wx, wy = N("MAP::_GET_WAYPOINT_COORDS", "->v3")
		pcall(N, "MAP::SET_WAYPOINT_OFF", "->")
		if okw and type(wx) == "number" and type(wy) == "number" and (wx ~= 0.0 or wy ~= 0.0) then
			local last = poly[#poly]
			local z = if last ~= nil then last.z else 0.0
			if last == nil then
				local me = player_ped()
				local _, _, mz = coords(me)
				z = if type(mz) == "number" then mz else CFG.MOTEL.z
			end
			table.insert(poly, { x = wx, y = wy, z = z, h = nil })
			save_marks()
			S.roundTag = string.format("Saved %s corner %s from the map (#%d)", role, Icons.letter(#poly), #poly)
			dbg(string.format("MARK %s #%d %.2f,%.2f,%.2f from the map waypoint", role, #poly, wx, wy, z))
		end
	end
	local n = #poly
	-- Map: corners and dots, rebuilt when the outline changes.
	local sig = role .. tostring(n)
	if n > 0 then
		sig ..= string.format(":%.1f,%.1f", poly[n].x, poly[n].y)
	end
	if pv.sig ~= sig then
		pv.sig = sig
		drop_map()
		local perim = 0.0
		for i = 1, n do
			local a, b = poly[i], poly[(i % n) + 1]
			perim += dist2d(a.x, a.y, b.x, b.y)
		end
		local spacing = math.max(3.0, perim / 60.0) -- at most ~60 dots
		for i = 1, n do
			local a = poly[i]
			local id = add_blip_at(a.x, a.y, a.z, COL.WHITE, 0.7, "corner")
			if id ~= nil then
				table.insert(pv.corners, id)
			end
			if n >= 2 and (i < n or n >= 3) then
				local b = poly[(i % n) + 1]
				local len = dist2d(a.x, a.y, b.x, b.y)
				local kind = if i == n then "close" else "line"
				local k = 1
				while k * spacing < len - 0.5 do
					local t = k * spacing / len
					local did = add_blip_at(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z, COL.WHITE, 0.3, kind)
					if did ~= nil then
						table.insert(pv.dots, did)
					end
					k += 1
				end
			end
		end
		pv.n = n
	end
	-- World: lines every frame (the overlay draws what is queued this tick).
	local dd = Icons.dd
	for i = 1, n do
		local a = poly[i]
		local az = a.z - 1.0 + 0.05
		pcall(dd.line, { a.x, a.y, az }, { a.x, a.y, az + 3.0 }, { color = "white", thickness = 2 })
		pcall(dd.text, { a.x, a.y, az + 3.3 }, Icons.letter(i), { color = "white" })
		if n >= 2 and (i < n or n >= 3) then
			local b = poly[(i % n) + 1]
			local bz = b.z - 1.0 + 0.05
			local col = if i == n then "orange" else "cyan"
			pcall(dd.line, { a.x, a.y, az }, { b.x, b.y, bz }, { color = col, thickness = 3 })
			pcall(dd.line, { a.x, a.y, az + 3.0 }, { b.x, b.y, bz + 3.0 }, { color = col, thickness = 2 })
		end
	end
	if S.clock - pv.t >= 0.1 then
		pv.t = S.clock
		local ax, ay, az = Icons.aim()
		pv.ax, pv.ay, pv.az = ax, ay, az
		if ax == nil then
			if pv.aim ~= nil then
				remove_blip(pv.aim :: number)
				pv.aim = nil
			end
		elseif pv.aim == nil then
			pv.aim = add_blip_at(ax, ay, az, COL.RED, 0.8, "aim")
		else
			pcall(N, "MAP::SET_BLIP_COORDS", "i32,v3->", pv.aim, ax, ay, az)
		end
	end
	local ax = pv.ax
	if ax ~= nil and n >= 1 then
		local last = poly[n]
		pcall(dd.line, { last.x, last.y, last.z - 1.0 + 0.05 }, { ax, pv.ay, pv.az }, { color = "magenta", thickness = 2 })
		pcall(dd.text, { ax, pv.ay, pv.az + 0.4 }, Icons.letter(n + 1), { color = "magenta" })
	end
end

-- ---- Building outline (marked corners) -> lock-in zone and guard floors ----
local function bldg_ready(): boolean
	return #marks.building >= 3
end

local function bldg_ground_z(): number
	local z = math.huge
	for _, p in marks.building do
		z = math.min(z, p.z)
	end
	return z
end

local function bldg_roof_z(): number
	if #marks.heli > 0 then
		return marks.heli[1].z
	end
	local z = -math.huge
	for _, p in marks.building do
		z = math.max(z, p.z)
	end
	return z
end

local function seg_dist(px: number, py: number, ax: number, ay: number, bx: number, by: number): number
	local dx, dy = bx - ax, by - ay
	local l2 = dx * dx + dy * dy
	local t = if l2 > 0 then math.clamp(((px - ax) * dx + (py - ay) * dy) / l2, 0, 1) else 0
	return dist2d(px, py, ax + t * dx, ay + t * dy)
end

-- The marked corners joined in the order they were walked (wings and notches keep their shape).
-- A point within 0.5 m of the one before it is a double tap and is skipped.
local polyCache: { Spot } = {}
local polyN = -1
local function bldg_poly(): { Spot }
	if polyN == #marks.building then
		return polyCache
	end
	polyCache = {}
	for _, p in marks.building do
		local last = polyCache[#polyCache]
		if last == nil or dist2d(p.x, p.y, last.x, last.y) >= 0.5 then
			table.insert(polyCache, p)
		end
	end
	polyN = #marks.building
	return polyCache
end

-- Inside the marked outline (non-zero winding, so a re-walked stretch stays inside), with a
-- little slack at the walls.
local function in_outline(x: number, y: number, margin: number?, other: { Spot }?): boolean
	local slack = margin or CFG.BLDG_MARGIN
	local poly = other or bldg_poly()
	local n = #poly
	local wind = 0
	for i = 1, n do
		local a, b = poly[i], poly[(i % n) + 1]
		local d = seg_dist(x, y, a.x, a.y, b.x, b.y)
		if slack >= 0 and d <= slack then
			return true
		elseif slack < 0 and d < -slack then
			return false -- within the shrink band at the walls: outside
		end
		local cross = (b.x - a.x) * (y - a.y) - (x - a.x) * (b.y - a.y)
		if a.y <= y then
			if b.y > y and cross > 0 then
				wind += 1
			end
		elseif b.y <= y and cross < 0 then
			wind -= 1
		end
	end
	return wind ~= 0
end

-- A spot just outside the outline, next to (x, y): out through the nearest wall.
local function outside_point(x: number, y: number, other: { Spot }?): (number, number)
	local poly = other or bldg_poly()
	local n = #poly
	local bestD, qx, qy, nx, ny = math.huge, x, y, 0.0, 0.0
	for i = 1, n do
		local a, b = poly[i], poly[(i % n) + 1]
		local dx, dy = b.x - a.x, b.y - a.y
		local l2 = dx * dx + dy * dy
		if l2 > 0 then
			local t = math.clamp(((x - a.x) * dx + (y - a.y) * dy) / l2, 0, 1)
			local px, py = a.x + t * dx, a.y + t * dy
			local dd = dist2d(x, y, px, py)
			if dd < bestD then
				local l = math.sqrt(l2)
				bestD, qx, qy, nx, ny = dd, px, py, -dy / l, dx / l
			end
		end
	end
	for k = 1, 4 do
		local step = (math.max(CFG.BLDG_MARGIN, 0.0) + 1.5) * k
		for _, sgn in { 1, -1 } do
			local ox, oy = qx + nx * step * sgn, qy + ny * step * sgn
			if not in_outline(ox, oy, nil, other) then
				return ox, oy
			end
		end
	end
	return x, y
end

local function in_building(x: number, y: number, z: number, margin: number?): boolean
	return bldg_ready() and in_outline(x, y, margin) and z >= bldg_ground_z() - 3.0 and z <= bldg_roof_z() + 3.0
end

-- The roof: inside the outline from just below the heli mark's height up. Nobody may go up
-- there, except raiders once every guard is dead (their way out by the heli).
local function on_roof(x: number, y: number, z: number): boolean
	if not bldg_ready() or #marks.heli == 0 then
		return false
	end
	local r = bldg_roof_z()
	return r - bldg_ground_z() >= 5.0 and z >= r - CFG.ROOF_DROP and in_outline(x, y)
end

local function bldg_center(): (number, number)
	local sx, sy = 0.0, 0.0
	for _, p in marks.building do
		sx += p.x
		sy += p.y
	end
	return sx / #marks.building, sy / #marks.building
end

-- Ground level of the base: the marked building's ground floor, else the player's height.
local function ground_z(): number
	if bldg_ready() then
		return bldg_ground_z()
	end
	return base_z()
end

local function assign_round_spawns()
	local m = CFG.MOTEL
	local z = base_z()
	for _, b in S.bots do
		local role = bot_role(b)
		local list: { Spot } = marks[role]
		-- Every guard and raider starts on their own marked spot (slot 1 on mark 1, and so on).
		b.spawnMarked = #list > 0
		if #list > 0 then
			-- Marked spots; when there are fewer spots than bots, spread them 2 m apart.
			local spot = list[((b.idx - 1) % #list) + 1]
			local lap = (b.idx - 1) // #list
			local ox, oy = 0.0, 0.0
			if lap > 0 then
				ox, oy = circle_point(0.0, 0.0, 1.2, b.idx * 72.0 + lap * 25.0)
			end
			b.spawn = { x = spot.x + ox, y = spot.y + oy, z = spot.z }
			if role == "raider" and bldg_ready() and in_outline(b.spawn.x, b.spawn.y, CFG.SETUP_MARGIN) then
				local sx, sy = outside_point(b.spawn.x, b.spawn.y) -- a raider spot on the wall: step outside
				b.spawn = { x = sx, y = sy, z = b.spawn.z }
			end
			if role == "raider" and #marks.prepzone >= 3 and in_outline(b.spawn.x, b.spawn.y, CFG.SETUP_MARGIN, marks.prepzone) then
				local sx, sy = outside_point(b.spawn.x, b.spawn.y, marks.prepzone) -- raiders start outside the prep zone
				b.spawn = { x = sx, y = sy, z = b.spawn.z }
			end
			if Icons.x.floor_hit(b.spawn.x, b.spawn.y, b.spawn.z) then
				local sx, sy = Icons.x.step_out(b.spawn.x, b.spawn.y, b.spawn.z) -- nobody starts in a closed floor zone
				b.spawn = { x = sx, y = sy, z = b.spawn.z }
			end
			continue
		end
		local x, y
		if role == "guard" then
			x, y = circle_point(m.x, m.y, 14.0, (b.idx - 1) * 72.0)
		elseif role == "raider" then
			x, y = circle_point(m.x, m.y, 140.0, 90.0 + (b.idx - 1) * 14.0)
		else
			x, y = circle_point(m.x, m.y, S.policeDist, 30.0 + (b.idx - 1) * 20.0)
		end
		local gz = z
		if role ~= "police" or S.policeDist < 600.0 then
			local pz, hit = WorldNav.resolve_ground_z(x, y, z, z)
			if hit then
				gz = pz
			end
		end
		b.spawn = { x = x, y = y, z = gz }
	end
end

-- ============================================================================
-- Loot, spawn tick, combat AI   (chunk 4)
-- ============================================================================
local LOOT_OFFSETS = {
	{ x = 6.0, y = 8.0 },
	{ x = -7.0, y = 6.0 },
	{ x = 8.0, y = -6.0 },
	{ x = -6.0, y = -8.0 },
	{ x = 0.0, y = 12.0 },
}
local LOOT_PICK = 1 -- loot spots used per round: ONE of the marked ones, picked at random
local SPAWN_COOLDOWN = 0.12
local spawn_clock = 0.0

-- The goods: packages of drugs on the floor at each loot spot (ITEM_VALUE each). At the motel
-- they are drugs only: weed bags and pills bags (the first model of each the game knows).
-- Each package carries the game's own interaction prompt; taking one puts it in your bag.
local DRUG_ITEMS: { { label: string, names: { string } } } = {
	{ label = "WEED", names = { "prop_am_com_drugs_weed_bagged_01a", "prop_am_weed_bag_01a" } },
	{ label = "PILLS", names = { "prop_am_com_drugs_pharma_bagged_01a", "prop_am_pill_packet_01a", "prop_am_pill_bag_01a" } },
}
-- Goods models older versions placed: still swept from the loot spots.
local OLD_GOODS_NAMES = { "prop_am_coke_bale_01a", "prop_am_brick_01a", "prop_am_coke_bag_01a", "prop_am_weed_bag_01a",
	"prop_am_jewel_bust_02a", "prop_am_display_jeweller_01f", "prop_am_jewel_necklace_02a",
	"prop_am_con_bag_player_duffle_01a", "prop_am_con_bag_player_rucksack_01a" }
local drugModels: { { label: string, mdl: string } } = {}
local allGoodsModels: { string } = {} -- every goods model to sweep (ours now and older ones)
local propLabel: { [string]: string } = {} -- package object -> "WEED" | "PILLS"
type Home = { x: number, y: number, z: number }
local home: { [string]: Home } = {} -- package -> where it lay
local blockedNow: { [string]: boolean } = {} -- package -> its game interaction is blocked by us
type PropJob = { spot: LootSpot, x: number, y: number, z: number, t: number, created: boolean, mdl: string, label: string }
local propJobs: { PropJob } = {}

local function mm3(name: string): string?
	local ok, h = pcall(vise.mm3_64, name)
	return if ok and type(h) == "string" then model_key(h) else nil
end

local function goods_init()
	if #allGoodsModels > 0 then
		return
	end
	local function add_sweep(mdl: string)
		if not table.find(allGoodsModels, mdl) then
			table.insert(allGoodsModels, mdl)
		end
	end
	for _, g in DRUG_ITEMS do
		for _, name in g.names do
			local mdl = mm3(name)
			if mdl ~= nil and ask("STREAMING::IS_MODEL_VALID", "u64->b", mdl) then
				table.insert(drugModels, { label = g.label, mdl = mdl })
				add_sweep(mdl)
				dbg(string.format("goods %s: %s", g.label, name))
				break
			end
		end
	end
	for _, name in OLD_GOODS_NAMES do
		local mdl = mm3(name)
		if mdl ~= nil then
			add_sweep(mdl)
		end
	end
	if #drugModels == 0 then -- nothing valid: fall back to the old cash pile
		dbg("goods: no drug model is valid; using cash piles")
		table.insert(drugModels, { label = "CASH", mdl = "0xA58F01EEDEA115E1" }) -- vise-validate: model-hash prop_am_com_cash_pile_used_04a
		add_sweep("0xA58F01EEDEA115E1") -- vise-validate: model-hash prop_am_com_cash_pile_used_04a
	end
end

-- A random package (weed or pills) for one prop.
local function pick_goods(): (string, string)
	goods_init()
	local g = drugModels[math.random(1, #drugModels)]
	return g.label, g.mdl
end

-- keepWorn: leave it alone if it is attached to the player (the game's loot bag on your back
-- has a goods model, so the world-loot sweeps found it and deleted it off your shoulder).
-- Returns false when the object was kept for that reason.
local function delete_object(h: string, keepWorn: boolean?): boolean
	if keepWorn then
		local me = player_ped()
		if me ~= nil then
			local oka, worn = N("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, me)
			if oka and worn == true then
				return false
			end
		end
	end
	pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	pcall(N, "OBJECT::DELETE_OBJECT", "buf->", buffer.fromstring(h))
	return true
end

local function find_object(x: number, y: number, z: number, radius: number, taken: { [string]: boolean }, mdl: string): string?
	for _, mission in { true, false } do
		local ok, h = N("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", x, y, z, radius, mdl, 0, mission)
		if ok and valid(h) and not taken[h] then
			local okm, mv = N("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
			if okm and model_key(mv) == model_key(mdl) then
				return h
			end
		end
	end
	return nil
end

local function taken_props(): { [string]: boolean }
	local t: { [string]: boolean } = {}
	for _, sp in S.lootSpots do
		for _, h in sp.props do
			t[h] = true
		end
	end
	return t
end

-- Removes goods (and old cash piles) left near any marked loot spot (older rounds / reloads).
local OLD_CASH = "0xA58F01EEDEA115E1" -- vise-validate: model-hash prop_am_com_cash_pile_used_04a
local function sweep_loot_props()
	goods_init()
	local n = 0
	local models = table.clone(allGoodsModels)
	if not table.find(models, OLD_CASH) then
		table.insert(models, OLD_CASH)
	end
	for _, p in marks.loot do
		for _, mdl in models do
			for _ = 1, 8 do
				local h = find_object(p.x, p.y, p.z - 0.9, 3.0, {}, mdl)
				if h == nil or not delete_object(h, true) then
					break
				end
				if valid(h) then
					break
				end
				n += 1
			end
		end
	end
	if n > 0 then
		dbg(string.format("loot props swept: %d", n))
	end
end

-- Takes one package away (the given one, else the last placed). Its prompt goes with it.
local promptOf: { [string]: number } = {} -- package object -> the game prompt on it
local function take_loot_prop(spot: LootSpot, which: string?)
	local h: string? = nil
	if which ~= nil then
		local i = table.find(spot.props, which)
		if i ~= nil then
			h = table.remove(spot.props, i)
		end
	else
		h = table.remove(spot.props)
	end
	if h ~= nil then
		local id = promptOf[h]
		if id ~= nil then
			pcall(Prompt.remove, id)
			promptOf[h] = nil
		end
		propLabel[h] = nil
		delete_object(h)
	end
end

-- Bags: each holds BAG_MAX; a raider carries up to BAGS_PER_PLAYER; BAGS_PER_ROUND per round.
-- A full bag stops taking goods; the next package opens a new bag if the raider and the round
-- still have one to spare.

-- What is in each bag. b.bag and b.bags are the totals; when they were set from outside (a new
-- round, the self-test) the bags are filled again from the first one on.
function Icons.fills(b: Bot): { number }
	local f = b.fill or {}
	local sum = 0
	for _, m in f do
		sum += m
	end
	if #f ~= b.bags or sum ~= b.bag then
		f = {}
		local left = b.bag
		for _ = 1, b.bags do
			local m = math.min(left, CFG.BAG_MAX)
			left -= m
			table.insert(f, m)
		end
	end
	b.fill = f
	return f
end

-- The bag the next package goes into (nil: none of them has room for it).
function Icons.open_bag(b: Bot): number?
	for i, m in Icons.fills(b) do
		if m + CFG.ITEM_VALUE <= CFG.BAG_MAX then
			return i
		end
	end
	return nil
end

local function bag_room(b: Bot): boolean
	return Icons.open_bag(b) ~= nil or (b.bags < CFG.BAGS_PER_PLAYER and S.bagsOut < CFG.BAGS_PER_ROUND)
end

-- Why you can't take any more.
function Icons.full_text(b: Bot): string
	if b.bags >= CFG.BAGS_PER_PLAYER then
		return "Both bags are full: get out by the roof heli or 1 km away"
	elseif b.bags > 0 then
		return "Your bag is full and your team has no bag left: get out"
	end
	return "Your team has no bag left this round"
end

local function bag_add(b: Bot): number -- one package into the bags (bag_room checked by the caller); which bag
	local f = Icons.fills(b)
	local i = Icons.open_bag(b)
	if i == nil then
		table.insert(f, 0)
		i = #f
		b.bags += 1
		S.bagsOut += 1
	end
	f[i :: number] += CFG.ITEM_VALUE
	b.bag += CFG.ITEM_VALUE
	return i :: number
end

-- Bags dropped by raiders who died: any raider with a free hand picks one up by walking over it.
type Drop = { x: number, y: number, z: number, money: number, h: string?, blip: number?, created: boolean, t: number }
local Drops = {
	list = {} :: { Drop },
	model = nil :: string?,
	botsOff = false, -- self-test: only you may pick dropped bags up
	PICKUP = 1.8, -- metres
}

-- A bag object still landing when its drop goes is looked up once more, so none is left behind.
function Drops.remove_obj(d: Drop)
	local mdl = Drops.model or ""
	if d.h == nil and d.created and mdl ~= "" then
		d.h = find_object(d.x, d.y, d.z - 0.9, 1.5, {}, mdl)
	end
	if d.h ~= nil and valid(d.h) then
		delete_object(d.h)
	end
	if d.blip ~= nil then
		remove_blip(d.blip)
	end
end

function Drops.clear()
	for _, d in Drops.list do
		Drops.remove_obj(d)
	end
	Drops.list = {}
end

-- A raider died: their bags fall where they lay, each with what was in it.
function Drops.drop(b: Bot, x: number?, y: number?, z: number?)
	if b.bags <= 0 then
		return
	end
	for _, m in Icons.fills(b) do
		if m > 0 and x ~= nil and y ~= nil and z ~= nil then
			local ox = (#Drops.list % 3) * 0.6 - 0.6
			table.insert(Drops.list, { x = x + ox, y = y, z = z, money = m, h = nil, blip = add_blip_at(x, y, z, COL.OBJECTIVE, 0.8, "bag"), created = false, t = 0.0 })
			dbg(string.format("raider %s%d dropped a bag ($%d)", b.team, b.idx, m))
		elseif m <= 0 then
			S.bagsOut -= 1 -- an empty bag is simply gone
		end
	end
	b.bag, b.bags, b.fill = 0, 0, {}
end

function Drops.tick()
	-- The bag on the floor (one object at a time; a drop works by position even without it).
	-- Creation gives no handle and lands a tick or more later, so it is looked for for up to 6 s.
	for _, d in Drops.list do
		local mdl = Drops.model or ""
		if not d.created then
			if Drops.model == nil then
				Drops.model = mm3("prop_am_con_bag_player_duffle_01a") or ""
				mdl = Drops.model or ""
			end
			if mdl == "" or not ask("STREAMING::IS_MODEL_VALID", "u64->b", mdl) then
				d.created, d.t = true, -1.0
				dbg("dropped bag: no valid bag model")
			elseif d.t == 0.0 then
				pcall(N, "STREAMING::REQUEST_MODEL", "u64->", mdl)
				d.t = S.clock
			elseif ask("STREAMING::HAS_MODEL_LOADED", "u64->b", mdl) or S.clock - d.t > 4.0 then
				d.created = true
				local ok, r = N("VISE::_CREATE_OBJECT", "u64,v3,b->i32", mdl, d.x, d.y, d.z - 0.9, false)
				if ok and r == 1 then
					d.t = S.clock
				else
					d.t = -1.0
					dbg("dropped bag object: create failed " .. tostring(r))
				end
			end
			break
		elseif d.h == nil and d.t > 0.0 then
			local taken: { [string]: boolean } = {}
			for _, o in Drops.list do
				if o.h ~= nil then
					taken[o.h] = true
				end
			end
			d.h = find_object(d.x, d.y, d.z - 0.9, 1.5, taken, mdl)
			if d.h ~= nil then
				d.t = -1.0
				pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", d.h, true, true)
				pcall(N, "ENTITY::_PREVENT_ENTITY_INTERACTION", "h,b->", d.h, true) -- ours to pick up, not the game's
				Icons.let_fall(d.h)
				dbg("dropped bag object placed")
			elseif S.clock - d.t > 6.0 then
				d.t = -1.0
				dbg("dropped bag object made but not found")
			end
			break
		end
	end
	if #Drops.list == 0 then
		return
	end
	for _, b in S.bots do
		local h = b.handle
		if h ~= nil and not b.dead and not b.escaped and b.bags < CFG.BAGS_PER_PLAYER and b.team == S.raiderTeam
			and (b.isPlayer or not Drops.botsOff) and valid(h) then
			local x, y, z = coords(h)
			if x ~= nil then
				for i = #Drops.list, 1, -1 do
					local d = Drops.list[i]
					if dist2d(x, y, d.x, d.y) <= Drops.PICKUP and math.abs(z - d.z) <= 2.5 then
						table.insert(Icons.fills(b), d.money)
						b.bags += 1
						b.bag += d.money
						Drops.remove_obj(d)
						table.remove(Drops.list, i)
						dbg(string.format("raider %s%d picked up a dropped bag ($%d): now %d bag(s), $%d", b.team, b.idx, d.money, b.bags, b.bag))
						if b.isPlayer then
							pcall(vise.subtitle.show, "Picked up a dropped bag", 2500)
						end
						break
					end
				end
			end
		end
	end
end

-- Nearest dropped bag (bots go and fetch it when they have a free hand).
-- Diagnostics for the game's own bag (what a real pickup puts on you): the kits you wear,
-- read the way contractor_cover does (PED::_GET_EQUIPPED_ITEM_KIT_DATA_FOR_PED: count at +0x08,
-- entry size at +0x10, entries from +0x28: kit, variant), plus the game's carry slots.
function Drops.kits(ped: string): { [number]: number }
	local out: { [number]: number } = {}
	local ok, at = N("PED::_GET_EQUIPPED_ITEM_KIT_DATA_FOR_PED", "h->u64", ped)
	local addr = if ok then tonumber(at) else nil
	if addr == nil or addr < 0x10000 then
		return out
	end
	local mem = (vise :: any).memory
	if mem == nil then
		return out
	end
	local okh, head = pcall(mem.read, addr, 0x28)
	if not okh or head == nil or buffer.len(head) < 0x28 then
		return out
	end
	local n, size = buffer.readu32(head, 8), buffer.readu32(head, 0x10)
	if n == 0 or n > 200 or size < 12 or size > 64 then
		return out
	end
	for i = 0, n - 1 do
		local oke, e = pcall(mem.read, addr + 0x28 + i * size, 12)
		if oke and e ~= nil and buffer.len(e) >= 12 then
			local kit = buffer.readu32(e, 0)
			if kit ~= 0 then
				out[kit] = buffer.readu32(e, 4)
			end
		end
	end
	return out
end

Drops.kits0 = {} :: { [number]: number }

-- The game's loot bag off your shoulder: the strap you wear (kit seen on real pickups, 2026-12-21)
-- and the bag object on your back. A bag you wore before the match stays.
Drops.LOOT_BAG = 0xEE2E4AE4
Drops.BAG_KINDS = { [0x36F78B53] = true, [0xB57E3AA1] = true, [0x9B20585A] = true } -- bag straps, duffle bags
function Drops.strip_bag()
	local me = player_ped()
	if me == nil then
		return
	end
	Icons.x.bag2_off(Icons.x.T)
	local kits, objects = 0, 0
	for kit in Drops.kits(me) do
		local okc, cat = N("MISC::_GET_KIT_CATEGORY", "u32->u32", kit)
		if kit == Drops.LOOT_BAG or (Drops.kits0[kit] == nil and okc and type(cat) == "number" and Drops.BAG_KINDS[cat % 0x100000000]) then
			pcall(N, "PED::_REMOVE_OUTFIT_KIT_FROM_PED", "h,u32->", me, kit)
			kits += 1
		end
	end
	local x, y, z = coords(me)
	if x ~= nil then
		for _, name in { "prop_am_con_bag_player_duffle_01a", "prop_am_con_bag_player_rucksack_01a" } do
			local mdl = mm3(name)
			local h = if mdl ~= nil then find_object(x, y, z, 2.5, {}, mdl) else nil
			if h ~= nil and ask("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, me) then
				delete_object(h)
				objects += 1
			end
		end
	end
	dbg(string.format("shoulder bag: %d strap(s) and %d bag(s) taken off", kits, objects))
end

function Drops.bag_diag(tag: string)
	local me = player_ped()
	if me == nil then
		return
	end
	local _, slots = N("ENTITY::_GET_NUMBER_OF_FILLED_CARRY_SLOTS", "h->i32", me)
	local carrying = ask("ENTITY::_GET_IS_CARRYING_SOMETHING", "h->b", me)
	local now = Drops.kits(me)
	local added = {}
	for kit, var in now do
		if Drops.kits0[kit] ~= var then
			local okc, cat = N("MISC::_GET_KIT_CATEGORY", "u32->u32", kit)
			table.insert(added, string.format("%08x:%08x cat %s", kit, var, if okc and type(cat) == "number" then string.format("%08x", cat % 0x100000000) else "?"))
		end
	end
	dbg(string.format("game bag check (%s): carry slots %s, carrying %s, kits new since round start: %s", tag, tostring(slots), tostring(carrying),
		if #added > 0 then table.concat(added, ", ") else "none"))
end

function Drops.nearest(x: number, y: number, range: number): Drop?
	local best, bestD = nil, range
	for _, d in Drops.list do
		local dd = dist2d(x, y, d.x, d.y)
		if dd < bestD then
			best, bestD = d, dd
		end
	end
	return best
end

local function queue_loot_props()
	propJobs = {}
	for _, sp in S.lootSpots do
		for i = 1, sp.left do
			-- One in the middle, 6 around it (0.45 m), 13 on a second ring (0.9 m), any more on a third
			-- (1.3 m): close to the mark (clear of the walls), each with its own place so it can be found
			-- again. All 20 of the pot's packages fit within 0.9 m.
			local k = i - 1
			local r = if k == 0 then 0.0 elseif k <= 6 then 0.45 elseif k <= 19 then 0.9 else 1.3
			local ang = if k <= 6 then (k - 1) * 60.0 elseif k <= 19 then (k - 7) * (360.0 / 13.0) + 14.0 else (k - 20) * 30.0 + 15.0
			local ox, oy = circle_point(0.0, 0.0, r, ang)
			local px, py = sp.x + ox, sp.y + oy
			-- Resting on whatever is under it (floor or furniture), probed down from the mark's height.
			local gz, hit = WorldNav.resolve_ground_z(px, py, sp.z, sp.z - 1.0,
				{ probe_offsets = { 0.3 }, fallback_heights = {}, use_approx_fallback = false, request_collision = false })
			local pz = if hit and gz >= sp.z - 1.3 and gz <= sp.z - 0.3 then gz + 0.02 else sp.z - 1.0 + 0.02
			local label, mdl = pick_goods()
			table.insert(propJobs, { spot = sp, x = px, y = py, z = pz, t = 0.0, created = false, mdl = mdl, label = label })
		end
	end
end

-- Packages of a spot (near x, y when given) are pushed down, so none keeps hanging in the air.
function Icons.wake_goods(sp: LootSpot, x: number?, y: number?)
	for _, h in sp.props do
		if Icons.landing[h] == nil and not Icons.wokeSpot[h] then
			local hx, hy = coords(h)
			if hx ~= nil and (x == nil or y == nil or dist2d(hx, hy, x, y) < 0.8) then
				Icons.let_fall(h)
			end
		end
	end
end

-- One goods prop at a time: create, then find it (VISE creation gives no handle).
local function loot_props_tick()
	-- Packages 2 s after they were let go: they stay where they landed, unless one fell through the
	-- floor or flew off.
	for h, l in Icons.landing do
		if S.clock >= l.at then
			local x, y, z = coords(h)
			if x == nil then
				Icons.landing[h] = nil
			elseif dist2d(x, y, l.x, l.y) <= 2.0 and z > l.z - 2.5 and z < l.z + 0.8 then
				-- Pushed down once more (3 times): one that fell asleep in the air, or lay on something
				-- that was cleared away since, falls now and not when somebody touches it.
				local pass = l.pass or 0
				if l.rest ~= nil and l.rest - z > 0.1 then
					dbg(string.format("package hung in the air: it fell %.2f m when woken (push %d)", l.rest - z, pass))
				end
				if pass >= 3 then
					Icons.landing[h] = nil
				else
					l.pass, l.rest, l.at = pass + 1, z, S.clock + 2.0
					Icons.let_fall(h)
				end
			elseif l.pass ~= nil then
				Icons.landing[h] = nil -- it had landed: somebody kicked or took it since, so it is left alone
			else
				l.tries += 1
				l.at = S.clock + 2.0
				Icons.lootResets += 1
				Icons.putBack[h] = true
				pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, l.x, l.y, l.z + 0.1, false, false, false, 0.0)
				if l.tries < 3 then
					Icons.let_fall(h)
				else -- the floor under it won't hold it: resting on the measured floor instead
					pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, l.x, l.y, l.z, false, false, false, 0.0)
					pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
					Icons.landing[h] = nil
					Icons.wokeSpot[h] = true -- held in place: never pushed again
				end
				dbg(string.format("loot prop left its place (%.1f,%.1f,%.1f): put back, try %d", x, y, z, l.tries))
			end
		end
	end
	local job = propJobs[1]
	if job == nil then
		local px, py = coords(player_ped() or "")
		for _, sp in S.lootSpots do
			if px ~= nil and #sp.props > 0 and not Icons.wokeSpot[sp] and dist2d(px, py, sp.x, sp.y) < 12.0 then
				Icons.wokeSpot[sp] = true
				Icons.wake_goods(sp)
			end
		end
		return
	end
	local mdl = job.mdl
	if not job.created then
		pcall(N, "STREAMING::REQUEST_MODEL", "u64->", mdl)
		if job.t == 0.0 then
			job.t = S.clock
		end
		if ask("STREAMING::HAS_MODEL_LOADED", "u64->b", mdl) or S.clock - job.t > 4.0 then
			local ok, r = N("VISE::_CREATE_OBJECT", "u64,v3,b->i32", mdl, job.x, job.y, job.z, false)
			job.created = true
			job.t = S.clock
			if not (ok and r == 1) then
				dbg("loot prop create failed")
				table.remove(propJobs, 1)
			end
		end
		return
	end
	local h = find_object(job.x, job.y, job.z, 1.0, taken_props(), mdl)
	if h ~= nil then
		pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
		Icons.let_fall(h)
		Icons.landing[h] = { x = job.x, y = job.y, z = job.z, at = S.clock + 2.0, tries = 0 }
		-- Born blocked: loot_tick opens it for raiders once the setup phase is over.
		pcall(N, "ENTITY::_PREVENT_ENTITY_INTERACTION", "h,b->", h, true)
		blockedNow[h] = true
		table.insert(job.spot.props, h)
		propLabel[h] = job.label
		table.remove(propJobs, 1)
		dbg(string.format("loot prop placed at %.0f,%.0f,%.0f", job.x, job.y, job.z))
	elseif S.clock - job.t > 6.0 then
		dbg("loot prop not found")
		table.remove(propJobs, 1)
	end
end

local function init_loot_spots()
	local m = CFG.MOTEL
	local z = base_z()
	S.lootSpots = {}
	local pool: { { x: number, y: number, z: number } } = {}
	if #marks.loot > 0 then -- the player's marked loot spots inside the base
		for _, p in marks.loot do
			table.insert(pool, { x = p.x, y = p.y, z = p.z })
		end
	else
		for _, o in LOOT_OFFSETS do
			table.insert(pool, { x = m.x + o.x, y = m.y + o.y, z = z })
		end
	end
	-- Pick LOOT_PICK random spots this round and split the pot's packages across them.
	for i = #pool, 2, -1 do
		local j = math.random(1, i)
		pool[i], pool[j] = pool[j], pool[i]
	end
	local n = math.min(LOOT_PICK, #pool)
	local items = CFG.POT // CFG.ITEM_VALUE
	for i = 1, n do
		local p = pool[i]
		local share = items // n + (if i <= items % n then 1 else 0)
		S.lootSpots[i] = { x = p.x, y = p.y, z = p.z, left = share, props = {}, kind = "DRUGS" }
	end
	local desc = {}
	for i, sp in S.lootSpots do
		desc[i] = string.format("%.0f,%.0f,%.0f=%d %s", sp.x, sp.y, sp.z, sp.left, sp.kind)
	end
	dbg("loot this round: " .. table.concat(desc, " | "))
end

-- Nearest spot that still has packages (nil when the base is empty).
local function nearest_loot_spot(x: number, y: number): LootSpot?
	local best: LootSpot?, bestD = nil, math.huge
	for _, s in S.lootSpots do
		local d = dist2d(x, y, s.x, s.y)
		if s.left > 0 and d < bestD and not Icons.x.floor_hit(s.x, s.y, s.z) then -- not in a closed floor zone
			best, bestD = s, d
		end
	end
	return best
end

local function can_see(h: string, o: string): boolean
	local ok, los = N("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,i32->b", h, o, 17)
	return ok and los == true
end

local function living_role(role: string): number
	local n = 0
	for _, b in S.bots do
		if bot_role(b) == role and not b.dead and not b.escaped and b.handle ~= nil and valid(b.handle) then
			n += 1
		end
	end
	return n
end

local function task_combat(h: string, target: string)
	Icons.x.attack(Icons.x.T, h, target)
end

-- Engage only a new/changed target (re-issuing the task every pass made bots twitchy).
-- Walking: a nav task per destination; coordinate nudges only if the task does nothing.
-- (SET_ENTITY_COORDS takes FEET height while GET_ENTITY_COORDS gives body centre, so every
-- nudge used to lift the bot ~1 m — the "jumping".)
local FEET = 1.0
type Walk = { gx: number, gy: number, t: number, d: number, nudge: boolean }
local walks: { [Bot]: Walk } = {}
local ZERO16 = string.rep("\0", 16)

local function set_ped_pos(h: string, x: number, y: number, zCentre: number)
	pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, x, y, zCentre - FEET, false, false, false, 0.0)
end

local function engage(b: Bot, h: string, role: string): boolean
	if b.target ~= nil and Icons.x.keep(Icons.x.T, h, b.target) then
		return true -- in the middle of a duel: a new order would start the aiming over
	end
	local t = Icons.x.nearest_enemy(Icons.x.T, role, h)
	if t == nil then
		b.target = nil
		return false
	end
	if t ~= b.target then
		b.target = t
		walks[b] = nil -- combat replaced the walk task; re-issue it afterwards
		task_combat(h, t)
	end
	return true
end

-- Prototype movement: walk the ped toward (x, y) at `speed` m/s by nudging its
-- coordinates each tick (deterministic; replaced by real nav tasks in Phase 3).
local function move_bot_to(b: Bot, x: number, y: number, speed: number, dt: number)
	local h = b.handle
	if h == nil then
		return
	end
	local bx, by, bz = coords(h)
	if bx == nil then
		return
	end
	local d = dist2d(bx, by, x, y)
	if d < 0.5 or d > 2500.0 then
		return
	end
	local w = walks[b]
	if w == nil or dist2d(w.gx, w.gy, x, y) > 3.0 then
		pcall(N, "TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", h, x, y, bz - FEET,
			if speed >= 6.0 then 3.0 else 2.0, ZERO16, false, 0, -1.0)
		walks[b] = { gx = x, gy = y, t = S.clock, d = d, nudge = false }
		return
	end
	if not w.nudge and S.clock - w.t > 5.0 then
		if w.d - d < 2.0 then
			w.nudge = true -- the task isn't moving it: fall back to nudging (feet height, no lift)
		end
		w.t = S.clock
		w.d = d
	end
	if w.nudge then
		local step = math.min(d, speed * dt)
		set_ped_pos(h, bx + (x - bx) / d * step, by + (y - by) / d * step, bz)
	end
end

local function model_for(role: string): string
	return ROLE_MODEL[role]
end

-- True once the model is loaded, or after MODEL_LOAD_WAIT seconds of asking.
local function model_ready(model: string): boolean
	local t0 = S.modelT[model]
	if t0 == nil then
		t0 = S.clock
		S.modelT[model] = t0
	end
	pcall(N, "STREAMING::REQUEST_MODEL", "u64->", model)
	return ask("STREAMING::HAS_MODEL_LOADED", "u64->b", model) or S.clock - t0 > MODEL_LOAD_WAIT
end

-- Removes every ped near the base that isn't one of ours (the motel gang, passers-by). Small
-- probes (6 m, every 8 m, 5 heights) so our own bots don't hide others from GET_CLOSEST_PED;
-- spread over ticks (100 probes a tick), one full sweep about every half second.
type GangScan = { pts: { { x: number, y: number, z: number } }, i: number, found: number, removed: number, back: number, near: number, built: number,
	hot: { { x: number, y: number, z: number } }, hotT: number, hotN: number }
local gangScan: GangScan = { pts = {}, i = 1, found = 0, removed = 0, back = 0, near = 0, built = -1, hot = {}, hotT = 0.0, hotN = 0 }

local function gang_points()
	local m = CFG.MOTEL
	local z = ground_z()
	local r, step = CFG.CLEAR_RADIUS, 8.0
	gangScan.pts = {}
	local gx = -r
	while gx <= r do
		local gy = -r
		while gy <= r do
			if gx * gx + gy * gy <= (r + 4.0) * (r + 4.0) then
				for level = 0, 4 do
					table.insert(gangScan.pts, { x = m.x + gx, y = m.y + gy, z = z + level * 4.5 }) -- every floor + roof
				end
			end
			gy += step
		end
		gx += step
	end
	gangScan.i = 1
	gangScan.built = S.round
end

local gangLogN = 0
local function clear_gang()
	if next(pending) ~= nil then
		return -- a freshly queued bot could be mistaken for an ambient ped
	end
	if gangScan.built ~= S.round or #gangScan.pts == 0 then
		gang_points()
	end
	local claimed = claimed_set()
	local me = player_ped()
	-- Hot spots: places near the base where the game keeps putting peds back (the motel's own
	-- compound script refills them). Looked at 5 times a second, so one is gone almost at once.
	if S.clock - gangScan.hotT >= 0.2 and #gangScan.hot > 0 then
		gangScan.hotT = S.clock
		for _, hp in gangScan.hot do
			local out = buffer.create(16)
			local ok, found = N("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b", hp.x, hp.y, hp.z, 3.0, true, true, out, true, true, true, true)
			if ok and found == true then
				local h = buffer.readstring(out, 0, 16)
				if valid(h) and h ~= me and not claimed[h] and S.hiddenInfo[h] == nil then
					remove_entity(h, true, false)
					claimed[h] = true
					gangScan.hotN += 1
				end
			end
		end
	end
	local last = math.min(gangScan.i + 99, #gangScan.pts)
	for i = gangScan.i, last do
		local pt = gangScan.pts[i]
		local out = buffer.create(16)
		-- p7 and p9 on: the motel gang are script-owned compound peds and scenario/patrol peds,
		-- which the lookup skips otherwise (read from the game's own filter code).
		local ok, found = N("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b", pt.x, pt.y, pt.z, 6.0, true, true, out, true, true, true, true)
		if ok and found == true then
			local h = buffer.readstring(out, 0, 16)
			if valid(h) and h ~= me and not claimed[h] then
				-- No model check: the motel's gang wears the same model as our guards, so only
				-- claimed handles are ours (this never runs while one of our spawns is pending).
				gangScan.found += 1
				local nx, ny, nz = coords(h)
				if nx ~= nil and dist2d(nx, ny, CFG.MOTEL.x, CFG.MOTEL.y) <= 60.0 then
					gangScan.near += 1
					local known = false
					for _, hp in gangScan.hot do
						if dist2d(nx, ny, hp.x, hp.y) <= 2.0 and math.abs(nz - hp.z) <= 2.5 then
							known = true
							break
						end
					end
					if not known and #gangScan.hot < 16 then
						table.insert(gangScan.hot, { x = nx, y = ny, z = nz })
						dbg(string.format("clear_gang: hot spot %d at %.0f,%.0f,%.1f", #gangScan.hot, nx, ny, nz))
					end
				end
				if S.hiddenInfo[h] ~= nil then
					gangScan.back += 1 -- a parked one was put back by the game: park it again
				end
				local okm, mv = N("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
				local mk = if okm then model_key(mv) else nil
				if S.gangModel == nil and mk ~= nil then
					S.gangModel = mk
					dbg("gang model " .. mk)
				end
				-- A stray copy of one of our bot models is ours: it never comes back after the match.
				local ourModel = mk ~= nil and (mk == ROLE_MODEL.guard or mk == ROLE_MODEL.raider or mk == ROLE_MODEL.police)
				if gangLogN < 40 then
					gangLogN += 1
					local gx, gy, gz = coords(h)
					local _, pop = N("ENTITY::GET_ENTITY_POPULATION_TYPE", "h->i32", h)
					dbg(string.format("clear_gang: %s at %.0f,%.0f,%.1f pop %s mission %s in vehicle %s dead %s our-model %s",
						tostring(mk), gx or 0, gy or 0, gz or 0, tostring(pop), tostring(ask("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", h)),
						tostring(ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", h, false)), tostring(ask("ENTITY::IS_ENTITY_DEAD", "h->b", h)), tostring(ourModel)))
				end
				if mk ~= nil and not ourModel and S.active and S.walkModels[mk] == nil then
					S.walkModels[mk] = false -- the spawn blocker stops this model from spawning again this match
				end
				if remove_entity(h, true, ourModel) then
					gangScan.removed += 1
				end
				claimed[h] = true
			end
		end
	end
	gangScan.i = last + 1
	if gangScan.i > #gangScan.pts then
		S.lastSweep = { found = gangScan.found, back = gangScan.back, near = gangScan.near, n = S.lastSweep.n + 1 }
		if gangScan.found > 0 then
			dbg(string.format("clear_gang sweep: found=%d deleted=%d parked_alive=%d came_back=%d parked_total=%d hot_spot_removals=%d",
				gangScan.found, gangScan.removed, gangScan.found - gangScan.removed, gangScan.back, #S.hidden, gangScan.hotN))
		end
		gangScan.i = 1
		gangScan.found, gangScan.removed, gangScan.back, gangScan.near = 0, 0, 0, 0
	end
end

-- Police: 3 cars — officers 1+2 in car 1, 3+4 in car 2, 5 alone in car 3 (odd idx drives).
local function car_of(idx: number): number
	return (idx + 1) // 2
end

-- Where police car k waits: its own police mark, or lined up 10 m behind mark #1.
local function police_car_spot(k: number): (number, number, number, number)
	local m = CFG.MOTEL
	local list = marks.police
	local bx, by, bz
	if #list >= k then
		bx, by, bz = list[k].x, list[k].y, list[k].z
	elseif #list > 0 then
		local p = list[1]
		local d = math.max(dist2d(p.x, p.y, m.x, m.y), 1.0)
		bx = p.x + (p.x - m.x) / d * 10.0 * (k - 1)
		by = p.y + (p.y - m.y) / d * 10.0 * (k - 1)
		bz = p.z
	else
		bx, by = circle_point(m.x, m.y, S.policeDist, 30.0 + (k - 1) * 4.0)
		bz = base_z()
	end
	local heading = math.deg(math.atan2(-(m.x - bx), m.y - by)) -- nose toward the base
	return bx, by, bz, heading
end

-- Vehicles (cars, bikes, boats, helis, planes) within CLEAR_RADIUS of the base. Spread over
-- several ticks; runs at every round start so nothing stacks up between rounds/tests.
local wl: { i: number, n: number, t: number, px: number?, py: number?, pz: number? } = { i = 1, n = 0, t = 0.0 } -- world-loot sweep cursor; t = next repeat sweep (active rounds)
local vsweep = { pts = {} :: { { x: number, y: number } }, i = 1, removed = 0, hid = 0 }

local function begin_vehicle_sweep()
	local m = CFG.MOTEL
	local r, step = CFG.CLEAR_RADIUS, 25.0
	vsweep.pts = {}
	vsweep.i = 1
	vsweep.removed = 0
	vsweep.hid = 0
	wl.i = 1
	wl.n = 0
	local gx = -r
	while gx <= r do
		local gy = -r
		while gy <= r do
			if gx * gx + gy * gy <= (r + 10.0) * (r + 10.0) then
				table.insert(vsweep.pts, { x = m.x + gx, y = m.y + gy })
			end
			gy += step
		end
		gx += step
	end
	S.sweepDone = false
end

-- Vehicles the player flagged with "=" (models missing from the list below), persisted.
local extraModels: { string } = {}
do
	local ok, saved = pcall(vise.storage.get, "extra_vehicle_models")
	if ok and type(saved) == "table" then
		for _, v in saved :: any do
			if type(v) == "string" then
				table.insert(extraModels, v)
			end
		end
	end
end

-- Game-world valuables lying around the base (Kerosene "Valuables & Contraband" objects).
local WORLD_LOOT_MODELS = {
	"0x5D3E5F88ECF05A3B", -- vise-validate: model-hash prop_am_coke_crackpipe_01a
	"0xFFD622863877DD1F", -- vise-validate: model-hash prop_am_ammo_box_02a
	"0x679E37CF8C145FBF", -- vise-validate: model-hash prop_am_ammo_box_tall_carry_01a
	"0xE3BD022442AA9D40", -- vise-validate: model-hash prop_am_ammo_crate_02a
	"0x5EF6710C3C8B3E64", -- vise-validate: model-hash prop_am_ammo_row_stronghold_09a
	"0xB47FB88F91FD9F9D", -- vise-validate: model-hash prop_am_bong_01a
	"0x53442208CADE38BC", -- vise-validate: model-hash prop_am_cigarette_01a
	"0x8C1460D37D550A37", -- vise-validate: model-hash prop_am_cigarettes_redwood_01a
	"0x835467D409DEC45F", -- vise-validate: model-hash prop_am_com_cash_pile_pocket_01f
	"0x53F5C08B01E85891", -- vise-validate: model-hash prop_am_com_drugs_coke_bagged_mymy_01a
	"0xB1DBBDCB99195042", -- vise-validate: model-hash prop_am_com_pills_bottle_02a
	"0x6BC3A79733DE9934", -- vise-validate: model-hash prop_am_jewel_bust_02a
	"0x5F99F9E7ED86C391", -- vise-validate: model-hash prop_am_jewel_watch_01b
	"0x954972CC61470DE4", -- vise-validate: model-hash prop_am_joint_01a
	"0x5C0492435044971C", -- vise-validate: model-hash prop_am_ped_handcuffs_fuzzy_01a
	"0xF5C7BE9DAE2E47C6", -- vise-validate: model-hash prop_am_pu_ammo_box_smg_01b
	"0xDD67B85D5B973470", -- vise-validate: model-hash prop_am_rob_lockbox_03a
	"0x1BEED6BAC0323AC3", -- vise-validate: model-hash prop_am_rob_lockbox_03b
	"0x2801CE58677FBCA4", -- vise-validate: model-hash prop_am_rob_safe_reinforced_medium_01a
	"0x10D757795C5F219D", -- vise-validate: model-hash prop_am_rollingpapers_wrenched_01b
	"0xE39523ADD46AB9CD", -- vise-validate: model-hash prop_am_vape_02a
	"0x812C1C392D0BB0B1", -- vise-validate: model-hash prop_am_vape_02b
	"0xDD54AC8DC11B131C", -- vise-validate: model-hash prop_am_ammo_box_01a
	"0x5C76EE598EAB7D53", -- vise-validate: model-hash prop_am_ammo_box_01b
	"0x8581FCFA6E469B58", -- vise-validate: model-hash prop_am_ammo_box_02b
	"0xE482E9AF5D6CC0FF", -- vise-validate: model-hash prop_am_ammo_box_03b
	"0x9CC5FA3E983CF1A2", -- vise-validate: model-hash prop_am_ammo_box_04a
	"0x9CDD2551BEAFAF9D", -- vise-validate: model-hash prop_am_ammo_box_06a
	"0x84375986A7A450B2", -- vise-validate: model-hash prop_am_ammo_box_handgun_01a
	"0xB333ECED72496E71", -- vise-validate: model-hash prop_am_ammo_box_shotgun_01a
	"0xBF62EDEBBDCEF348", -- vise-validate: model-hash prop_am_ammo_crate_03a
	"0x3E7A7C9150B7B775", -- vise-validate: model-hash prop_am_bong_01b
	"0x37A36CD779748E69", -- vise-validate: model-hash prop_am_bong_02a
	"0xD8719B81365AB565", -- vise-validate: model-hash prop_am_cigarbox_coriolanus_01a
	"0xD2960F943FE78433", -- vise-validate: model-hash prop_am_cigarbox_espinosa_01a
	"0x8A2436A9EADEFD4E", -- vise-validate: model-hash prop_am_cigarette_packet_open_01a
	"0x86020E88E072B930", -- vise-validate: model-hash prop_am_cigarettes_no_13_01b
	"0x2E345875EDACE45B", -- vise-validate: model-hash prop_am_cigarettes_no_13_01c
	"0xEB5EAE4A1DEA17EA", -- vise-validate: model-hash prop_am_cigarettes_redwood_large_01a
	"0x665DAF2B1DE58C25", -- vise-validate: model-hash prop_am_cigarettes_sphynx_01c
	"0xA1360BD78B054A34", -- vise-validate: model-hash prop_am_coke_bag_01a
	"0x67C553ACBD0F2011", -- vise-validate: model-hash prop_am_coke_bale_01a
	"0x303A0F13D03C920C", -- vise-validate: model-hash prop_am_coke_flamingo_01a
	"0x490CD0445D57C496", -- vise-validate: model-hash prop_am_coke_mirror_01a
	"0xABBC0CD7075A8806", -- vise-validate: model-hash prop_am_com_cash_clip_pocket_01a
	"0x1C98EAD6BDF2E1C0", -- vise-validate: model-hash prop_am_com_cash_clip_pocket_01b
	"0xE80FA4F45C021B76", -- vise-validate: model-hash prop_am_com_cash_envelope_pocket_01a
	"0xEFFFD54F1D2716A5", -- vise-validate: model-hash prop_am_com_cash_pile_pocket_01a
	"0x87404901322AE615", -- vise-validate: model-hash prop_am_com_cash_pile_pocket_01b
	"0x02F0A54EDC3001D2", -- vise-validate: model-hash prop_am_com_cash_pile_pocket_01d
	"0xA52EB6EE3D6D2989", -- vise-validate: model-hash prop_am_com_cash_pile_pocket_02a
	"0x4AC0C875D0CA22B7", -- vise-validate: model-hash prop_am_com_cash_pile_used_01a
	"0x7B6FEE9FCA26241B", -- vise-validate: model-hash prop_am_com_cash_pile_used_02a
	"0x12607DC663ABA62B", -- vise-validate: model-hash prop_am_com_cash_pile_used_03a
	"0xA58F01EEDEA115E1", -- vise-validate: model-hash prop_am_com_cash_pile_used_04a
	"0xC8EBED70ABE6C7A3", -- vise-validate: model-hash prop_am_com_cash_roll_pocket_01a
	"0x700A7B9C80F38305", -- vise-validate: model-hash prop_am_com_drugs_coke_bagged_01a
	"0x016D1AEB8A3E48D9", -- vise-validate: model-hash prop_am_com_drugs_coke_bagged_01b
	"0xB70B0947AD626E7B", -- vise-validate: model-hash prop_am_com_drugs_mushrooms_bagged_01a
	"0xFD9524DB2F9E8205", -- vise-validate: model-hash prop_am_com_drugs_pharma_bagged_01a
	"0x6617D8869E9FB710", -- vise-validate: model-hash prop_am_com_drugs_weed_bagged_01a
	"0x823152072B6C8DDD", -- vise-validate: model-hash prop_am_com_gun_oil_01a
	"0xE1D0A079AD120A70", -- vise-validate: model-hash prop_am_gun_bag_pile_01a
	"0xC6511631BAFC6B26", -- vise-validate: model-hash prop_am_gun_boxed_02a
	"0x39599C45DA9FBC89", -- vise-validate: model-hash prop_am_gun_boxed_02b
	"0x901409D8EE363C81", -- vise-validate: model-hash prop_am_guncase_01a
	"0xED6D9CB933D3C6D8", -- vise-validate: model-hash prop_am_guncase_02a
	"0x6B318B06FA040809", -- vise-validate: model-hash prop_am_guncase_03a
	"0x789B7D7B870A91CC", -- vise-validate: model-hash prop_am_guncase_06a
	"0xCF9658BC3C820DF2", -- vise-validate: model-hash prop_am_guncase_07a
	"0xEEB9FE0470565D16", -- vise-validate: model-hash prop_am_gunstore_wall_target_01a
	"0xD9DE7F4F8117E4BB", -- vise-validate: model-hash prop_am_gunstore_wall_target_01b
	"0xB505089B940112BD", -- vise-validate: model-hash prop_am_jewel_bust_01a
	"0x360397FB34859800", -- vise-validate: model-hash prop_am_jewel_bust_01b
	"0xAF86E0A79BD1E643", -- vise-validate: model-hash prop_am_jewel_bust_01c
	"0x2D1AFEA141BA7EF0", -- vise-validate: model-hash prop_am_jewel_bust_02b
	"0x0BFF230EA48D183A", -- vise-validate: model-hash prop_am_jewel_earring_01b
	"0x42AAFC298A21FBA0", -- vise-validate: model-hash prop_am_jewel_mirror_01a
	"0x6FE7B908D7B296D7", -- vise-validate: model-hash prop_am_jewel_mug_01a
	"0x0F9AD4AE26839A80", -- vise-validate: model-hash prop_am_jewel_necklace_02a
	"0xDC7CE92A3A44B3DE", -- vise-validate: model-hash prop_am_jewel_watch_02a
	"0xD90F8AF7C9E4AE63", -- vise-validate: model-hash prop_am_kiosk_cigar_box_01a
	"0xFF3345D5AAB14498", -- vise-validate: model-hash prop_am_kiosk_cigar_box_01b
	"0x0DB730966F0B2778", -- vise-validate: model-hash prop_am_kiosk_cigar_box_01c
	"0xC3FD797A0FA6A16C", -- vise-validate: model-hash prop_am_ped_cigar_01a
	"0x52470789E119F465", -- vise-validate: model-hash prop_am_pu_cigarbox_macizo_01a
	"0xD1F781C3A58215FB", -- vise-validate: model-hash prop_am_rob_lockbox_yacht_01b
	"0x5C5DD3FBE570FFE9", -- vise-validate: model-hash prop_am_rob_safe_reinforced_large_01a
	"0x40D2113B7CA3BF49", -- vise-validate: model-hash prop_am_rollingpapers_01a
	"0x356DBB12C5B7FE55", -- vise-validate: model-hash prop_am_rollingpapers_smokeprince_01a
	"0xDAD7B7F605AE851A", -- vise-validate: model-hash prop_am_rollingpapers_smokeprince_01b
	"0xA135AE9CA503F1B3", -- vise-validate: model-hash prop_am_rollingpapers_wrenched_01a
	"0xB30071AD3551D842", -- vise-validate: model-hash prop_am_rollingpapers_wrenched_01j
	"0x2D80DD96D59B9DE3", -- vise-validate: model-hash prop_am_tobacco_dripvape_01a
	"0xD5BA9767E47A2D2F", -- vise-validate: model-hash prop_am_tobacco_dripvape_02a
	"0x03AC4B71AB3967AF", -- vise-validate: model-hash prop_am_tobacco_vapeamin_02a
	"0x47EA6705CCD4B548", -- vise-validate: model-hash prop_am_tobacco_yukonsnuff_01a
	"0x062C98419A15F437", -- vise-validate: model-hash prop_am_vape_01b
	"0x8405560F40EDD54B", -- vise-validate: model-hash prop_am_weapon_gunmat_01a
}

-- More of the game's goods, by name (drugs, jewelry, cash, safes, guns) + ones the player flagged.
local WORLD_GOODS_NAMES = {
	"prop_am_brick_01a", "prop_am_weed_bag_01a", "prop_am_pill_bag_01a", "prop_am_drugs_bag_crystals_01a",
	"prop_am_com_drugs_coke_bagged_07a", "prop_am_com_drugs_ecstacy_bagged_01a", "prop_am_drug_bag_empty_01a",
	"prop_am_pill_packet_01a", "prop_am_rub_drugs_syringe_01a", "prop_am_weed_grinder_01a", "prop_am_weed_pipe_01a",
	"prop_am_display_jeweller_01f", "prop_am_display_jeweller_01k", "prop_am_excon_watch_crowex_01a",
	"prop_am_ld_dis_goldcoin_01a", "prop_am_con_bag_player_duffle_01a", "prop_am_con_bag_player_rucksack_01a",
	"prop_am_bag_laptop_01a", "prop_am_jewel_watch_01b",
}
local extraGoods: { string } = {}
do
	local ok, saved = pcall(vise.storage.get, "extra_goods_models")
	if ok and type(saved) == "table" then
		for _, v in saved :: any do
			if type(v) == "string" then
				table.insert(extraGoods, v)
			end
		end
	end
end
local wlList: { string } = {}

local function build_world_goods()
	local seen: { [string]: boolean } = {}
	wlList = {}
	local function add(k: string?)
		if k ~= nil and not seen[k] then
			seen[k] = true
			table.insert(wlList, k)
		end
	end
	for _, k in WORLD_LOOT_MODELS do
		add(model_key(k))
	end
	for _, name in WORLD_GOODS_NAMES do
		add(mm3(name))
	end
	for _, k in extraGoods do
		add(model_key(k))
	end
end

local function world_loot_tick()
	if #wlList == 0 then
		build_world_goods()
	end
	local m = CFG.MOTEL
	local cx, cy = m.x, m.y
	if bldg_ready() then
		cx, cy = bldg_center()
	end
	local z = ground_z()
	local ours = taken_props()
	wl.px, wl.py, wl.pz = nil, nil, nil
	local pme = player_ped()
	if pme ~= nil then
		wl.px, wl.py, wl.pz = coords(pme)
	end
	for _, d in Drops.list do -- dropped bags use a duffle model that is also on this list
		if d.h == nil then
			return -- a dropped bag is still being looked up: wait, or it could be taken for game loot
		end
		ours[d.h] = true
	end
	local last = math.min(wl.i + 10, #wlList)
	for i = wl.i, last do
		local mdl = wlList[i]
		for _, pz in { z + 2.0, z + 11.0 } do -- ground floor and the upper floors
			for _, mission in { false, true } do
				for _ = 1, 6 do
					local ok, h = N("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", cx, cy, pz, 75.0, mdl, 0, mission)
					if not ok or not valid(h) or ours[h] then
						break
					end
					local bx, by, bz = coords(h)
					local px, py, pz2 = wl.px, wl.py, wl.pz
					if bx ~= nil and px ~= nil and py ~= nil and pz2 ~= nil and dist2d(bx, by, px, py) < 1.5 and math.abs(bz - pz2) < 2.5 then
						ours[h] = true -- on/at the player: most likely the game's loot bag they wear
						break
					end
					if not delete_object(h, true) then
						ours[h] = true -- worn by the player (the game's loot bag): keep it
						break
					end
					if S.sweepDone then
						local rx, ry, rz = coords(h)
						dbg(string.format("repeat sweep: removing game loot %s at %.1f,%.1f,%.1f", mdl, rx or 0, ry or 0, rz or 0))
					end
					if valid(h) then
						local ox, oy, oz = coords(h)
						if ox ~= nil then
							pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, ox, oy, oz - 60.0, false, false, false, 0.0)
						end
						pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
						ours[h] = true
					end
					wl.n += 1
				end
			end
		end
	end
	wl.i = last + 1
	if wl.i > #wlList then
		if not S.sweepDone or wl.n > 0 then
			dbg(string.format("world loot removed: %d (%d models)%s", wl.n, #wlList, if S.sweepDone then " (repeat sweep)" else ""))
		end
		S.sweepDone = true
		wl.t = S.clock + 15.0
	end
end

-- ---- Census (diagnostics only): logs the game's own peds inside the building and goods-like
-- game objects around it, so leftovers between rounds can be traced. Spread over ticks.
do
	type CPt = { x: number, y: number, z: number }
	local pedPts: { CPt } = {}
	local pedI = 0
	local pedSeen: { [string]: boolean } = {}
	local pedTag = ""
	local pedN = 0
	local goodsI = 0
	local goodsTag = ""
	local goodsN = 0
	local GOODS_WORDS = { "weed", "drug", "coke", "meth", "pill", "cash", "money", "bag", "brick", "pack", "bundle",
		"jewel", "gold", "narc", "cannab", "marij", "crack", "heroin", "stash", "loot", "valu", "dope", "duffel", "safe" }
	local function goodsy(name: string): boolean
		for _, w in GOODS_WORDS do
			if string.find(name, w, 1, true) then
				return true
			end
		end
		return false
	end
	local grid = { x0 = 0.0, y0 = 0.0, nx = 0, ny = 0, gz = 0.0, cell = 0 }
	census.peds = function(tag: string)
		if not bldg_ready() then
			return
		end
		local r = CFG.CLEAR_RADIUS
		grid.x0, grid.y0 = CFG.MOTEL.x - r, CFG.MOTEL.y - r
		grid.nx = math.floor(2.0 * r / 3.0) + 1
		grid.ny = grid.nx
		grid.gz = bldg_ground_z()
		grid.cell = 0
		pedPts = {}
		pedI, pedSeen, pedTag, pedN = 1, {}, tag, 0
		local still = 0
		for h in census.past do
			if valid(h) then
				still += 1
				local px, py, pz = coords(h)
				dbg(string.format("census %s: an old bot is still in the world at %.0f,%.0f,%.1f dead %s parked %s", tag, px or 0, py or 0, pz or 0,
					tostring(ask("ENTITY::IS_ENTITY_DEAD", "h->b", h)), tostring(S.hiddenInfo[h] ~= nil)))
			else
				census.past[h] = nil
			end
		end
		census.oldLeft = still
	end
	census.goods = function(tag: string)
		goodsI, goodsTag, goodsN = 1, tag, 0
	end
	census.tick = function()
		if pedI > 0 and grid.cell < grid.nx * grid.ny then
			local stop = math.min(grid.cell + 40, grid.nx * grid.ny)
			for c = grid.cell, stop - 1 do
				local x = grid.x0 + (c % grid.nx) * 3.0
				local y = grid.y0 + (c // grid.nx) * 3.0
				if dist2d(x, y, CFG.MOTEL.x, CFG.MOTEL.y) <= CFG.CLEAR_RADIUS then
					for level = 0, 4 do
						table.insert(pedPts, { x = x, y = y, z = grid.gz + 1.0 + level * 4.0 })
					end
				end
			end
			grid.cell = stop
		elseif pedI > 0 then
			local claimed = claimed_set()
			local me = player_ped()
			local last = math.min(pedI + 149, #pedPts)
			for i = pedI, last do
				local pt = pedPts[i]
				local out = buffer.create(16)
				local ok, found = N("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b", pt.x, pt.y, pt.z, 2.2, true, true, out, true, true, true, true)
				if ok and found == true then
					local h = buffer.readstring(out, 0, 16)
					if h ~= me and not claimed[h] and not pedSeen[h] and valid(h) then
						pedSeen[h] = true
						pedN += 1
						if pedN <= 25 then
							local px, py, pz = coords(h)
							local okm, mv = N("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
							local _, hp = N("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
							dbg(string.format("census %s: ped model %s at %.0f,%.0f,%.1f hp %s dead %s mission %s inside %s old-bot %s parked %s",
								pedTag, tostring(if okm then model_key(mv) else "?"), px or 0, py or 0, pz or 0, tostring(hp),
								tostring(ask("ENTITY::IS_ENTITY_DEAD", "h->b", h)), tostring(ask("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", h)),
								tostring(px ~= nil and in_outline(px, py, 0.0)), tostring(census.past[h] == true), tostring(S.hiddenInfo[h] ~= nil)))
						end
					end
				end
			end
			pedI = last + 1
			if pedI > #pedPts then
				dbg(string.format("census %s: %d of the game's peds within the clear radius (%d probes)", pedTag, pedN, #pedPts))
				census.last = pedN
				pedI = 0
			end
		end
		if goodsI > 0 then
			local m = CFG.MOTEL
			local cx, cy = m.x, m.y
			if bldg_ready() then
				cx, cy = bldg_center()
			end
			local gz = ground_z()
			local ours = taken_props()
			local last = math.min(goodsI + 24, #OBJECT_NAMES)
			for i = goodsI, last do
				local name = OBJECT_NAMES[i]
				if goodsy(name) or string.sub(name, 1, 8) == "prop_am_" then
					local mdl = mm3(name)
					for _, pz in if mdl == nil then {} else { gz + 2.0, gz + 8.0, gz + 13.0, gz + 17.0 } do
						local ok, h = N("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", cx, cy, pz, 70.0, mdl, 0, false)
						if ok and valid(h) and not ours[h] then
							local ox, oy, oz = coords(h)
							goodsN += 1
							-- The base's own loot: anything inside the building the game lets you pick up
							-- (it has an interaction linked) goes; the mode's packages replace it.
							local _, ih = N("ENTITY::_GET_LINKED_INTERACTION_HASH_OF_ENTITY", "h->u32", h)
							local inside = ox ~= nil and bldg_ready() and in_outline(ox, oy, 1.0)
							local loot = inside and type(ih) == "number" and ih ~= 0
							if goodsN <= 60 or loot then
								dbg(string.format("census %s: object %s at %.1f,%.1f,%.1f mission %s interaction %s%s", goodsTag, name, ox or 0, oy or 0, oz or 0,
									tostring(ask("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", h)), tostring(ih), if loot then " -> the base's own loot: removed" else ""))
							end
							if loot and delete_object(h, true) then
								if valid(h) then
									pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, ox or 0.0, oy, (oz or 0.0) - 50.0, false, false, false, 0.0)
								end
							end
							break
						end
					end
				end
			end
			goodsI = last + 1
			if goodsI > #OBJECT_NAMES then
				dbg(string.format("census %s: %d goods-like game objects near the building", goodsTag, goodsN))
				goodsI = 0
			end
		end
	end
end

-- "=" on foot: find the game object you're standing next to and add its model to the goods
-- sweep (removed every round from now on). Scans the known object names a few hundred per tick.
local NOT_GOODS = { "table", "chair", "shelf", "bed", "sofa", "couch", "door", "window", "wall", "floor", "rug",
	"lamp", "light", "sign", "fence", "counter", "cabinet", "desk", "curtain", "plant", "stool", "bench", "rail" }
type FlagScan = { i: number, x: number, y: number, z: number, best: string?, bestName: string, bestD: number }
local flagScan: FlagScan? = nil

local function start_flag_scan(x: number, y: number, z: number)
	flagScan = { i = 1, x = x, y = y, z = z, best = nil, bestName = "", bestD = 2.5 }
	S.roundTag = "Looking for the goods next to you..."
end

local function flag_scan_tick()
	local fs = flagScan
	if fs == nil then
		return
	end
	local ours = taken_props()
	local last = math.min(fs.i + 250, #OBJECT_NAMES)
	for i = fs.i, last do
		local name = OBJECT_NAMES[i]
		local skip = string.sub(name, 1, 8) ~= "prop_am_"
		if not skip then
			for _, w in NOT_GOODS do
				if string.find(name, w, 1, true) then
					skip = true
					break
				end
			end
		end
		if not skip then
			local mdl = mm3(name)
			if mdl ~= nil then
				local ok, h = N("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", fs.x, fs.y, fs.z, 2.5, mdl, 0, false)
				if ok and valid(h) and not ours[h] then
					local ox, oy, oz = coords(h)
					if ox ~= nil then
						local d = math.sqrt((ox - fs.x) ^ 2 + (oy - fs.y) ^ 2 + (oz - fs.z) ^ 2)
						if d < fs.bestD then
							fs.best, fs.bestName, fs.bestD = h, name, d
						end
					end
				end
			end
		end
	end
	fs.i = last + 1
	if fs.i <= #OBJECT_NAMES then
		return
	end
	flagScan = nil
	local h = fs.best
	if h == nil then
		S.roundTag = "No goods found within 2.5 m — stand right next to them and press 6 again"
		return
	end
	local okw, worn = N("ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", h, player_ped() or "")
	if okw and worn == true then
		S.roundTag = "That's the bag you're wearing — stand next to the goods and press 6 again"
		return
	end
	local k = mm3(fs.bestName)
	if k ~= nil and not table.find(extraGoods, k) then
		table.insert(extraGoods, k)
		pcall(vise.storage.set, "extra_goods_models", extraGoods)
		wlList = {} -- rebuilt with the new model on the next sweep
	end
	delete_object(h)
	if valid(h) then
		pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
	end
	S.roundTag = "Flagged goods: " .. fs.bestName .. " — removed every round from now on"
	dbg("flagged goods " .. fs.bestName .. " " .. tostring(k))
end

-- Every GTA VI vehicle model (Kerosene list): GET_CLOSEST_VEHICLE only answers for a given model.
local ALL_VEHICLE_MODELS: { string } = Icons.x.VEHICLE_MODELS
local VSWEEP_FLAGS = { 0x2, 0x1002, 0x7000, 0x0, 0x42, 0x40 } -- cars/bikes/boats, helicopters, planes, others

local function vehicle_sweep_tick()
	if S.sweepDone or S.clock < S.vlookPause then
		return
	end
	local z = base_z()
	local claimed = claimed_set()
	for _, hh in S.hidden do
		claimed[hh] = true
	end
	local me = player_ped()
	local mine: string? = nil
	if me ~= nil then
		local okv, v = N("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
		if okv and valid(v) then
			mine = v
		end
	end
	local m = CFG.MOTEL
	if vsweep.i > #ALL_VEHICLE_MODELS + #extraModels then
		world_loot_tick()
		return
	end
	local last = math.min(vsweep.i + 12, #ALL_VEHICLE_MODELS + #extraModels)
	for i = vsweep.i, last do
		local mdl = if i <= #ALL_VEHICLE_MODELS then ALL_VEHICLE_MODELS[i] else extraModels[i - #ALL_VEHICLE_MODELS]
		for _, flag in VSWEEP_FLAGS do
			for _ = 1, 6 do
				local ok, v = Icons.closest_vehicle(m.x, m.y, z + 6.0, CFG.CLEAR_RADIUS, mdl, flag)
				if not ok then
					vsweep.i = i -- paused or faulted: carry on from this model later
					return
				end
				if not valid(v) or claimed[v] or v == mine then
					break
				end
				local vx, vy, vz = coords(v)
				local by = ""
				for ci, cm in marks.car do
					if vx ~= nil and dist2d(vx, vy, cm.x, cm.y) < 12.0 then
						by = string.format(", %.1f m from car mark %d", dist2d(vx, vy, cm.x, cm.y), ci)
					end
				end
				dbg(string.format("sweep vehicle %s at %.1f,%.1f,%.1f%s", mdl, vx or 0.0, vy or 0.0, vz or 0.0, by))
				-- Can't be deleted (a game script owns it)? Parked: the game's own come back at the
				-- end of the match, leftovers of ours (old raider cars, helis, police cars) never do.
				if (OUR_VEHICLES[mdl] and return_vehicle(v)) or remove_entity(v, false, OUR_VEHICLES[mdl] == true) then
					vsweep.removed += 1
				else
					claimed[v] = true
					vsweep.hid += 1
				end
				-- No more lookups this tick after removing one: the next tick goes on from here.
				vsweep.i = i
				return
			end
		end
	end
	vsweep.i = last + 1
	if vsweep.i > #ALL_VEHICLE_MODELS + #extraModels then
		dbg(string.format("vehicle sweep done: models=%d deleted=%d hidden=%d", #ALL_VEHICLE_MODELS + #extraModels, vsweep.removed, vsweep.hid))
	end
end

-- Escape vehicles cannot be damaged while nobody sits in them.
local function vehicle_empty(v: string): boolean -- no raider in it (a guard or an officer in it does not count)
	for _, b in S.bots do
		local h = b.handle
		if h ~= nil and not b.dead and bot_role(b) == "raider" and valid(h) then
			local ok, u = N("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", h, false)
			if ok and u == v then
				return false
			end
		end
	end
	return true
end

local function protect_empty_vehicles()
	if Icons.sweepAgain then -- a second vehicle sweep in the running round (vehicles only, not the loot)
		if not S.active or S.state ~= "active" then
			Icons.sweepAgain = false -- the next round's own sweep takes over
		elseif vsweep.i > #ALL_VEHICLE_MODELS + #extraModels then
			Icons.sweepAgain = false
			S.sweepDone = true
		else
			vehicle_sweep_tick()
		end
	end
	local vs: { string } = {}
	for _, car in S.raiderCars do
		table.insert(vs, car)
	end
	if S.heli ~= nil then
		table.insert(vs, S.heli)
	end
	for _, v in vs do
		if valid(v) then
			local want = vehicle_empty(v)
			if S.vehProtect[v] ~= want then
				S.vehProtect[v] = want
				pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", v, want)
			end
		end
	end
	-- Once a second, whatever happened in between (stash/unstash, a sweep, a reused car):
	-- empty ones stay unbreakable (bullets, explosives, fire), and raider cars stand on the ground
	-- for their first 15 s (a car put on a mark's height used to hang in the air).
	if S.clock - S.protectT < 1.0 then
		return
	end
	S.protectT = S.clock
	for _, v in vs do
		if valid(v) then
			local want = vehicle_empty(v)
			S.vehProtect[v] = want
			pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", v, want)
		end
	end
	-- Raider cars stand on their 4 wheels: an empty one that is tilted, or in its first 20 s has
	-- is in the air or off its mark, is dropped back on its wheels.
	-- GET_ENTITY_ROTATION and SET_ENTITY_HEADING use radians (measured in game).
	for i, v in S.raiderCars do
		local c = marks.car[i]
		if c ~= nil and valid(v) and S.vehProtect[v] == true then
			local untilT = S.carSettle[v]
			if untilT == nil then
				S.carSettle[v] = S.clock + 20.0
				Icons.carNear[v] = nil
				Icons.carTries[v] = -1 -- not dropped yet: it is, on the next look (a second out of the storage)
				continue
			end
			if Icons.carTries[v] >= 0 then
				Icons.settle(v)
			end
			local pitch, roll = Icons.tilt(v)
			local vx, vy, vz = coords(v)
			local tilted = math.abs(pitch) > 25.0 or math.abs(roll) > 25.0
			local early = S.clock <= untilT
			local off = early and vx ~= nil and (Icons.carTries[v] < 0 or dist2d(vx, vy, c.x, c.y) > 2.0 or (Icons.height(v) or 0.6) > 0.9)
			if (tilted or off) and Icons.carTries[v] < 12 then
				local hd = c.h or 0.0
				local tx, ty, tz = c.x, c.y, c.z
				if not early and vx ~= nil then
					local _, h0 = N("ENTITY::GET_ENTITY_HEADING", "h->f32", v)
					hd = if type(h0) == "number" then h0 else hd
					tx, ty, tz = vx, vy, vz + 0.5 -- moved since: level it where it is
				end
				Icons.on_wheels(v, tx, ty, tz, hd)
				Icons.carTries[v] += 1
				if Icons.carTries[v] == 0 then
					continue -- the planned drop, not a repair
				end
				S.carFixes += 1
				dbg(string.format("getaway car %d %s (pitch %.0f, roll %.0f, z %s vs mark %.1f, %.1f m off): put back on its wheels", i,
					if tilted then "tilted" else "in the air or off its mark", pitch, roll, tostring(vz), c.z, if vx ~= nil then dist2d(vx, vy, c.x, c.y) else -1.0))
				-- Pushed off again and again: something of the game's stands on the mark. It came after the
				-- round's vehicle sweep, so that runs once more.
				if early and Icons.carTries[v] == 2 and S.sweepDone then
					dbg(string.format("getaway car %d is pushed off its mark: sweeping the game's vehicles again", i))
					vsweep.i, vsweep.removed, vsweep.hid = 1, 0, 0
					S.sweepDone = false
					Icons.sweepAgain = true
				end
			end
		end
	end
end

-- How a bot fights: stands its ground, never flees, never loses its target, holds fire while a friend
-- is in the way. Numbers for 1.0.2.1 from Kerosene's bodyguards (MIT, github.com/ACDevkit/Kerosene).
Icons.fightOn = { 7, 43, 38, 42, 48, 50, 54, 23, 113, 17 } -- always fight, no fleeing, no flinching, may chase on foot
Icons.fightOff = { 8, 15, 16, 19, 25, 64, 65, 76, 90, 122, 123, 124, 145, 161, 13, 22 } -- flee, overwhelmed, charge, arrest
Icons.fightNum = { { 8, 0.0 }, { 7, 0.0 }, { 69, 0.0 }, { 12, 0.0 }, { 44, 2.0 }, { 48, -1.0 }, { 50, -1.0 }, { 55, 20.0 }, { 30, 80.0 } }
function Icons.fighter(h: string, role: string)
	pcall(N, "PED::SET_PED_COMBAT_ABILITY", "h,i32->", h, 2) -- professional
	pcall(N, "PED::SET_PED_COMBAT_MOVEMENT", "h,i32->", h, if role == "guard" then 1 else 2) -- guards defend, the others advance
	pcall(N, "PED::SET_PED_COMBAT_RANGE", "h,i32->", h, 2) -- far
	pcall(N, "PED::SET_PED_TARGET_LOSS_RESPONSE", "h,i32->", h, 1) -- never loses its target
	for _, id in Icons.fightOn do
		pcall(N, "PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", h, id, true)
	end
	for _, id in Icons.fightOff do
		pcall(N, "PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", h, id, false)
	end
	for _, f in Icons.fightNum do
		pcall(N, "PED::SET_COMBAT_FLOAT", "h,i32,f32->", h, f[1], f[2])
	end
end

local function equip_bot(b: Bot, h: string)
	local role = bot_role(b)
	-- Leave the bot where the game created it (at its spot). Moving it after the claim made
	-- teammates hop: with spots 1 m apart a claim can grab a neighbour and drag it across.
	b.last = { x = b.spawn.x, y = b.spawn.y, z = b.spawn.z }
	pcall(N, "PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", h, group_of(role))
	pcall(N, "PED::SET_PED_ACCURACY", "h,i32->", h, if role == "police" then 35 else 30)
	pcall(N, "PED::SET_PED_KEEP_TASK", "h,b->", h, true)
	pcall(N, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, true)
	Icons.fighter(h, role)
	-- Guns as game items, the first one in the hand; reserve ammo never runs out (they still reload).
	local guns = CFG.GUNS[role] or CFG.GUNS.guard
	for _, w in guns do
		pcall(N, "VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", h, w, 1)
	end
	pcall(N, "WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,i32,i32,i32,i32,i32->", h, guns[1], 1, 0, 0, 0, 0)
	pcall(N, "WEAPON::_SET_PED_INFINITE_AMMO_ALL", "h,b->", h, true)
	Icons.gear.bot_equip(b, h, guns)
	b.armT, b.armN = S.clock, 0
	-- VISE-created peds can arrive hidden (npc_director/contractor restore this too).
	pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
	pcall(N, "ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", h, 255, false)
	-- No friendly fire: teammates (and the player, who is in the team's group) cannot hurt this bot.
	-- The game keeps ONE such group per entity: a second call (the player's old PLAYER group)
	-- replaced this one, and the player could shoot their teammates.
	pcall(N, "ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP", "h,b,u32->", h, false, group_of(role))
	if role == "police" then
		local car = S.policeCars[car_of(b.idx)]
		if car ~= nil and valid(car) then
			pcall(N, "PED::SET_PED_INTO_VEHICLE", "h,h,i32->", h, car, if b.idx % 2 == 1 then -1 else 0)
		end
	end
end

local function is_pending(b: Bot): boolean
	for _, p in pending do
		if p.bot == b then
			return true
		end
	end
	return false
end

local lastDbg = -10.0
local function spawn_tick(_dt: number)
	local now = S.clock
	-- Resolve queued spawns: look for the new ped at its spot.
	if #pending > 0 then
		local claimed = claimed_set()
		for i = #pending, 1, -1 do
			local p = pending[i]
			if now >= p.nextLook then
				p.nextLook = now + LOOK_EVERY
				local h = find_ped_near(p.x, p.y, p.z, claimed, p.model)
				if h ~= nil then
					table.remove(pending, i)
					dbg(string.format("bot %s/%d found after %.1fs", p.bot.team, p.bot.idx, now - p.t))
					pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
					p.bot.handle = h
					p.bot.health = -1
					claimed[h] = true
					equip_bot(p.bot, h)
				elseif now - p.t > FIND_WAIT then
					table.remove(pending, i)
					vise.log("project_thraxa: bot did not appear in time; retrying")
					if bot_role(p.bot) == "police" and S.policeDist > 600.0 then
						S.policeDist = 300.0 -- 2 km is too far to stream: fall back to 300 m
						assign_round_spawns()
					end
				end
			end
		end
	end
	if now - lastDbg > 3.0 then
		lastDbg = now
		dbg(string.format("spawn_tick pending=%d gangModel=%s", #pending, tostring(S.gangModel)))
	end
	if #pending >= 3 then
		return
	end
	for _, b in S.bots do
		if b.handle == nil and not b.dead and (not b.isPlayer or b.team == "P") and not is_pending(b) then
			local role = bot_role(b)
			if role == "police" and not S.dispatchStarted then
				continue
			end
			local model = model_for(role)
			if not model_ready(model) then
				continue
			end
			local sx, sy, sz = b.spawn.x, b.spawn.y, b.spawn.z
			if role == "police" then
				local k = car_of(b.idx)
				local key = "police" .. k
				local px, py, pz, ph = police_car_spot(k)
				if S.policeCars[k] == nil and not vehicle_failed(key) then
					if Icons.x.police_car(Icons.x.T, k) == nil then
						return -- wait for this car before its officers
					end
				end
				sx, sy, sz = px, py, pz
				local car = S.policeCars[k]
				if car ~= nil and valid(car) then
					local cx, cy, cz = coords(car)
					if cx ~= nil then
						sx, sy, sz = cx, cy, cz
					end
				end
				if b.isPlayer then
					Icons.x.police_go(b, car, Icons.x.T)
					continue
				end
			end
			allow_spawn(model)
			local ok, r = N("VISE::_CREATE_PED", "u64,v3,f32->i32", model, sx, sy, sz, 0.0)
			dbg(string.format("create %s %s at %.0f,%.0f,%.0f -> ok=%s r=%s", role, model, sx, sy, sz, tostring(ok), tostring(r)))
			if ok and r == 1 then
				pending[#pending + 1] = { bot = b, model = model, x = sx, y = sy, z = sz, t = now, nextLook = now + 0.5 }
				if #pending >= 3 then
					return
				end
			end
		end
	end
end

-- ============================================================================
-- Per-tick round logic  (chunk 5a)
-- ============================================================================
local ZERO_HANDLE = string.rep("\0", 16)

local function heli_spot(): (number, number, number)
	local hs = marks.heli
	if hs ~= nil and #hs > 0 then
		return hs[1].x, hs[1].y, hs[1].z
	end
	local m = CFG.MOTEL
	return m.x + CFG.HELI_OFFSET.x, m.y + CFG.HELI_OFFSET.y, base_z() + CFG.HELI_OFFSET.z
end

-- High enough to be at the heli (a floor below it is not). Without a heli mark the planned height
-- is only a guess, so the heli's real height counts as well.
function Icons.at_heli_height(z: number): boolean
	if #marks.heli > 0 then
		return z >= S.heliPos.z - 1.5
	end
	local _, _, hz = coords(S.heli)
	return z >= math.min(S.heliPos.z, if type(hz) == "number" then hz else S.heliPos.z) - 3.0
end

-- One escape helicopter per round, placed on the roof as the round starts.
local function update_heli()
	if S.heliSpawned then
		return
	end
	local hx, hy, hz = heli_spot()
	local heli = get_vehicle("heli", MODEL_HELI, hx, hy, hz, 0.0)
	if heli ~= nil then
		S.heli = heli
		S.heliSpawned = true
		S.heliPos = { x = hx, y = hy, z = hz }
	elseif vehicle_failed("heli") then
		S.heliSpawned = true -- never create a second one this round
	end
end

-- Raiders' getaway cars: one parked at every "car" mark (up to 3), all of them every round.
local function update_raider_car()
	for i, c in marks.car do
		if i > CFG.RAIDER_CARS then
			break
		end
		if not S.raiderCarDone[i] then
			local key = "rcar" .. i
			-- Marks keep the game's heading (radians); get_vehicle takes degrees.
			local car = get_vehicle(key, MODEL_RAIDER_CAR, c.x, c.y, c.z, math.deg(c.h or 0.0))
			if car ~= nil then
				Icons.on_wheels(car, c.x, c.y, c.z, c.h or 0.0)
				S.raiderCars[i] = car
				S.raiderCarDone[i] = true
			elseif vehicle_failed(key) then
				S.raiderCarDone[i] = true
			end
		end
	end
end

local function is_raider_car(v: string): boolean
	for _, car in S.raiderCars do
		if car == v then
			return true
		end
	end
	return false
end

-- Where raiders head to get in: the guards' marked spot, else the building's middle.
local function raid_target(): (number, number)
	if #marks.guard > 0 then
		return marks.guard[1].x, marks.guard[1].y
	elseif bldg_ready() then
		return bldg_center()
	end
	return CFG.MOTEL.x, CFG.MOTEL.y
end

local function tick_ai(dt: number)
	local m = CFG.MOTEL
	for _, b in S.bots do
		local role = bot_role(b)
		local h = b.handle
		if h ~= nil and valid(h) and not b.dead and not b.escaped and not b.isPlayer and not Icons.x.handsOff[h] then
			-- Every 2 s: a gun in the hand (the give is asynchronous; a third miss gives the guns again).
			if S.clock - (b.armT or 0.0) >= 2.0 then
				b.armT = S.clock
				local oka, gun = N("WEAPON::IS_PED_ARMED", "h,i32->b", h, 4)
				if oka and gun ~= true then
					local guns = CFG.GUNS[role] or CFG.GUNS.guard
					b.armN = (b.armN or 0) + 1
					if (b.armN :: number) % 3 == 0 then
						for _, w in guns do
							pcall(N, "VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", h, w, 1)
						end
					end
					pcall(N, "WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,i32,i32,i32,i32,i32->", h, guns[1], 1, 0, 0, 0, 0)
				end
			end
			local x, y, z = coords(h)
			if x ~= nil then
				local d = dist2d(x, y, m.x, m.y)
				if S.setupLeft > 0 and role ~= "police" then
					-- Setup phase: guards fortify inside, raiders wait at their spawns; no shooting yet.
					if role == "guard" and not bldg_ready() and d > CFG.BASE_RADIUS then
						move_bot_to(b, m.x, m.y, 5.0, dt)
					end
				elseif role == "guard" then
					if not bldg_ready() and d > CFG.BASE_RADIUS then
						move_bot_to(b, m.x, m.y, 5.0, dt)
					else
						engage(b, h, role) -- the building lock (status_tick) keeps them inside
					end
				elseif role == "raider" then
					local db = if b.bags < CFG.BAGS_PER_PLAYER and not Drops.botsOff then Drops.nearest(x, y, 40.0) else nil
					if db ~= nil and not engage(b, h, role) then
						move_bot_to(b, db.x, db.y, 6.0, dt) -- a fallen teammate's bag: fetch it
					elseif living_role("guard") > 0 then
						local tx, ty = raid_target()
						if not engage(b, h, role) and not Icons.x.hunt(Icons.x.T, h, role) and dist2d(x, y, tx, ty) > 4.0 then
							move_bot_to(b, tx, ty, 4.0, dt)
						end
					elseif not bag_room(b) or S.pot < CFG.ITEM_VALUE then
						local hx, hy = S.heliPos.x, S.heliPos.y
						if S.heli ~= nil and valid(S.heli) then
							local ex, ey = coords(S.heli)
							if ex ~= nil then
								hx, hy = ex, ey
							end
						end
						move_bot_to(b, hx, hy, 7.5, dt)
						if S.heli ~= nil and valid(S.heli) and dist2d(x, y, hx, hy) <= 8.0 then
							if not Icons.at_heli_height(z) then -- bots can't climb stairs: lift them to the roof
								local lx, ly = hx, hy
								for k = 0, 7 do
									local tx, ty = circle_point(hx, hy, 3.0, k * 45)
									if in_outline(tx, ty) then
										lx, ly = tx, ty
										break
									end
								end
								pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, lx, ly, S.heliPos.z, false, false, false, 0.0)
							end
							b.escaped = true
							S.roundBanked[S.raiderTeam] += b.bag
						end
					else
						local spot = nearest_loot_spot(x, y)
						if spot == nil then
							continue
						end
						move_bot_to(b, spot.x, spot.y, 6.0, dt)
						if dist2d(x, y, spot.x, spot.y) <= 2.5 then
							if #marks.loot > 0 and math.abs(z - spot.z) > 1.8 then -- bots can't climb stairs: lift them to the loot's floor
								set_ped_pos(h, spot.x, spot.y, spot.z)
							end
							b.takeT += dt
							if b.takeT >= CFG.BOT_TAKE_SECONDS then
								b.takeT = 0.0
								if S.pot >= CFG.ITEM_VALUE and spot.left > 0 and bag_room(b) then
									bag_add(b)
									spot.left -= 1
									take_loot_prop(spot)
									S.pot -= CFG.ITEM_VALUE
								end
							end
						end
					end
				elseif role == "police" and b.entered then -- out of the car
					-- The building lock is for raiders and guards only: police walk in.
					-- Outside they shoot for 4 s, then push on for 8 s (they used to stand in one shootout for a minute).
					local tx, ty = raid_target()
					local push = not in_building(x, y, z) and (S.clock + b.idx * 2.4) % 12.0 >= 4.0
					if push then
						b.target = nil
					end
					if (push or not engage(b, h, role)) and dist2d(x, y, tx, ty) > 4.0 then
						move_bot_to(b, tx, ty, if d > 40.0 then 8.0 else 4.0, dt)
					end
				end
			end
		end
	end
end

local DRIVE_STYLE = 786469 -- rushed: ignores lights, overtakes
-- Convoy: car 1's road positions (every 0.5 s). Cars 2 and 3 are kept on this trail a few seconds
-- behind it, so they never get dragged through hills (they used to fall out of the world).
type TrailPt = { x: number, y: number, z: number, h: number }
local trail: { TrailPt } = {}
local trailClock = 0.0
local CAR_GAP = 14.0 -- metres between cars along car 1's path

-- The point on car 1's path (k - 1) * CAR_GAP metres behind its newest point.
local function trail_point(k: number): TrailPt?
	local n = #trail
	if n == 0 then
		return nil
	end
	local want = (k - 1) * CAR_GAP
	local acc = 0.0
	for i = n, 2, -1 do
		local a, b = trail[i], trail[i - 1]
		local seg = dist2d(a.x, a.y, b.x, b.y)
		if acc + seg >= want then
			local t = if seg > 0 then (want - acc) / seg else 0
			return { x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t, z = a.z + (b.z - a.z) * t, h = a.h }
		end
		acc += seg
	end
	return trail[1]
end

local function put_car_on_trail(car: string, k: number): boolean
	local tp = trail_point(k)
	if tp == nil then
		return false
	end
	pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", car, tp.x, tp.y, tp.z + 0.3, false, false, false, 0.0)
	pcall(N, "ENTITY::SET_ENTITY_HEADING", "h,f32->", car, tp.h)
	return true
end

local function record_trail(dt: number)
	local lead = S.policeCars[1]
	if lead == nil or not valid(lead) then
		return
	end
	trailClock += dt
	if trailClock < 0.25 then
		return
	end
	trailClock = 0.0
	local x, y, z = coords(lead)
	if x == nil then
		return
	end
	local last = trail[#trail]
	if last == nil or dist2d(x, y, last.x, last.y) > 1.0 then
		local okh, hd = N("ENTITY::GET_ENTITY_HEADING", "h->f32", lead)
		table.insert(trail, { x = x, y = y, z = z, h = if okh and type(hd) == "number" then hd else 0.0 })
	end
end

Icons.sirenT = {} :: { [number]: number }
Icons.sirenOn = {} :: { [number]: boolean }
Icons.sirenHeard = {} :: { [number]: boolean }
Icons.redrive = {} :: { [number]: number }
-- The siren is a mode from 0 (off) to 5 on the car; SET_VEHICLE_SIREN alone never changed it. This
-- call sets it (exe: mode, blend 0-2, time; the game itself uses mode 4, blend 0, time 0, and falls
-- back to mode 1 on a car without it).
function Icons.siren(car: string)
	pcall(N, "VEHICLE::SET_VEHICLE_SIREN", "h,b->", car, true)
	pcall(N, "VEHICLE::_SET_EMERGENCY_VEHICLE_SIREN_STATE", "h,i32,i32,i32->", car, 4, 0, 0)
end

local function tick_police_car(dt: number)
	if not S.dispatchStarted then
		return
	end
	record_trail(dt)
	local m = CFG.MOTEL
	local allOut = true
	for k = 1, CFG.POLICE_CARS do
		local car = S.policeCars[k]
		local st = S.carState[k]
		-- Officers of this car.
		local crew: { Bot } = {}
		for _, b in S.bots do
			if b.team == "P" and car_of(b.idx) == k and b.handle ~= nil and valid(b.handle) and not b.dead then
				table.insert(crew, b)
			end
		end
		if crew[1] ~= nil and crew[1].isPlayer then
			continue -- your own car: you drive it
		end
		if Icons.x.car_back(Icons.x.T, k, crew) then -- it vanished before it left: another one is coming
			allOut = false
			continue
		end
		if car == nil or st == nil or not valid(car) then
			if vehicle_failed("police" .. k) or (car ~= nil and not valid(car)) then
				for _, b in crew do
					b.entered = true -- no car: they come on foot
				end
				S.policeInZone = true
			else
				allOut = false
			end
			continue
		end
		if st.arrived then
			-- Officers still sitting in it (a door blocked by the next car, the task dropped):
			-- asked again every 1.5 s, and after 4 s lifted out beside the car.
			if S.clock - st.checkT > 1.5 then
				st.checkT = S.clock
				-- Locked until every living officer has been in the building: the walk order made them get back in.
				local lock = 1
				for _, b in S.bots do
					if b.team == "P" and not b.dead and not b.wentIn and S.clock - st.arrivedAt >= 4.0 then
						lock = 2
					end
				end
				pcall(N, "VEHICLE::SET_VEHICLE_DOORS_LOCKED", "h,i32->", car, lock)
				local ax, ay, az = coords(car)
				for _, b in crew do
					local h = b.handle :: string
					if ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", h, false) then
						if S.clock - st.arrivedAt < 4.0 then
							pcall(N, "TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", h, car, 0, ZERO_HANDLE, 0, 0)
						elseif ax ~= nil and type(az) == "number" then
							pcall(N, "TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", h, false, false)
							local ox, oy = circle_point(ax, ay, 3.0, (b.idx * 72) % 360)
							pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, ox, oy, az + 0.5, false, false, false, 0.0)
							dbg(string.format("police officer %d lifted out of car %d", b.idx, k))
						end
					end
				end
			end
			continue
		end
		allOut = false
		if #crew == 0 then
			continue -- officers not in yet
		end
		local cx, cy, cz = coords(car)
		if cx == nil then
			continue
		end
		local d = dist2d(cx, cy, m.x, m.y)
		if d <= CFG.POLICE_ZONE and not S.policeInZone then
			S.policeInZone = true
			S.roundTag = "POLICE IN THE ZONE — they can't leave it now"
		end
		local driver: string? = nil
		for _, b in crew do
			if b.idx % 2 == 1 then
				driver = b.handle
			end
		end
		local need = 0
		for _, b in S.bots do
			if b.team == "P" and car_of(b.idx) == k and not b.dead then
				need += 1
			end
		end
		if not st.started and #crew < need and S.clock - st.born < 15.0 then
			continue -- wait for the whole crew
		end
		if driver ~= nil and not st.started then
			st.started = true
			st.checkT = S.clock
			st.checkD = d
			Icons.siren(car)
			-- Spread the stop points so the three cars don't pile into each other.
			local ax, ay = circle_point(m.x, m.y, 8.0 * (k - 1), 120.0 * k)
			pcall(N, "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
				driver, car, ax, ay, base_z(), 30.0, 0, Icons.POLICE[(k - 1) % #Icons.POLICE + 1].model, DRIVE_STYLE, 25.0, 0.0)
			pcall(N, "PED::SET_PED_KEEP_TASK", "h,b->", driver, true)
			local pitch, roll = Icons.tilt(car)
			local sx, sy = police_car_spot(k)
			dbg(string.format("police car %d driving to base (%d officers, %.0f m): %.0f m from its mark, %.2f m over the ground, pitch %.0f, roll %.0f", k, #crew, d,
				dist2d(cx, cy, sx, sy), Icons.height(car) or -1.0, pitch, roll))
		end
		-- Stuck for 8 s (task ignored or blocked)? Fall back to pulling the car along the ground.
		if st.started and st.fallback and S.clock - st.checkT > 8.0 then
			st.checkT = S.clock
			dbg(string.format("police car %d (pulled) at %.0f,%.0f,%.0f, %.0f m to go", k, cx, cy, cz, d))
		end
		if st.started and S.clock - (Icons.sirenT[k] or 0.0) > 2.0 then
			Icons.sirenT[k] = S.clock
			local on = ask("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", car)
			Icons.sirenHeard[k] = Icons.sirenHeard[k] or ask("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON", "h->b", car)
			if on ~= Icons.sirenOn[k] then
				Icons.sirenOn[k] = on
				dbg(string.format("police car %d siren on: %s, sound %s (%.0f m to go)", k, tostring(on), tostring(ask("VEHICLE::IS_VEHICLE_SIREN_AUDIO_ON", "h->b", car)), d))
			end
			if not on then
				Icons.siren(car)
			end
		end
		if st.started and not st.fallback and S.clock - st.checkT > 8.0 then
			dbg(string.format("police car %d at %.0f,%.0f,%.0f, %.0f m to go", k, cx, cy, cz, d))
			if st.checkD - d < 10.0 and (Icons.redrive[k] or 0) < 2 and driver ~= nil then
				-- Told to drive again, straight to the stop line on its own side of the base, before it is ever pulled.
				Icons.redrive[k] = (Icons.redrive[k] or 0) + 1
				pcall(N, "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
					driver, car, m.x + (cx - m.x) / d * 55.0, m.y + (cy - m.y) / d * 55.0, base_z(), 20.0, 0, Icons.POLICE[(k - 1) % #Icons.POLICE + 1].model, DRIVE_STYLE, 5.0, 0.0)
				pcall(N, "PED::SET_PED_KEEP_TASK", "h,b->", driver, true)
				dbg(string.format("police car %d stopped; told to drive on (%d)", k, Icons.redrive[k]))
			elseif st.checkD - d < 10.0 then
				st.fallback = true
				dbg(string.format("police car %d not moving; pulling it to the base", k))
			end
			st.checkT = S.clock
			st.checkD = d
		end
		local lead = S.policeCars[1]
		local leadSt = S.carState[1]
		local follower = k > 1 and lead ~= nil and valid(lead) and leadSt ~= nil
		local stopAt = 60.0
		-- A little slack: a pulled car stopped exactly on the line (ground snapping leaves it a hair
		-- over) never counted as arrived, and its followers waited forever.
		local arrive = d <= stopAt + 2.0
		if follower then
			-- Keep it on car 1's trail; arrive together with car 1.
			local tp = trail_point(k)
			if tp ~= nil and dist2d(cx, cy, tp.x, tp.y) > 20.0 then
				put_car_on_trail(car, k)
			end
			arrive = leadSt ~= nil and leadSt.arrived
			if arrive then
				put_car_on_trail(car, k)
			end
		elseif not arrive and (st.fallback or driver == nil) then
			local step = math.min(d - (stopAt - 1.0), 30.0 * dt)
			local nx = cx + (m.x - cx) / d * step
			local ny = cy + (m.y - cy) / d * step
			local nz = cz
			local gz, hit = WorldNav.resolve_ground_z(nx, ny, cz, cz)
			if hit then
				nz = gz + 0.8
			end
			pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", car, nx, ny, nz, false, false, false, 0.0)
		end
		if arrive then
			st.arrived = true
			st.arrivedAt = S.clock
			st.checkT = S.clock
			S.policeInZone = true
			S.policeOut = true
			S.roundTag = string.format("POLICE CAR %d ON SCENE", k)
			dbg(string.format("police car %d on scene (%d officers)", k, #crew))
			for _, b in crew do
				b.entered = true
				pcall(N, "TASK::TASK_LEAVE_VEHICLE", "h,h,i32,h,u64,i32->", b.handle, car, 0, ZERO_HANDLE, 0, 0)
			end
		end
	end
	if allOut then
		S.policeOut = true
	end
end

-- ============================================================================
-- Round flow, scoring, zones, HUD, input, cleanup  (chunk 5b)
-- ============================================================================
local BLIP_STEP = 0.1

-- Map markers for the bots you may see: your team green (the same marker is over their heads), police
-- as blue dots. Every one keeps its marker, which is moved (Icons.x.mark): removing and
-- adding them again made them flicker.
local function refresh_bot_blips()
	local mine = Icons.x.my_role()
	-- At your own height: for anything on another floor the game shows a teal up/down arrow, not the icon.
	local _, _, myZ = coords(player_ped() or "")
	local manned: { [string]: boolean } = {} -- police cars with an officer in them: the officer's dot is enough
	Icons.x.marks_begin()
	for _, b in S.bots do
		b.blip = nil
		local h = b.handle
		local role = bot_role(b)
		if h ~= nil and not b.isPlayer and not b.dead and not b.escaped and valid(h) and (Icons.x.TEST_VIEW or Icons.x.on_map(mine, role)) then
			local x, y, z = coords(h)
			if x ~= nil then
				if role == "police" and not b.entered then
					manned[S.policeCars[car_of(b.idx)] or ""] = true
				end
				if role == mine then
					b.blip = Icons.x.mark(h, x, y, z + Icons.x.HEAD, if b.down then "down" else "mate")
				elseif Icons.x.TEST_VIEW then
					b.blip = Icons.x.mark(h, x, y, z + Icons.x.HEAD, if role == "police" then "cop" else "foe")
				else
					b.blip = Icons.x.mark(h, x, y, myZ or z, role)
				end
			end
		end
	end
	local vehs: { string } = {}
	for _, car in S.policeCars do
		if not manned[car] then
			table.insert(vehs, car)
		end
	end
	for _, car in Icons.x.block.cars do
		table.insert(vehs, car)
	end
	if S.heli ~= nil then
		table.insert(vehs, S.heli)
	end
	if mine == "raider" then -- a getaway car on the move would give the raiders away
		for _, car in S.raiderCars do
			table.insert(vehs, car)
		end
	end
	for _, v in vehs do
		if valid(v) then
			local x, y, z = coords(v)
			if x ~= nil then
				local police = v ~= S.heli and not is_raider_car(v)
				Icons.x.mark(v, x, y, myZ or z, if v == S.heli then "heli" elseif police then "pcar" else "rcar", 0.9)
			end
		end
	end
	Icons.x.marks_end()
end

local STATUS_STEP = 0.2 -- seconds between death/hit/zone checks
local AI_STEP = 0.25 -- seconds between bot AI passes
local SPAWN_TIMEOUT = 60.0 -- max seconds to wait for all bots to spawn
local ROUND_END_DELAY = 6.0 -- seconds the result stays up before the next round

-- Deletes every helicopter of our model around the roof spot (also strays from older runs).
local function sweep_helis()
	local hx, hy, hz = heli_spot() -- the marked roof spot (was the motel centre + the player's height)
	local removed = 0
	for _, flag in V_FLAGS do
		for _ = 1, 4 do
			local ok, v = Icons.closest_vehicle(hx, hy, hz, 40.0, MODEL_HELI, flag)
			if not ok or not valid(v) then
				break
			end
			if not return_vehicle(v) and not remove_entity(v, false, true) then
				break
			end
			removed += 1
		end
	end
	dbg(string.format("sweep_helis removed=%d around %.0f,%.0f,%.0f", removed, hx, hy, hz))
end

-- The game's own area clear: ambient peds, animals, vehicles, helis, planes around the base.
local function clear_area()
	local m = CFG.MOTEL
	local z = ground_z()
	-- No MISC::CLEAR_AREA: it deletes the area's vehicles in the game's own deferred way, and a vehicle
	-- lookup landing on one of those half-deleted cars crashed the game (3 times, always right after it).
	-- Vehicles are removed by the vehicle sweep instead (every model, one safe delete at a time).
	pcall(N, "MISC::CLEAR_AREA_OF_PEDS", "v3,f32,b,b,b->", m.x, m.y, z, CFG.CLEAR_RADIUS, false, false, false)
	S.vlookPause = math.max(S.vlookPause, S.clock + 3.0) -- people in cars are being deleted: no lookups for 3 s
	dbg(string.format("clear_area %.0f m", CFG.CLEAR_RADIUS))
end

-- ---- Spawn blocker (VISE spawn interception): while a match runs, the game may not spawn
-- its own peds or vehicles within CLEAR_RADIUS of the base (the gang kept coming back).
-- Our own bots/cars are allowed: VISE-made spawns, plus our model for 3 s after we ask for it.
local spawnTok: { number } = {}
local spawnWasEnabled: boolean? = nil
local blocked = { ped = 0, veh = 0, seen = 0, game = 0 }

local function spawn_filter(req: any): any
	if not S.active or type(req) ~= "table" then
		return nil
	end
	blocked.seen += 1
	if req.source ~= "vise_native" and blocked.game < 6 then -- diagnostics: what the game's own spawn requests carry
		blocked.game += 1
		local parts = {}
		for k, v in req do
			table.insert(parts, tostring(k) .. "=" .. tostring(v))
		end
		dbg("spawn request seen: " .. table.concat(parts, " "))
	end
	if req.source == "vise_native" then
		return nil
	end
	local x, y = req.x, req.y
	if type(x) ~= "number" or type(y) ~= "number" then
		return nil
	end
	if dist2d(x, y, CFG.MOTEL.x, CFG.MOTEL.y) > CFG.CLEAR_RADIUS + 20.0 then
		return nil
	end
	local k = model_key(req.model)
	if k ~= nil and allowUntil[k] ~= nil and S.clock <= allowUntil[k] then
		return nil -- one of ours, just requested
	end
	if req.kind == "vehicle" then
		blocked.veh += 1
	else
		blocked.ped += 1
	end
	return "block"
end

local function spawn_block_on()
	if #spawnTok > 0 or not SpawnHooks.available() then
		if not SpawnHooks.available() then
			dbg("spawn blocker: VISE spawn interception unavailable")
		end
		return
	end
	if not SpawnHooks.is_enabled() then
		spawnWasEnabled = false
		SpawnHooks.set_enabled(true)
	end
	for _, kind in { "ped", "vehicle" } do
		local tok: any, err: any
		if kind == "ped" then
			tok, err = SpawnHooks.on_ped(spawn_filter, 100)
		else
			tok, err = SpawnHooks.on_vehicle(spawn_filter, 100)
		end
		if type(tok) == "number" then
			table.insert(spawnTok, tok)
		else
			dbg("spawn blocker failed (" .. kind .. "): " .. tostring(err))
		end
	end
	local st = SpawnHooks.stats()
	dbg(string.format("spawn blocker on (%d filters, ped hook %s, vehicle hook %s)", #spawnTok,
		tostring(st and st.game_ped_hook_active), tostring(st and st.game_vehicle_hook_active)))
end

local function spawn_block_off()
	for _, tok in spawnTok do
		SpawnHooks.remove(tok)
	end
	spawnTok = {}
	if spawnWasEnabled == false then
		SpawnHooks.set_enabled(false)
	end
	spawnWasEnabled = nil
	local stt = SpawnHooks.stats()
	local parts = {}
	if type(stt) == "table" then
		for k, v in stt :: any do
			table.insert(parts, tostring(k) .. "=" .. tostring(v))
		end
	end
	dbg(string.format("spawn blocker off (blocked %d peds, %d vehicles; requests seen %d, game ones logged %d; stats %s)", blocked.ped, blocked.veh, blocked.seen, blocked.game, table.concat(parts, " ")))
	blocked.ped, blocked.veh, blocked.seen, blocked.game = 0, 0, 0, 0
end

local function player_vehicle(): string?
	local me = player_ped()
	if me ~= nil then
		local ok, v = N("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", me, false)
		if ok and valid(v) then
			return v
		end
	end
	return nil
end

-- ============================================================================
-- Taking drugs: the game's OWN loot interaction does the work (its prompt, pickup animation
-- and bag). The mod only decides who may loot (raiders, once the setup is over, while their
-- bag is under $20k) and books each package the player takes ($5k each, one bag of $20k).
-- ============================================================================
local PROMPT_RANGE = 3.0 -- the game shows its prompt about this close (self-test)
local CREDIT_RANGE = 4.0 -- a package that leaves its place this close to you went into your bag
local function money(n: number): string
	local digits = tostring(math.floor(n))
	local out = string.reverse((string.gsub(string.reverse(digits), "(%d%d%d)", "%1,")))
	if string.sub(out, 1, 1) == "," then
		out = string.sub(out, 2)
	end
	return out
end

local function me_bot(): Bot?
	for _, b in S.bots do
		if b.isPlayer then
			return b
		end
	end
	return nil
end

-- ENTITY::_PREVENT_ENTITY_INTERACTION (h, b): signature read from the game's handler code.
local function set_lootable(h: string, on: boolean)
	if blockedNow[h] == not on then
		return
	end
	blockedNow[h] = not on
	pcall(N, "ENTITY::_PREVENT_ENTITY_INTERACTION", "h,b->", h, not on)
end

local function prompts_clear()
	for h in blockedNow do
		if valid(h) then
			pcall(N, "ENTITY::_PREVENT_ENTITY_INTERACTION", "h,b->", h, true)
		end
	end
	blockedNow = {}
	home = {}
	S.prompts_up = 0
end

-- Round over / match stopped.
local function loot_reset(_bagOff: boolean)
	prompts_clear()
end

local function credit(b: Bot, sp: LootSpot, h: string, how: string)
	local i = table.find(sp.props, h)
	if i ~= nil then
		table.remove(sp.props, i)
	end
	local lay = home[h]
	home[h] = nil
	blockedNow[h] = nil
	if lay ~= nil then
		Icons.wake_goods(sp, lay.x, lay.y) -- one that lay on it falls
	end
	local label = propLabel[h] or "DRUGS"
	propLabel[h] = nil
	if sp.left <= 0 or S.pot < CFG.ITEM_VALUE or not bag_room(b) then
		Icons.x.past += 1
		dbg(string.format("a %s went past the limit (%s): not counted", label, how))
		return
	end
	bag_add(b)
	if valid(h) then -- the game's pickup may be called off half-way: the package is in the bag, so its object goes
		Icons.leftovers[h] = S.clock + 2.5
	end
	if b.isPlayer then
		S.cash.takeT = S.clock
		table.insert(Icons.x.takes, S.clock)
		Drops.bag_diag(label .. " taken")
	end
	sp.left -= 1
	if sp.left <= 0 and Icons.x.lootBlips[sp] ~= nil then -- nothing left there
		remove_blip(Icons.x.lootBlips[sp])
		Icons.x.lootBlips[sp] = nil
	end
	S.pot -= CFG.ITEM_VALUE
	S.promptsMade += 1 -- packages booked (self-test)
	-- The counter is Icons.x.bag_draw; a message only when nothing more fits.
	if b.isPlayer and not bag_room(b) then
		pcall(vise.subtitle.show, Icons.full_text(b), 3000)
	end
	dbg(string.format("took %s (%s): %d bag(s), $%d, pot $%d, bags this round %d/%d", label, how, b.bags, b.bag, S.pot, S.bagsOut, CFG.BAGS_PER_ROUND))
end

-- The control behind the game's F prompt (place 677 in its table, name unknown; learnt from a real press).
-- _PREVENT_ENTITY_INTERACTION alone did not stop a player (2026-12-22: 4 packages taken past two full
-- bags), so while you may take nothing it is kept from the game as long as you stand by the goods.
Icons.PICKUP_KEYS = { 0xF2BB78BB }
function Icons.shut_pickup(mx: number, my: number, mz: number, may: boolean)
	local near = false
	for _, sp in S.lootSpots do
		for _, h in sp.props do
			local hx, hy, hz = coords(h)
			if hx ~= nil and dist2d(mx, my, hx, hy) <= PROMPT_RANGE + 1.0 and math.abs(mz - hz) <= 3.0 then
				near = true
				break
			end
		end
	end
	if S.lootTest and near then
		local on = {}
		for _, c in Icons.PICKUP_KEYS do
			if ask("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, c) then
				table.insert(on, string.format("%08X", c))
			end
		end
		local now = table.concat(on, " ") .. (if vise.input.is_down("F") then " F" else "") .. (if may then "" else " (shut)")
		if now ~= Icons.pressed then
			Icons.pressed = now
			dbg("loot practice: pickup controls " .. now)
		end
	end
	if may or not near then
		Icons.shutSaid = false
		return
	end
	for _, c in Icons.PICKUP_KEYS do
		pcall(N, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false)
	end
	Icons.shutT = S.clock
	if not Icons.shutSaid then
		Icons.shutSaid = true
		dbg("pickup button shut: you may take nothing here")
	end
end

local function loot_tick(dt: number)
	pcall(function()
		Icons.x.bag2_tick(dt, Icons.x.T)
	end)
	local b = me_bot()
	local me = player_ped()
	local raider = S.active and S.state == "active" and b ~= nil and bot_role(b) == "raider" and not b.dead and not b.escaped
	local allow = raider and S.setupLeft <= 0 and b ~= nil and bag_room(b) and S.pot >= CFG.ITEM_VALUE
	local mx, my, mz = nil, 0.0, 0.0
	if me ~= nil then
		mx, my, mz = coords(me)
	end
	-- Wallet guard: the game pays cash for goods it loots; the mode books them into the bag
	-- instead, so any rise of your cash next to the goods (or just after a take) is taken back.
	if S.active and S.state == "active" and S.clock - S.cash.t >= 0.2 then
		S.cash.t = S.clock
		local okc, bal = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", 0x96F2DE61, 0) -- PATHSET_PLAYER_CURRENCY
		if okc and type(bal) == "number" and bal >= 0 then
			local near = false
			if mx ~= nil then
				for _, sp in S.lootSpots do
					if dist2d(mx, my, sp.x, sp.y) <= 6.0 and math.abs(mz - sp.z) <= 4.0 then
						near = true
					end
				end
			end
			local last = S.cash.last
			if last >= 0 and bal > last and (near or S.clock - S.cash.takeT < 6.0) then
				local extra = bal - last
				local okb, nb = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", 0x96F2DE61, -extra)
				S.cash.back += extra
				dbg(string.format("wallet guard: the game paid $%d for goods; taken back (cash %s)", extra, tostring(if okb then nb else "?")))
				bal = last
			end
			S.cash.last = bal
		end
	elseif not S.active then
		S.cash.last = -1
	end
	if S.forceTake then -- self-test: the game takes the package nearest you (it vanishes)
		S.forceTake = false
		local best, bestD = nil, 3.0
		if mx ~= nil then
			for _, sp in S.lootSpots do
				for _, h in sp.props do
					local hx, hy = coords(h)
					if hx ~= nil and dist2d(mx, my, hx, hy) < bestD and not blockedNow[h] then
						best, bestD = h, dist2d(mx, my, hx, hy)
					end
				end
			end
		end
		if best ~= nil then
			delete_object(best)
			if valid(best) then
				pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", best, mx or 0.0, my, (mz or 0.0) + 40.0, false, false, false, 0.0)
			end
		end
	end
	for h, at in Icons.leftovers do
		if S.clock >= at then
			Icons.leftovers[h] = nil
			if valid(h) then
				delete_object(h)
			end
		end
	end
	-- Standing at the goods with no room: say why nothing can be taken (every 6 s).
	if raider and b ~= nil and S.setupLeft <= 0 and mx ~= nil and not allow and S.pot >= CFG.ITEM_VALUE and S.clock - Icons.hintT >= 6.0 then
		for _, sp in S.lootSpots do
			if sp.left > 0 and dist2d(mx, my, sp.x, sp.y) <= PROMPT_RANGE and math.abs(mz - sp.z) <= 2.5 then
				Icons.hintT = S.clock
				pcall(vise.subtitle.show, Icons.full_text(b), 3000)
			end
		end
	end
	-- Guards (and anyone who may not loot): the packages are shut again every second, in case the game reopened one.
	if not allow and S.clock - Icons.blockT >= 1.0 then
		Icons.blockT = S.clock
		for _, sp in S.lootSpots do
			for _, h in sp.props do
				blockedNow[h] = nil
			end
		end
	end
	local up = 0
	for _, sp in S.lootSpots do
		local i = #sp.props
		while i >= 1 do
			local h = sp.props[i]
			local hm = home[h]
			local gone = not valid(h)
			local why = if gone then "gone" else ""
			local hx, hy, hz = nil, 0.0, 0.0
			if not gone then
				hx, hy, hz = coords(h)
				if Icons.putBack[h] then
					Icons.putBack[h] = nil
					hm = nil -- moved by the mod: its place is measured afresh
				end
				if hm == nil and hx ~= nil then
					hm = { x = hx, y = hy, z = hz }
					home[h] = hm
				end
				-- Goods have physics: one that is kicked or rolls moves a little per tick and stays loot.
				-- Picked up: in someone's hand, or gone from its place in one tick.
				if hm ~= nil and hx ~= nil and (dist2d(hx, hy, hm.x, hm.y) > 1.2 or math.abs(hz - hm.z) > 1.2) then
					why = "picked up"
				elseif ask("ENTITY::IS_ENTITY_ATTACHED_TO_ANY_PED", "h->b", h) then
					why = "in a hand"
				elseif ask("ENTITY::_IS_ENTITY_FULLY_LOOTED", "h->b", h) then
					why = "looted"
				elseif me ~= nil then
					local okp, lp = N("ENTITY::_FIND_ENTITY_LOOTING_PED", "h->h", h)
					if okp and lp == me then
						why = "being looted"
					end
				end
			end
			if why == "" and hm ~= nil and hx ~= nil then
				hm.x, hm.y, hm.z = hx, hy, hz
			end
			if why ~= "" then
				local near = hm ~= nil and mx ~= nil and dist2d(mx, my, hm.x, hm.y) <= CREDIT_RANGE and math.abs(mz - hm.z) <= 3.0
				if raider and near and b ~= nil then
					credit(b, sp, h, why)
				elseif gone then
					table.remove(sp.props, i) -- vanished away from the player: just forget it
					home[h] = nil
					blockedNow[h] = nil
				else
					set_lootable(h, false) -- moved/looted with no raider at hand: keep it shut
				end
			else
				set_lootable(h, allow)
				if allow and mx ~= nil and hx ~= nil and dist2d(mx, my, hx, hy) <= PROMPT_RANGE and math.abs(mz - hz) <= 2.5 then
					up += 1
				end
			end
			i -= 1
		end
	end
	if me ~= nil and mx ~= nil and S.active and S.state == "active" then
		Icons.shut_pickup(mx, my, mz, allow and b ~= nil and bag_room(b) and S.pot >= CFG.ITEM_VALUE)
	end
	if S.active then
		Icons.x.f_watch(S, allow == true, up)
	end
	S.prompts_up = up -- packages in reach that the game may offer you right now
end

local function clear_round_entities()
	pending = {}
	Drops.clear()
	vslots = {}
	vrefused = {}
	walks = {}
	local mine = player_vehicle()
	local function del_vehicle(v: string?): string
		if v == nil then
			return "none"
		elseif v == mine then -- deleting the car you sit in crashes the game
			return "kept (you are using it)"
		end
		if return_vehicle(v) then
			return "kept for the next round"
		end
		return if remove_entity(v, false, true) then "deleted" else "parked"
	end
	for _, b in S.bots do
		if not b.isPlayer then
			local bh = b.handle
			if bh ~= nil then
				census.past[bh] = true
			end
			local wasDead = bh ~= nil and valid(bh) and ask("ENTITY::IS_ENTITY_DEAD", "h->b", bh)
			local gone = remove_entity(bh, true, true) -- old bots must not linger (they look like the gang)
			if wasDead or not gone then
				dbg(string.format("round end: bot %s%d dead=%s deleted=%s", b.team, b.idx, tostring(wasDead), tostring(gone)))
			end
		end
		del_vehicle(b.veh)
		b.handle = nil
		b.veh = nil
		b.bag = 0
		b.bags = 0
		b.fill = {}
		b.takeT = 0.0
		b.escaped = false
		b.dead = false
		b.health = -1
		b.entered = false
		b.inZone = nil
		b.wentIn = nil
		b.hitAt = nil
		b.shotAt = nil
		b.blip = nil
		b.target = nil
		b.last = nil
		b.hist = nil
		b.lastOut = nil
	end
	for _, car in S.policeCars do
		del_vehicle(car)
	end
	dbg("round heli: " .. del_vehicle(S.heli))
	for _, car in S.raiderCars do
		del_vehicle(car)
	end
	for _, car in Icons.x.block.cars do
		del_vehicle(car)
	end
	for _, st in Icons.x.block.strips do
		for _, h in st.hs do
			delete_object(h)
		end
	end
	Icons.x.block = { cars = {}, done = {}, strips = {}, lockAt = {}, locked = {} }
	S.policeCars = {}
	S.carState = {}
	Icons.x.carLost = {}
	trail = {}
	trailClock = 0.0
	S.raiderCars = {}
	S.vehProtect = {}
	S.carSettle = {}
	S.heli = nil
	sweep_helis()
	clear_blips()
	propJobs = {}
	loot_reset(false)
	propLabel = {}
	Icons.landing = {}
	Icons.wokeSpot = {}
	Icons.putBack = {}
	Icons.leftovers = {}
	for _, sp in S.lootSpots do
		for _, h in sp.props do
			delete_object(h)
		end
		sp.props = {}
	end
end

local function reset_round_state()
	S.pot = CFG.POT
	S.bagsOut = 0
	S.t_round = 0.0
	S.firstHit = false
	S.policeTimer = -1.0
	S.policeArrived = false
	S.dispatchStarted = false
	S.heliSpawned = false
	S.raiderCarDone = {}
	S.setupLeft = 0.0
	S.raiderLock = false
	S.sweepDone = false
	S.policeInZone = false
	S.guardsDead = false
	S.guardsSeen = false
	S.raidersIn = false
	S.roundEndTimer = 0.0
	S.policeOut = false
	S.clearClock = 0.0
	S.driveStarted = false
	S.driveFallback = false
	S.aiClock = 0.0
	S.statClock = 0.0
	S.stateClock = 0.0
	S.roundBanked = { A = 0, B = 0, P = 0 }
	S.heliPos = { x = 0.0, y = 0.0, z = 0.0 }
end

local function place_player(b: Bot)
	local me = player_ped()
	if me == nil then
		return
	end
	b.handle = me
	b.health = -1
	local role = bot_role(b)
	pcall(N, "PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", me, group_of(role))
	local okg, pg = N("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", me)
	dbg(string.format("player group now %s (wanted %s = %s; guard %s raider %s police %s own %s)", tostring(if okg then pg else "?"),
		role, tostring(group_of(role)), tostring(S.relG), tostring(S.relR), tostring(S.relP), tostring(S.origGroup)))
	-- Belt and braces in case the player's group cannot be changed: tie the player's own
	-- group to the teams too (friend of own team, enemy of the others), and no friendly fire.
	if S.origGroup ~= 0 then
		for _, other in { "guard", "raider", "police" } do
			local rel = if other == role then REL_COMPANION else REL_HATE
			pcall(N, "PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", rel, S.origGroup, group_of(other))
			pcall(N, "PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", rel, group_of(other), S.origGroup)
		end
	end
	-- One group per entity (see equip_bot): your own team's, so teammates cannot hurt you.
	pcall(N, "ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP", "h,b,u32->", me, false, group_of(role))
	if ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) then
		pcall(N, "TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", me, false, false)
	end
	if b.spawnMarked and not ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) then
		set_ped_pos(me, b.spawn.x, b.spawn.y, b.spawn.z) -- only move the player to a spot they marked
	end
end

local function start_round()
	Icons.x.police_home(Icons.x.T)
	clear_round_entities()
	Drops.strip_bag() -- last round's bag is off your shoulder
	if S.round > 0 then
		Icons.x.goods_do("clean") -- and its goods out of the game's inventory
	end
	reset_round_state()
	S.round += 1
	-- Guards & Raiders swap every round (A guards on odd rounds); Police never swap.
	if S.round % 2 == 1 or S.lootTest then
		S.guardTeam, S.raiderTeam = "A", "B"
	else
		S.guardTeam, S.raiderTeam = "B", "A"
	end
	init_loot_spots()
	assign_round_spawns()
	setup_relationships()
	for _, b in S.bots do
		if b.isPlayer and b.team ~= "P" then -- (police: once the call comes, Icons.x.police_go)
			place_player(b)
		end
	end
	sweep_loot_props()
	Icons.x.down.reset(Icons.x.T)
	Icons.gear.round_start()
	queue_loot_props()
	for _, sp in S.lootSpots do
		Icons.x.lootBlips[sp] = add_blip_at(sp.x, sp.y, sp.z + 0.5, COL.OBJECTIVE, 0.7, "loot") -- on the map, and in the world through walls
	end
	local m = CFG.MOTEL
	local z = base_z()
	S.state = "spawning"
	S.roundTag = string.format("ROUND %d/%d — Team %s guards, Team %s raids", S.round, CFG.ROUNDS, S.guardTeam, S.raiderTeam)
end

local function stop_match(restore: boolean)
	if S.active then
		Icons.x.police_home(Icons.x.T)
	end
	clear_round_entities()
	if S.active then
		Drops.strip_bag()
		Icons.x.down.reset(Icons.x.T)
		Icons.gear.match_end()
		Icons.x.goods_do("clean")
	end
	loot_reset(true)
	-- Give hidden world peds/vehicles back to the game only when the script unloads; a restart (6)
	-- keeps them hidden so they don't pop back into the base.
	if restore then
		restore_hidden()
	end
	local me = player_ped()
	if me ~= nil then
		for _, grp in { S.relG, S.relR, S.relP } do
			pcall(N, "ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP", "h,b,u32->", me, true, grp)
		end
	end
	if me ~= nil and S.origGroup ~= 0 then
		for _, grp in { S.relG, S.relR, S.relP } do
			pcall(N, "PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", REL_NEUTRAL, S.origGroup, grp)
			pcall(N, "PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", REL_NEUTRAL, grp, S.origGroup)
		end
		pcall(N, "PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", me, S.origGroup)
		S.origGroup = 0
	end
	spawn_block_off()
	Icons.x.doors_restore()
	S.walkModels = {}
	pcall(N, "PLAYER::SET_MAX_WANTED_LEVEL", "i32->", 6) -- the game's normal cap again
	S.active = false
	S.lootTest = false
	S.state = "idle"
	S.round = 0
	S.roundTag = ""
	S.winner = ""
end

local function start_match()
	local me = player_ped()
	local m = CFG.MOTEL
	if me ~= nil then
		local px, py, pz = coords(me)
		if px ~= nil then
			if not S.active then
				local far = dist2d(px, py, m.x, m.y) > 300.0 and marks.raider[1] -- as police you wait near the motel
				Icons.x.waitAt = far or { x = px, y = py, z = pz }
			end
			dbg(string.format("start_match player=%.1f,%.1f,%.1f dist_to_motel=%.0f", px, py, pz, dist2d(px, py, m.x, m.y)))
		end
	end
	if me ~= nil then
		local x, y = coords(me)
		if x ~= nil and dist2d(x, y, m.x, m.y) > 1200.0 then
			S.roundTag = "Go to La Cascara Motel (-6866, 3958) first, then press 7"
			return
		end
	end
	if S.active then
		stop_match(false)
	end
	S.active = true
	Icons.gear.match_start()
	Icons.x.goods_do("note") -- the drugs you own already: never removed
	Drops.kits0 = if me ~= nil then Drops.kits(me) else {} -- what you wear yourself: never taken off
	S.banked = { A = 0, B = 0, P = 0 }
	S.round = 0
	S.winner = ""
	S.policeDist = CFG.POLICE_STANDOFF
	pcall(N, "PLAYER::SET_MAX_WANTED_LEVEL", "i32->", 0) -- no game wanted level during a match
	local mePed = player_ped()
	if mePed ~= nil then
		pcall(N, "PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", mePed)
	end
	setup_relationships()
	spawn_block_on()
	build_roster()
	start_round()
end

local function winner_label(): string
	local a, b, p = S.banked.A, S.banked.B, S.banked.P
	if p > a and p > b then
		return "POLICE WIN"
	elseif a > b then
		return "TEAM A WINS"
	elseif b > a then
		return "TEAM B WINS"
	end
	return "DRAW"
end

local function end_round(reason: string)
	if S.state ~= "active" then
		return
	end
	local guardsAlive = living_role("guard")
	local raidersActive = living_role("raider")
	local policeAlive = living_role("police")
	-- Police confiscate 25% of what is LEFT in the base when they took out both squads, or when
	-- raiders got away past them (heli or 1 km street escape) — police lose those raiders.
	local escaped = false
	for _, b in S.bots do
		if b.escaped then
			escaped = true
		end
	end
	local confiscated = 0
	local policeWon = policeAlive > 0 and raidersActive == 0 and guardsAlive == 0
	if reason ~= "timeout" and S.dispatchStarted and (policeWon or escaped) then
		confiscated = math.floor(S.pot * CFG.CONFISCATE_PCT)
	end
	-- Raiders keep what they carried out; guards keep what is left in the base.
	S.banked[S.raiderTeam] += S.roundBanked[S.raiderTeam]
	S.banked[S.guardTeam] += S.pot - confiscated
	S.banked.P += confiscated
	S.roundBanked.P = confiscated
	S.roundTag = string.format(
		"ROUND %d OVER (%s) — raiders took $%d, guards kept $%d, police seized $%d",
		S.round,
		reason,
		S.roundBanked[S.raiderTeam],
		S.pot - confiscated,
		confiscated
	)
	S.state = "round_end"
	S.stateClock = 0.0
end

-- First real hit (starts the police timer): a hit by someone of another team, deadly or not.
-- The game's own damage record was never seen to name an attacker in tests, so an enemy who fired in
-- the last 1.5 s, or stands within reach (melee), counts too. A fall or a bump alone has neither.
-- how = "hit" | "death".
function Icons.enemy_hit(b: Bot, h: string): boolean
	if b.hitAt ~= nil and S.clock - b.hitAt <= 1.0 then
		return true -- the player: seen by protect_player_from_team, which clears the game's record
	end
	local role = bot_role(b)
	local x, y, z = coords(h)
	for _, o in S.bots do
		local oh = o.handle
		if o ~= b and oh ~= nil and bot_role(o) ~= role and valid(oh) then
			if (o.shotAt ~= nil and S.clock - o.shotAt <= 1.5)
				or ask("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", h, oh, true, true) then
				return true
			end
			local ox, oy, oz = coords(oh)
			if not o.dead and x ~= nil and ox ~= nil and dist2d(x, y, ox, oy) <= 2.5 and math.abs(z - oz) <= 2.0 then
				return true
			end
		end
	end
	return false
end

-- Every frame until the first hit: who is firing (a single shot is too short for the status step).
function Icons.watch_shots()
	if S.state ~= "active" or (S.firstHit and Icons.fightAt == 0.0) then
		return
	end
	for _, b in S.bots do
		local h = b.handle
		if h ~= nil and not b.dead and ask("PED::IS_PED_SHOOTING", "h->b", h) then
			b.shotAt = S.clock
		end
	end
end

function Icons.first_hit(b: Bot, h: string, how: string)
	if S.firstHit or not valid(h) then
		return
	end
	if S.setupLeft > 0 then
		pcall(N, "ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", h) -- setup hits never count, not even later
		b.hitAt = nil
	elseif Icons.enemy_hit(b, h) then
		S.firstHit = true
		S.policeTimer = 0.0
		S.roundTag = "FIRST HIT — police dispatch in 60 s"
		Icons.firstHitBy = string.format("%s %s%d", how, b.team, b.idx)
		dbg("first hit: " .. Icons.firstHitBy)
	end
end

local function clamp_to_radius(h: string, x: number, y: number, z: number, r: number)
	local m = CFG.MOTEL
	local d = dist2d(x, y, m.x, m.y)
	if d < 1.0 then
		return
	end
	set_ped_pos(h, m.x + (x - m.x) / d * r, m.y + (y - m.y) / d * r, z)
end

-- Back to the last allowed spot (building lock-in). Raiders without one go to the building's
-- middle; guards to their spawn.
-- Snap-back: where this ped stood about 1 s ago on the allowed side of the line (inside = true:
-- in the building). A vault or a slide over the line is undone in one jump, not pushed at the wall.
local function pos_1s_ago(b: Bot, inside: boolean): { x: number, y: number, z: number }?
	local hist = b.hist
	if hist == nil then
		return nil
	end
	local pick, oldest = nil, nil
	for i = #hist, 1, -1 do
		local e = hist[i]
		if e.inside == inside then
			oldest = e
			if pick == nil and S.clock - e.t >= 1.0 then
				pick = e
			end
		end
	end
	local p = pick or oldest
	if p ~= nil then
		-- start the record again from there, so a second crossing goes back to the same safe spot
		b.hist = { { x = p.x, y = p.y, z = p.z, t = p.t, inside = inside } }
		return { x = p.x, y = p.y, z = p.z }
	end
	return nil
end

local function put_back(h: string, b: Bot, raider: boolean)
	local p = pos_1s_ago(b, true) or b.last
	local x, y, z
	if p ~= nil then
		x, y, z = p.x, p.y, p.z
	elseif raider then
		x, y = bldg_center()
		z = bldg_ground_z()
	else
		x, y, z = b.spawn.x, b.spawn.y, b.spawn.z
		if bldg_ready() and not in_outline(x, y) then -- a guard spawn out in the prep zone
			x, y = bldg_center()
			z = bldg_ground_z()
		end
	end
	set_ped_pos(h, x, y, z)
	pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, 0.0)
	if b.isPlayer then
		dbg(string.format("you crossed the building line: put back where you were 1 s ago (%.1f,%.1f,%.1f)", x, y, z))
	end
end

-- Deaths, first real hit, dispatch timer, zone locks, street escape, round-end checks.
local function status_tick(dt: number)
	local m = CFG.MOTEL
	-- Every 0.1 s: where each ped stands and on which side of the line (for the snap-back).
	local function remember(b: Bot, x: number, y: number, z: number, inside: boolean)
		local hist: { { x: number, y: number, z: number, t: number, inside: boolean } } = b.hist or {}
		b.hist = hist
		local last = hist[#hist]
		if last == nil or S.clock - last.t >= 0.1 then
			table.insert(hist, { x = x, y = y, z = z, t = S.clock, inside = inside })
			while #hist > 25 do
				table.remove(hist, 1)
			end
		end
	end
	for _, b in S.bots do
		local h = b.handle
		if h ~= nil and not b.dead and not b.escaped then
			if not valid(h) or ask("ENTITY::IS_ENTITY_DEAD", "h->b", h) then
				b.dead = true
				Icons.first_hit(b, h, "death") -- a first shot that kills counts too
				dbg(string.format("bot %s%d died (%s): %d bag(s), $%d", b.team, b.idx, bot_role(b), b.bags, b.bag))
				if b.bags > 0 then
					local dx, dy, dz = coords(h)
					if dx == nil then
						local okd, ex, ey, ez = N("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, false)
						if okd and type(ex) == "number" then
							dx, dy, dz = ex, ey, ez
						end
					end
					local l = b.seen or b.last
					if dx == nil and l ~= nil then
						dx, dy, dz = l.x, l.y, l.z
					end
					if dx == nil then
						dbg(string.format("raider %s%d died with a bag but nowhere to drop it", b.team, b.idx))
					end
					Drops.drop(b, dx, dy, dz)
				end
			else
				local ok, hp = N("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
				if ok and type(hp) == "number" then
					if b.health >= 0 and hp < b.health then
						Icons.first_hit(b, h, "hit")
					end
					b.health = hp
				end
				local x, y, z = coords(h)
				if x ~= nil then
					b.seen = { x = x, y = y, z = z }
					local d = dist2d(x, y, m.x, m.y)
					local role = bot_role(b)
					if Icons.x.floor_gate(b, h, x, y, z) then
						continue -- was in a closed floor zone: just moved out of it
					end
					if Icons.x.handsOff[h] then
						continue -- the test drives this one
					end
					if role == "raider" then
						local inside = if bldg_ready() then in_building(x, y, z) else d <= CFG.BASE_RADIUS
						if S.guardsDead and b.isPlayer and S.heli ~= nil and valid(S.heli) and Icons.at_heli_height(z) and dist2d(x, y, S.heliPos.x, S.heliPos.y) <= 12.0 then
							b.escaped = true -- player reached the helicopter
							S.roundBanked[S.raiderTeam] += b.bag
						elseif S.guardsDead and d > CFG.POLICE_ZONE then
							b.escaped = true -- street escape: crossed the 1 km line
							S.roundBanked[S.raiderTeam] += b.bag
						elseif S.setupLeft > 0 and (in_building(x, y, z, CFG.SETUP_MARGIN) or Icons.x.in_prep(x, y, z, CFG.SETUP_MARGIN)) then
							-- Setup phase: the building belongs to the guards until the timer runs out.
							local o = pos_1s_ago(b, false) or b.lastOut
							if o ~= nil then
								set_ped_pos(h, o.x, o.y, o.z)
							else
								local ox, oy = outside_point(x, y, if Icons.x.in_prep(x, y, z, CFG.SETUP_MARGIN) then marks.prepzone else nil)
								set_ped_pos(h, ox, oy, if bldg_ready() then bldg_ground_z() + 0.5 else z)
							end
						elseif not S.guardsDead and on_roof(x, y, z) then
							put_back(h, b, true) -- the roof opens to raiders only once every guard is dead
						elseif inside then
							if not b.entered and b.isPlayer and S.setupLeft <= 0 and not S.guardsDead then
								S.roundTag = "YOU'RE IN — no way out until every guard is dead"
								pcall(vise.subtitle.show, "You're in: no way out until every guard is dead", 3000)
							end
							b.entered = true
							S.raidersIn = true
							b.last = { x = x, y = y, z = z }
							remember(b, x, y, z, true)
						elseif S.setupLeft > 0 then
							b.lastOut = { x = x, y = y, z = z }
							remember(b, x, y, z, false)
						elseif (S.raiderLock or b.entered) and not S.guardsDead then
							-- Locked in: a raider who got inside stays inside until all guards are dead
							-- (each raider from the moment they enter, not only once the whole team is in).
							if bldg_ready() then
								put_back(h, b, true)
							elseif d > CFG.BASE_RADIUS + 2.0 then
								clamp_to_radius(h, x, y, z, CFG.BASE_RADIUS)
							end
						end
					elseif role == "guard" then
						if bldg_ready() then
							-- Guards: inside the building on any floor (setup and after), never on the roof.
							if in_building(x, y, z) and not on_roof(x, y, z) then
								b.last = { x = x, y = y, z = z }
								remember(b, x, y, z, true)
							elseif not on_roof(x, y, z) and Icons.x.in_prep(x, y, z) then
								remember(b, x, y, z, true) -- out in the prep zone: allowed until the prep is over
								if b.isPlayer and S.setupLeft <= 6.0 and not Icons.x.prepWarned then
									Icons.x.prepWarned = true
									pcall(vise.subtitle.show, "Prep is almost over: get back inside the building", 4000)
								end
							else
								put_back(h, b, false)
							end
						elseif d > CFG.BASE_RADIUS + 2.0 then
							clamp_to_radius(h, x, y, z, CFG.BASE_RADIUS)
						end
					elseif role == "police" then -- each officer from the moment they are in
						if d <= CFG.POLICE_ZONE then
							b.inZone = true
							if not b.wentIn and in_building(x, y, z) then
								b.wentIn = true
								dbg(string.format("police officer %d is in the building", b.idx))
							end
						elseif b.inZone then
							clamp_to_radius(h, x, y, z, CFG.POLICE_ZONE - 2.0)
						end
					end
				end
			end
		end
	end
	S.cnt = { g = living_role("guard"), r = living_role("raider"), p = living_role("police") }
	if S.cnt.g > 0 then
		S.guardsSeen = true
	end
	if S.cnt.g == 0 and S.guardsSeen and not S.guardsDead then
		S.guardsDead = true
		if S.raiderLock then
			S.raiderLock = false
			S.roundTag = "ALL GUARDS DOWN — building unlocked, grab the bags and get out"
		end
	end
	-- Lock the raiders in once every living raider is inside the building.
	if not S.raiderLock and not S.guardsDead and S.cnt.r > 0 then
		local all = true
		for _, b in S.bots do
			if bot_role(b) == "raider" and b.handle ~= nil and not b.dead and not b.escaped and not b.entered then
				all = false
			end
		end
		if all then
			S.raiderLock = true
			S.roundTag = "RAIDERS LOCKED IN — no way out until every guard is dead"
			dbg("raiders locked in")
		end
	end
	protect_empty_vehicles()
	if S.firstHit and not S.dispatchStarted then
		S.policeTimer += dt
		if S.policeTimer >= CFG.POLICE_DELAY then
			S.dispatchStarted = true
			S.roundTag = "POLICE DISPATCHED — 2 km out"
		end
	end
	if S.cnt.r == 0 then
		end_round(if S.guardsDead then "raiders out" else "raiders wiped")
	elseif S.t_round >= CFG.ROUND_TIME then
		end_round("timeout")
	end
end

local function round_tick(dt: number)
	S.blipClock += dt
	if S.blipClock >= BLIP_STEP and (S.state == "spawning" or S.state == "active") then
		S.blipClock = 0.0
		refresh_bot_blips()
	end
	if S.state == "spawning" then
		S.stateClock += dt
		S.clearClock += dt
		if S.stateClock - dt <= 0.0 then
			begin_vehicle_sweep()
			clear_area()
		elseif S.stateClock >= 1.5 and S.stateClock - dt < 1.5 then
			clear_area() -- second pass for anything that streamed back in
		end
		-- The sweeps look entities up by distance: never in the same moment the game's own area
		-- clear (0 s and 1.5 s) is deleting things, or a lookup can land on a half-deleted one
		-- (that crashed the game once).
		if S.stateClock >= 2.0 then
			vehicle_sweep_tick()
			clear_gang()
		end
		if S.stateClock < 2.5 then
			S.roundTag = "Clearing 100 m around the base..."
		end
		if S.stateClock < 2.5 or (not S.sweepDone and S.stateClock < 12.0) then
			return
		end
		spawn_tick(dt)
		update_heli()
		update_raider_car()
		Icons.x.blocks_tick()
		loot_props_tick()
		local ready = true
		for _, b in S.bots do
			if bot_role(b) ~= "police" and b.handle == nil then
				ready = false
				break
			end
		end
		if ready or S.stateClock > SPAWN_TIMEOUT then
			S.state = "active"
			for _, b in S.bots do
				if b.handle ~= nil and not b.isPlayer and valid(b.handle) then
					pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", b.handle, false)
				end
			end
			S.t_round = 0.0
			S.setupLeft = if S.lootTest then 0.05 else CFG.SETUP_TIME
			Icons.x.prepWarned = false
			S.roundTag = string.format("ROUND %d — SETUP %d s: guards fortify the base, raiders wait outside", S.round, math.floor(CFG.SETUP_TIME))
			dbg(string.format("round %d setup phase %d s", S.round, math.floor(CFG.SETUP_TIME)))
			local cp, cg = census.peds, census.goods
			if cp ~= nil and cg ~= nil then
				cp(string.format("round %d setup", S.round))
				cg(string.format("round %d", S.round))
			end
		end
	elseif S.state == "active" then
		if S.setupLeft > 0 then
			S.setupLeft -= dt
			if S.setupLeft <= 0 then
				S.setupLeft = 0.0
				for _, b in S.bots do
					if bot_role(b) == "guard" then
						b.hist = nil -- spots out in the prep zone no longer count as inside
					end
				end
				S.roundTag = string.format("ROUND %d — SETUP OVER: raiders, go!", S.round)
				pcall(vise.subtitle.show, "Setup over — raiders can enter the building", 3000)
				dbg(string.format("round %d setup over", S.round))
				local cp = census.peds
				if cp ~= nil then
					cp(string.format("round %d live", S.round))
				end
			end
		else
			S.t_round += dt
		end
		spawn_tick(dt)
		clear_gang()
		-- The game's own spawns never reach a script filter (VISE skips them: "recursion_skips"), but its
		-- declarative model rules do run on the game's threads: each ped model the sweep had to remove
		-- here is barred from spawning for the rest of the match (never our bots' models).
		for mk, made in S.walkModels do
			if made == false and #spawnTok < 60 and SpawnHooks.available() then
				S.walkModels[mk] = true
				local tok, err = SpawnHooks.block_model("ped", mk)
				if type(tok) == "number" then
					table.insert(spawnTok, tok)
					dbg(string.format("spawn blocker: game ped model %s barred for this match", mk))
				else
					dbg(string.format("spawn blocker: could not bar %s (%s)", mk, tostring(err)))
				end
			end
		end
		-- The game streams the base's own loot back in as players come near: sweep it again every 15 s.
		if wl.i > #wlList and S.clock >= wl.t then
			wl.i, wl.n = 1, 0
		end
		if wl.i <= #wlList then
			world_loot_tick()
		end
		tick_police_car(dt)
		update_heli()
		update_raider_car()
		Icons.x.blocks_tick()
		loot_props_tick()
		if S.lootTest and not S.lootPlaced and #propJobs == 0 and S.setupLeft <= 0 then
			local mePed = player_ped()
			for _, sp in S.lootSpots do
				if mePed ~= nil and #sp.props > 0 then
					S.lootPlaced = true
					set_ped_pos(mePed, sp.x, sp.y, sp.z)
					dbg(string.format("loot practice ready: you stand at %d packages", #sp.props))
					break
				end
			end
		end
		Icons.x.duel_tick(Icons.x.T)
		S.aiClock += dt
		if S.aiClock >= AI_STEP then
			tick_ai(S.aiClock)
			S.aiClock = 0.0
		end
		S.statClock += dt
		if S.statClock >= STATUS_STEP then
			status_tick(S.statClock)
			S.statClock = 0.0
		end
	elseif S.state == "round_end" then
		S.stateClock += dt
		if S.stateClock >= ROUND_END_DELAY then
			if S.round >= CFG.ROUNDS then
				clear_round_entities()
				spawn_block_off()
				S.state = "match_end"
				S.winner = winner_label()
				S.roundTag = string.format(
					"MATCH OVER — %s  (A $%d | B $%d | Police $%d)  7 = new match",
					S.winner,
					S.banked.A,
					S.banked.B,
					S.banked.P
				)
			else
				start_round()
			end
		end
	end
end

-- ============================================================================
-- HUD, input, lifecycle
-- ============================================================================
local function fmt_time(sec: number): string
	local s = math.max(0, math.floor(sec))
	return string.format("%d:%02d", s // 60, s % 60)
end

vise.ui.on_hud(function()
	pcall(Icons.x.wall_draw)
	if not S.hudOn then
		return
	end
	local lines: { string } = {}
	if not S.active then
		lines = {
			Icons.x.title() :: string,
			string.format(
				"MARK: %s (raider %d | police %d | guard %d | heli %d | car %d | building corners %d | loot %d | roadblock %d | spikes %d | prepzone corners %d | %s) — 9 save here | 8 next kind | / undo (hold: clear) | ' pink wall %s",
				MARK_ROLES[markRole],
				#marks.raider,
				#marks.police,
				#marks.guard,
				#marks.heli,
				#marks.car,
				#marks.building,
				#marks.loot,
				#marks.roadblock,
				#marks.spikes,
				#marks.prepzone,
				Icons.x.floor_counts(),
				if Icons.x.wallOff then "off" else "on"
			),
			if bldg_ready() then string.format("Building lock-in: ON (%d points, joined in the order you walked them)", #marks.building) else "Building lock-in: OFF — walk the outer walls and mark each corner in order",
			"6 in a vehicle: remove that vehicle every round | 6 on foot next to goods: remove those goods every round",
			S.roundTag,
		}
	else
		local police = if S.dispatchStarted
			then "POLICE: on the way"
			elseif S.firstHit then string.format("POLICE in %s", fmt_time(CFG.POLICE_DELAY - S.policeTimer))
			else "POLICE: waiting for first hit"
		lines = {
			string.format("PROJECT THRAXA  Round %d/%d  [%s]  %s   (0 end round | hold: end match | ' pink wall)", S.round, CFG.ROUNDS, S.state, fmt_time(S.t_round)),
			string.format(
				"Guards(%s) alive %d | Raiders(%s) alive %d | Police alive %d",
				S.guardTeam,
				S.cnt.g,
				S.raiderTeam,
				S.cnt.r,
				S.cnt.p
			),
			string.format(
				"Pot left $%d | Raiders got away with $%d | %s",
				S.pot,
				S.roundBanked[S.raiderTeam],
				police
			),
			string.format("TOTAL  A $%d | B $%d | Police $%d", S.banked.A, S.banked.B, S.banked.P),
			if S.setupLeft > 0 then string.format(if #marks.prepzone >= 3 then "PREP %s — guards may use the whole pink zone | raiders wait outside it | roof closed" else "SETUP %s — guards fortify inside | raiders wait outside | roof closed", fmt_time(S.setupLeft + 0.99))
				elseif S.raiderLock then "RAIDERS LOCKED IN THE BUILDING | roof closed until every guard is dead"
				elseif S.guardsDead then "Building open — roof heli open to raiders, or escape 1 km by street"
				else "Roof closed until every guard is dead",
			S.roundTag,
		}
		for _, b in S.bots do
			if b.isPlayer then
				lines[#lines + 1] = if bot_role(b) == "raider"
					then "YOU: raider" .. (if b.bags > 0 and not bag_room(b) then " | BAGS FULL — get out" else "")
					else "YOU: " .. bot_role(b) .. (if b.team == "P" and b.handle == nil and not b.dead then " | wait outside for the call" else "")
				if bot_role(b) == "raider" and not b.dead and b.bags > 0 then
					pcall(Icons.x.bag_draw, Icons.fills(b), b.bag, CFG.BAG_MAX)
					pcall(Icons.x.pop_draw, S.clock, CFG.ITEM_VALUE)
				end
				if bot_role(b) == "raider" and b.handle ~= nil then
					local px, py, pz = coords(b.handle)
					local left = {}
					for _, sp in S.lootSpots do
						table.insert(left, tostring(sp.left))
					end
					local sp = if px ~= nil then nearest_loot_spot(px, py) else nil
					if sp ~= nil and px ~= nil then
						local floor = if sp.z - pz > 2.0 then " (upstairs)" elseif pz - sp.z > 2.0 then " (downstairs)" else ""
						lines[#lines + 1] = string.format("DRUGS left per spot: %s | nearest %.0f m%s", table.concat(left, "/"), dist2d(px, py, sp.x, sp.y), floor)
					end
				end
			end
		end
	end
	for i, text in lines do
		vise.ui.draw_text(335, 105 + (i - 1) * 22, text, 255, 255, 255, 255) -- beside the panel VODKA draws in the corner
	end
end)

-- No friendly fire on the player: damage from a teammate bot is given straight back.
local myHp = -1
local function protect_player_from_team()
	local me = player_ped()
	if me == nil then
		return
	end
	local ok, hp = N("ENTITY::GET_ENTITY_HEALTH", "h->i32", me)
	if not ok or type(hp) ~= "number" then
		return
	end
	if myHp > 0 and hp < myHp and hp > 0 then
		Icons.hpDrops += 1
		local myRole = ""
		for _, b in S.bots do
			if b.isPlayer then
				myRole = bot_role(b)
				if Icons.enemy_hit(b, me) then -- noted before the game's record is cleared below
					b.hitAt = S.clock
				end
			end
		end
		for _, b in S.bots do
			local h = b.handle
			if not b.isPlayer and bot_role(b) == myRole and h ~= nil and valid(h)
				and ask("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", me, h, true, true) then
				pcall(N, "ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", me, myHp, string.rep("\0", 16), false, false)
				hp = myHp
				S.ffHits += 1
				break
			end
		end
		pcall(N, "ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", me)
	end
	myHp = hp
end


-- Teammate bots never fight the player: aiming or shooting near them used to turn them on you.
-- A teammate found in combat with the player is stopped at once; the AI re-tasks it next pass.
local calmClock = 0.0
local calmProbeRound = -1
local wantedClock = 0.0
local function calm_teammates(dt: number)
	calmClock += dt
	if calmClock < 0.1 then
		return
	end
	wantedClock += calmClock
	calmClock = 0.0
	local me = player_ped()
	if me == nil then
		return
	end
	-- The game's own crime system stays out of the match (the mode has its own police): a
	-- wanted level makes the game's security/law peds hunt you whatever team you are on.
	if wantedClock >= 1.0 and not S.fightWanted then
		wantedClock = 0.0
		local okw, lvl = N("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)
		if okw and type(lvl) == "number" and lvl > 0 then
			pcall(N, "PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", me)
			dbg(string.format("game wanted level %d on you: cleared", lvl))
		end
	end
	local myRole = ""
	for _, b in S.bots do
		if b.isPlayer then
			myRole = bot_role(b)
		end
	end
	if myRole == "" then
		return
	end
	for _, b in S.bots do
		local h = b.handle
		if not b.isPlayer and not b.dead and h ~= nil and bot_role(b) == myRole and valid(h)
			and ask("PED::IS_PED_IN_COMBAT", "h,h->b", h, me) then
			if calmProbeRound ~= S.round then
				-- Diagnostic: does the target argument count? A car can never be a combat target.
				calmProbeRound = S.round
				local mate, foe = 0, 0
				local mates, foes = 0, 0
				for _, o in S.bots do
					local oh = o.handle
					if oh ~= nil and oh ~= h and not o.isPlayer and not o.dead and valid(oh) then
						if bot_role(o) == myRole then
							mates += 1
							if ask("PED::IS_PED_IN_COMBAT", "h,h->b", h, oh) then
								mate += 1
							end
						else
							foes += 1
							if ask("PED::IS_PED_IN_COMBAT", "h,h->b", h, oh) then
								foe += 1
							end
						end
					end
				end
				local _, r1 = N("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "h,h->i32", h, me)
				local _, r2 = N("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "h,h->i32", me, h)
				local _, wl = N("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)
				local _, bg = N("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", h)
				local _, pg = N("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", me)
				dbg(string.format("calm probe: in combat with the player %s, with teammates %d/%d, with enemies %d/%d; relationship bot->you %s, you->bot %s; wanted %s; bot group %s (team %s), your group %s",
					tostring(ask("PED::IS_PED_IN_COMBAT", "h,h->b", h, me)), mate, mates, foe, foes, tostring(r1), tostring(r2), tostring(wl),
					tostring(bg), tostring(group_of(myRole)), tostring(pg)))
			end
			pcall(N, "TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", h, false, false)
			pcall(N, "PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", h, group_of(myRole))
			pcall(N, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, true)
			b.target = nil
			walks[b] = nil
			S.ffCalm += 1
			dbg(string.format("teammate %s%d turned on the player: stopped", b.team, b.idx))
		end
	end
end

-- ============================================================================
-- Self-test: plays one scripted match and logs PASS/FAIL lines ("SELFTEST ...").
-- Started by the event "thraxa:selftest" (scripts/thraxa_selftest.luau sends it).
-- The player is made invincible for the test and put back where they stood afterwards.
-- ============================================================================
type SelfTest = { step: number, t: number, start: { x: number, y: number, z: number }?, results: { string }, fails: number, sweeps0: number, startBagsPot: number, propsBefore: number, ff0: number, spot: LootSpot?, promptChecked: boolean, bot: string?, calm0: number, setupAt: number, ok1: boolean, ok2: boolean, takes: number, worn: boolean, quick: boolean, fight: boolean, fv: number, fc: { number }, fc0: number, ftarget: string?, fflags: number, mark: boolean, savedB: { any }, markN: number, role0: number, userB: { any }?, blocks: boolean?, cars: boolean, riders: { string }?, ridersMax: number?, bank: { r: number, g: number, p: number }? }
local ST: SelfTest? = nil

local function st_log(ok: boolean?, msg: string)
	local st = ST
	if st == nil then
		return
	end
	local tag = if ok == nil then "INFO" elseif ok then "PASS" else "FAIL"
	if ok == false then
		st.fails += 1
	end
	local line = "SELFTEST " .. tag .. ": " .. msg
	table.insert(st.results, line)
	dbg(line)
end

local function st_player_bot(): Bot?
	for _, b in S.bots do
		if b.isPlayer then
			return b
		end
	end
	return nil
end

local function st_teleport(x: number, y: number, z: number)
	local me = player_ped()
	if me == nil then
		return
	end
	if ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) then
		pcall(N, "TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", me, false, false)
	end
	set_ped_pos(me, x, y, z)
end

-- Our vehicle of `model` standing (not parked) within r metres of a point.
local function st_vehicle_near(model: string, x: number, y: number, z: number, r: number): boolean
	for _, flag in V_FLAGS do
		local ok, v = Icons.closest_vehicle(x, y, z, r, model, flag)
		if ok and valid(v) then
			local vx, vy, vz = coords(v)
			if vx ~= nil and vz > z - 25.0 then
				local _, mis = N("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", v)
				dbg(string.format("  seen %s at %.0f,%.0f,%.0f mission=%s", model, vx, vy, vz, tostring(mis)))
				return true
			end
		end
	end
	return false
end

local function st_bot_of(role: string): Bot?
	for _, b in S.bots do
		if not b.isPlayer and not b.dead and bot_role(b) == role and b.handle ~= nil and valid(b.handle) then
			return b
		end
	end
	return nil
end

-- A roof spot beside the heli (not on it).
local function st_roof_spot(): (number, number, number)
	local hx, hy, hz = heli_spot()
	return hx - 2.5, hy + 2.5, hz
end

local function st_cars_at_marks(tag: string)
	for i, c in marks.car do
		if i <= CFG.RAIDER_CARS then
			local near = st_vehicle_near(MODEL_RAIDER_CAR, c.x, c.y, c.z, 6.0)
			if not near then
				local rc = S.raiderCars[i]
				local x, y, z = coords(rc or "")
				dbg(string.format("  getaway car %d: handle %s, at %s,%s,%s (mark %.0f,%.0f,%.0f)", i, if rc ~= nil then "set" else "nil",
					tostring(x), tostring(y), tostring(z), c.x, c.y, c.z))
			end
			st_log(near, string.format("%sgetaway car %d at its mark", tag, i))
			local rc = S.raiderCars[i]
			if rc ~= nil and valid(rc) then
				local pitch, roll = Icons.tilt(rc)
				local up = Icons.height(rc)
				local level = math.abs(pitch) < 20.0 and math.abs(roll) < 20.0 and up ~= nil and up < 0.9
				local _, hd = N("ENTITY::GET_ENTITY_HEADING", "h->f32", rc)
				local turn = math.abs(((if type(hd) == "number" then hd else 99.0) - (c.h or 0.0) + math.pi) % (2.0 * math.pi) - math.pi)
				st_log(turn < 0.35, string.format("%sgetaway car %d faces the way it was marked (%.0f degrees off)", tag, i, math.deg(turn)))
				st_log(level, string.format("%sgetaway car %d stands level on its wheels (%.2f m over the ground, pitch %s, roll %s; level fixes so far %d)", tag, i,
					up or -1.0, string.format("%.0f", pitch), string.format("%.0f", roll), S.carFixes))
			end
		end
	end
end

local function st_props_total(): number
	local n = 0
	for _, sp in S.lootSpots do
		for _, h in sp.props do
			if valid(h) then
				n += 1
			end
		end
	end
	return n
end

local function selftest_tick(dt: number)
	local st = ST
	if st == nil then
		return
	end
	st.t += dt
	local me = player_ped()
	if st.step == 0 then
		if me == nil then
			return
		end
		local x, y, z = coords(me)
		if x == nil then
			return
		end
		st.start = { x = x, y = y, z = z }
		if not st.mark and #marks.building < 3 then
			-- No building outline right now (you may be re-marking it): the test uses a test-only copy of
			-- an earlier motel outline, never saved; your own corners are put back when it ends.
			local T = { { -6861.11, 3948.66 }, { -6856.81, 3954.42 }, { -6856.81, 3954.42 }, { -6863.07, 3949.14 }, { -6861.69, 3958.47 }, { -6862.63, 3962.21 }, { -6864.38, 3957.75 }, { -6861.61, 3958.35 }, { -6877.55, 3962.61 }, { -6847.17, 4003.73 }, { -6836.06, 4001.21 }, { -6832.26, 3998.84 }, { -6837.05, 4002.36 }, { -6839.44, 3998.41 }, { -6833.37, 3999.54 }, { -6861.85, 3964.24 }, { -6873.57, 3965.45 } }
			st.userB = table.clone(marks.building)
			local tb = {}
			for _, c in T do
				table.insert(tb, { x = c[1], y = c[2], z = 4.2, h = nil })
			end
			marks.building = tb
			st_log(nil, string.format("no building outline (%d corners): using a test copy of the motel outline (%d corners)", #(st.userB :: { any }), #tb))
		end
		pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", me, true)
		st_log(nil, string.format("start: player at %.0f,%.0f,%.0f (%.0f m from the motel)", x, y, z, dist2d(x, y, CFG.MOTEL.x, CFG.MOTEL.y)))
		local r = marks.raider[1]
		if r ~= nil then
			st_teleport(r.x, r.y, r.z)
		else
			st_teleport(CFG.MOTEL.x, CFG.MOTEL.y - 60.0, 6.0)
		end
		st.step, st.t = 1, 0.0
	elseif st.step == 1 then
		if st.t > 3.0 and st.mark then -- marking test: a map waypoint becomes the next building corner
			st.savedB = table.clone(marks.building)
			st.markN = #marks.building
			st.role0 = markRole
			for i, r in MARK_ROLES do
				if r == "building" then
					markRole = i
				end
			end
			st.step, st.t = 90, 0.0
		elseif st.t > 3.0 and st.cars then -- photos of the police car candidates, no match
			st.step, st.t = 120, 0.0
		elseif st.t > 3.0 and st.blocks then -- road block, spikes and prep zone, on test marks (never saved)
			local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
			local z = 0.0
			for _, p in marks.building do
				x0, y0, x1, y1, z = math.min(x0, p.x), math.min(y0, p.y), math.max(x1, p.x), math.max(y1, p.y), p.z
			end
			x0, y0, x1, y1 = x0 - 10, y0 - 10, x1 + 10, y1 + 10
			Icons.x.tt = { rb = marks.roadblock, sp = marks.spikes, pz = marks.prepzone, x0 = x0, y0 = y0, x1 = x1, y1 = y1, z = z }
			marks.roadblock = { { x = -6450.0, y = 3949.0, z = 17.0, h = math.pi / 2 } }
			marks.spikes = { { x = -6560.0, y = 3947.0, z = 11.0, h = math.pi / 2 } }
			marks.prepzone = { { x = x0, y = y0, z = z }, { x = x1, y = y0, z = z }, { x = x1, y = y1, z = z }, { x = x0, y = y1, z = z } }
			start_match()
			st.step, st.t = 100, 0.0
		elseif st.t > 3.0 then
			start_match()
			st.step, st.t = 2, 0.0
		end
	elseif st.step >= 120 then
		Icons.x.cars_test(st)
	elseif st.step >= 100 and st.step < 110 then
		Icons.x.blocks_test(st)
	elseif st.step == 90 then -- building marking is on: put a waypoint near the first corner
		if st.t > 1.5 then
			local c = marks.building[1]
			local wx, wy = CFG.MOTEL.x + 3.0, CFG.MOTEL.y + 3.0
			if c ~= nil then
				wx, wy = c.x + 2.0, c.y + 2.0
			end
			st.fc = { wx, wy }
			pcall(N, "HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", wx, wy, 0.0, 0)
			st.step, st.t = 91, 0.0
		end
	elseif st.step == 91 then
		if st.t > 1.5 then
			local n = #marks.building
			local last = marks.building[n]
			local wx, wy = st.fc[1] or 0.0, st.fc[2] or 0.0
			st_log(n == st.markN + 1 and last ~= nil and dist2d(last.x, last.y, wx, wy) < 2.0,
				string.format("a map waypoint became building corner %s (%d -> %d corners, %.1f m from the waypoint)", Icons.letter(n), st.markN, n,
					if last ~= nil then dist2d(last.x, last.y, wx, wy) else -1))
			st_log(not ask("MAP::IS_WAYPOINT_ACTIVE", "->b"), "the waypoint was cleared for the next corner")
			st_log(#Icons.prev.corners == n and (n < 3 or #Icons.prev.dots > 0), string.format("map: %d corner markers, %d line dots", #Icons.prev.corners, #Icons.prev.dots))
			dbg("SELFTEST SNAP marklines")
			markRole = 1 -- another role: holding Y must switch the marking to the building
			Icons.shot.fakeUntil = S.clock + 6.0
			st.step, st.t = 93, 0.0
		end
	elseif st.step == 93 then -- Y held, no shot yet
		if st.t > 1.5 then
			st_log(MARK_ROLES[markRole] == "building", "holding Y switched the marking to the building")
			st_log(#marks.building == st.markN + 1, string.format("holding Y without shooting saves no corner (%d corners)", #marks.building))
			st.fc0 = #marks.building
			do -- independent aim check: the camera sits over your shoulder, so the crosshair spot lies along
				-- the camera->you line (an aim worked out in the wrong angle unit points somewhere else)
				local _, cx, cy = N("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
				local _, rx = N("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
				local px, py = coords(me)
				local hx, hy = Icons.aim()
				if type(cx) == "number" and type(cy) == "number" and px ~= nil and py ~= nil and hx ~= nil then
					local a1 = math.atan2(-(px - cx), py - cy)
					local a2 = math.atan2(-(hx - cx), hy - cy)
					local off = math.abs((math.deg(a2 - a1) + 540) % 360 - 180)
					st_log(off < 25.0, string.format("the crosshair spot is where the camera looks (%.0f deg off the camera->you line, %.1f m from you, camera pitch %.2f rad)",
						off, dist2d(hx, hy, px, py), if type(rx) == "number" then rx else 0))
				else
					st_log(not (type(rx) == "number" and rx < -0.05), string.format("aim: nothing under the crosshair (camera pitch %s)", tostring(rx)))
				end
			end
			local ax, ay = Icons.aim()
			st.fc = if ax ~= nil then { ax, ay } else {}
			st.fv = 3 -- fire on 3 frames in a row: one trigger pull
			st.step, st.t = 94, 0.0
		end
	elseif st.step == 94 then -- Y + shot: the crosshair spot is the next corner
		if st.fv > 0 then
			Icons.shot.fakeShot = true
			st.fv -= 1
		elseif st.t > 1.0 then
			local n = #marks.building
			local last = marks.building[n]
			local ex, ey = st.fc[1], st.fc[2]
			if ex == nil or ey == nil then
				st_log(n == st.fc0, "Y + shot with nothing under the crosshair saves no corner")
			else
				local off = if last ~= nil then dist2d(last.x, last.y, ex, ey) else -1
				st_log(n == st.fc0 + 1 and off >= 0 and off < 1.5,
					string.format("Y + a 3-frame burst saved one corner %s where the crosshair was (%d -> %d corners, %.1f m off)", Icons.letter(n), st.fc0, n, off))
			end
			Icons.shot.fakeUntil = 0.0
			dbg("SELFTEST SNAP shotmark")
			st.step, st.t = 92, 0.0
		end
	elseif st.step == 92 then -- your marks exactly as they were
		if st.t > 2.5 then
			marks.building = st.savedB
			save_marks()
			markRole = st.role0
			st_log(#marks.building == st.markN, string.format("your building corners restored (%d)", #marks.building))
			st.step, st.t = 9, 0.0
		end
	elseif st.step == 2 then -- wait for the round to go live
		if S.state == "active" then
			st_log(true, string.format("round 1 live after %.0f s (guards %d, raiders %d)", st.t, living_role("guard"), living_role("raider")))
			st.sweeps0 = S.lastSweep.n
			Icons.x.sight_setup()
			st.setupAt = S.clock
			st_log(S.setupLeft > CFG.SETUP_TIME - 3.0, string.format("setup phase running: %.0f s left", S.setupLeft))
			st.step, st.t = 19, 0.0
		elseif st.t > 90.0 then
			st_log(false, "round 1 never went live (state " .. S.state .. ")")
			st.step, st.t = 9, 0.0
		end
	elseif st.step == 19 then -- at your spawn outside: the bag goes on your back
		if st.t > 4.0 then
			dbg("SELFTEST SNAP bag")
			Icons.x.sight_check(false)
			st_log(not Icons.x.bag2.worn and Icons.x.bag2.obj == nil, "no second bag on your back while you carry none")
			if st.fight then -- fight test: does an enemy guard really fight you?
				S.setupLeft = 0.05
				st.step, st.t = 80, 0.0
				return
			end
			if st.quick then -- quick test: skip the setup and go straight to the packages
				S.setupLeft = 0.05
				st.step, st.t = 3, 16.0
				return
			end
			local inside = 0
			for _, b in S.bots do
				if bot_role(b) == "raider" and in_outline(b.spawn.x, b.spawn.y, CFG.SETUP_MARGIN) then
					inside += 1
				end
			end
			st_log(inside == 0, string.format("raider spawns inside the building: %d", inside))
			for _, role in { "guard", "raider" } do
				local onMark, n = 0, 0
				for _, b in S.bots do
					if bot_role(b) == role then
						n += 1
						local mk = marks[role][b.idx]
						if mk ~= nil and dist2d(b.spawn.x, b.spawn.y, mk.x, mk.y) < 0.5 and math.abs(b.spawn.z - mk.z) < 0.5 then
							onMark += 1
						end
					end
				end
				st_log(onMark == n and n == 5, string.format("%ss on their own marks: %d of %d", role, onMark, n))
			end
			-- Walk into the building during setup (as a raider): must be put back outside.
			local sp = S.lootSpots[1]
			if sp ~= nil then
				st_teleport(sp.x + 0.8, sp.y, sp.z)
			end
			st.step, st.t = 20, 0.0
		end
	elseif st.step == 20 then -- setup: raider inside -> out
		if st.t > 2.5 then
			local x, y, z = coords(me or "")
			st_log(x ~= nil and not in_outline(x, y, CFG.SETUP_MARGIN), string.format("setup: raider (you) put back outside the building (now %.0f,%.0f,%.1f)", x or 0, y or 0, z or 0))
			local g = st_bot_of("guard")
			if g ~= nil and g.handle ~= nil then
				local rx, ry, rz = st_roof_spot()
				st.bot = g.handle
				set_ped_pos(g.handle, rx, ry, rz)
			end
			st.step, st.t = 21, 0.0
		end
	elseif st.step == 21 then -- setup: guard bot on the roof -> back down; zone rules
		if st.t > 2.5 then
			local gb = st.bot
			if gb ~= nil and valid(gb) then
				local x, y, z = coords(gb)
				st_log(x ~= nil and not on_roof(x, y, z or 0), string.format("guard bot put back off the roof (now z %.1f)", z or 0))
			else
				st_log(false, "no guard bot to test the roof with")
			end
			local rx, ry, rz = st_roof_spot()
			st_log(on_roof(rx, ry, rz), string.format("the heli's roof counts as roof (z %.1f, roof from %.1f)", rz, bldg_roof_z() - CFG.ROOF_DROP))
			local floorsOk = true
			for _, p in marks.guard do
				if on_roof(p.x, p.y, p.z) then
					floorsOk = false
				end
			end
			for _, p in marks.loot do
				if on_roof(p.x, p.y, p.z) then
					floorsOk = false
				end
			end
			st_log(floorsOk, "no guard or loot mark counts as roof")
			-- A teammate is ordered to attack you: it must be stopped.
			local tb = st_bot_of("raider")
			if tb ~= nil and tb.handle ~= nil and me ~= nil then
				st.bot = tb.handle
				st.calm0 = S.ffCalm
				task_combat(tb.handle, me)
				st.step, st.t = 22, 0.0
			else
				st_log(false, "no raider teammate to test with")
				st.step, st.t = 23, 0.0
			end
		end
	elseif st.step == 22 then
		if S.ffCalm > st.calm0 and not st.ok1 then
			st.ok1 = true
			st_log(true, string.format("teammate ordered to attack you was stopped after %.1f s", st.t))
		end
		if st.t > 4.0 then
			if not st.ok1 then
				st_log(nil, "teammate never went into combat with you (the game refused the order)")
			end
			local tb = st.bot
			st_log(tb == nil or me == nil or not ask("PED::IS_PED_IN_COMBAT", "h,h->b", tb, me), "teammate not fighting you 4 s later")
			st.step, st.t = 23, 0.0
		end
	elseif st.step == 23 then -- wait for the setup to end
		if S.setupLeft <= 0 then
			local took = S.clock - st.setupAt
			st_log(math.abs(took - CFG.SETUP_TIME) < 2.5, string.format("setup ended after %.1f s; raiders may go in", took))
			st.step, st.t = 3, 16.0
		elseif st.t > 60.0 then
			st_log(false, "setup phase never ended")
			st.step, st.t = 3, 16.0
		end
	elseif st.step == 80 then -- fight test: you stand at the loot, a guard is put 2.5 m away
		if st.t > 3.0 then
			local sp = S.lootSpots[1]
			st.bot = nil
			for _, b in S.bots do
				if st.bot == nil and bot_role(b) == "guard" and not b.dead and b.handle ~= nil and valid(b.handle) then
					st.bot = b.handle
				end
			end
			if sp == nil or st.bot == nil or me == nil then
				st_log(false, "fight test: no loot spot or no living guard")
				stop_match(true)
				st.step, st.t = 9, 0.0
				return
			end
			st_teleport(sp.x, sp.y, sp.z)
			st.fv = 1
			st.step, st.t = 83, 0.0
		end
	elseif st.step == 83 then -- you are inside (entered): step out of the building
		if st.t > 2.5 then
			local pb = st_player_bot()
			st_log(pb ~= nil and pb.entered, "you count as a raider who entered the building")
			local r = marks.raider[1]
			if r ~= nil then
				st_teleport(r.x, r.y, r.z)
			end
			st.step, st.t = 84, 0.0
		end
	elseif st.step == 84 then -- ...and you are put straight back inside
		if st.t > 1.0 then
			local x, y, z = coords(me)
			st_log(x ~= nil and in_building(x, y, z or 0), string.format("a raider who entered and steps out is put back inside (now %.0f,%.0f,%.0f)", x or 0, y or 0, z or 0))
			local sp = S.lootSpots[1]
			if sp ~= nil then
				st_teleport(sp.x, sp.y, sp.z)
			end
			st.step, st.t = 81, 0.0
		end
	elseif st.step == 81 then -- set up one variant, put the guard in front of you, order the attack
		if st.t > 2.0 then
			local h = st.bot
			if me == nil or h == nil or not valid(h) then
				st_log(false, "fight test: the guard is gone")
				stop_match(true)
				st.step, st.t = 9, 0.0
				return
			end
			local target = me
			if st.fv == 1 then -- the guard as the match arms it, against you (you can be hurt: health topped up)
				pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", me, false)
				local _, hp = N("ENTITY::GET_ENTITY_HEALTH", "h->i32", me)
				st.fc0 = if type(hp) == "number" and hp > 0 then hp else 200
			elseif st.fv == 2 then -- the guard against a raider bot (bots fight each other too)
				pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", me, true)
				for _, b in S.bots do
					if target == me and bot_role(b) == "raider" and not b.isPlayer and not b.dead and b.handle ~= nil and valid(b.handle) then
						target = b.handle
					end
				end
			elseif st.fv == 3 then -- a raider bot beside you dies in one blow while the guard fires
				pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", me, true)
				Icons.prey = nil
				for _, b in S.bots do
					if Icons.prey == nil and bot_role(b) == "raider" and not b.isPlayer and not b.dead and b.handle ~= nil and valid(b.handle) then
						Icons.prey = b
					end
				end
			end
			Icons.fightAt = S.clock
			Icons.hpDrops = 0
			do -- what the guard holds (weapon natives: layouts read from the game's code)
				local wb = buffer.create(16)
				local okw, got = N("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", h, wb, 0, false)
				local oka, armed = N("WEAPON::IS_PED_ARMED", "h,i32->b", h, 7)
				local okg, gun = N("WEAPON::IS_PED_ARMED", "h,i32->b", h, 4)
				dbg(string.format("fight test %d: guard weapon 0x%08X (%s %s), armed any %s %s, armed gun %s %s", st.fv, buffer.readu32(wb, 0),
					tostring(okw), tostring(got), tostring(oka), tostring(armed), tostring(okg), tostring(gun)))
			end
			st.ftarget = target
			local px, py, pz = coords(me)
			local sp = S.lootSpots[1]
			if target ~= me and sp ~= nil then
				-- on the loot floor (open floor round the packages), you a step aside
				st_teleport(sp.x + 2.5, sp.y, sp.z)
				set_ped_pos(h, sp.x, sp.y + 1.2, sp.z)
				set_ped_pos(target, sp.x, sp.y - 1.2, sp.z)
			elseif px ~= nil then
				set_ped_pos(h, px + 2.5, py, pz)
				local prey = Icons.prey
				if st.fv == 3 and prey ~= nil and prey.handle ~= nil then
					set_ped_pos(prey.handle, px, py + 4.0, pz)
					pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", prey.handle, true)
					pcall(N, "ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", prey.handle)
				end
			end
			pcall(N, "TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", h, false, false)
			Icons.x.handsOff = if st.fv == 2 then { [h] = true, [target] = true } else {}
			Icons.x.attack(Icons.x.T, h, target)
			for _, b in S.bots do
				if b.handle == h then
					b.target = target
				end
			end
			st.fc = { 0, 0, 0, 0, 0, 0 }
			st.step, st.t = 82, 0.0
		end
	elseif st.step == 82 then -- watch the guard for 8 s
		local h = st.bot
		local tg = st.ftarget or me
		if st.fv == 3 and Icons.prey ~= nil and not Icons.prey.dead then
			S.firstHit, S.policeTimer, Icons.firstHitBy = false, -1.0, "" -- only the deadly blow is wanted
			if st.t > 1.0 and Icons.prey.handle ~= nil and h ~= nil and valid(h) and ask("PED::IS_PED_SHOOTING", "h->b", h) then
				pcall(N, "ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", Icons.prey.handle, 0, ZERO16, false, false)
			end
		end
		if me ~= nil then -- not invincible in the fight test: keep your health topped up
			pcall(N, "ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", me, st.fc0, ZERO16, false, false)
		end
		if st.fv == 2 and Icons.lab.face(Icons.x.T, st, h, tg) then
			return -- a wall between the two: placed again
		end
		if me ~= nil and tg ~= nil and h ~= nil and valid(h) then
			local fc = st.fc
			fc[1] += 1
			if ask("PED::IS_PED_IN_COMBAT", "h,h->b", h, tg) then
				fc[2] += 1
			end
			if ask("PED::IS_PED_SHOOTING", "h->b", h) then
				fc[3] += 1
			end
			if ask("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", tg, h, true, true) then
				fc[4] += 1
			end
			if can_see(h, tg) then
				fc[5] += 1
			end
			if st.t > 3.0 and (fc[6] or 0) == 0 then
				fc[6] = 1
				dbg("SELFTEST SNAP fight" .. tostring(st.fv))
			end
		end
		if st.t > 8.0 or h == nil or not valid(h) then
			local fc = st.fc
			if h ~= nil and valid(h) then
				local wb = buffer.create(16)
				N("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", h, wb, 0, false)
				local _, gun = N("WEAPON::IS_PED_ARMED", "h,i32->b", h, 4)
				dbg(string.format("fight test %d end: guard weapon 0x%08X, armed gun %s", st.fv, buffer.readu32(wb, 0), tostring(gun)))
			end
			local rel, lvl, hx = -1, -1, nil
			if me ~= nil and h ~= nil and valid(h) then
				local _, r = N("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "h,h->i32", h, st.ftarget or me)
				local tg2 = st.ftarget
				if tg2 ~= nil and tg2 ~= me and valid(tg2) then
					local _, r2 = N("PED::GET_RELATIONSHIP_BETWEEN_PEDS", "h,h->i32", tg2, h)
					local _, g1 = N("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", h)
					local _, g2 = N("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", tg2)
					dbg(string.format("fight test: raider->guard relationship %s; groups guard %s raider bot %s (want %s / %s); raider in combat with guard %s, raider armed %s",
						tostring(r2), tostring(g1), tostring(g2), tostring(S.relG), tostring(S.relR), tostring(ask("PED::IS_PED_IN_COMBAT", "h,h->b", tg2, h)),
						tostring(ask("WEAPON::IS_PED_ARMED", "h,i32->b", tg2, 4))))
				end
				local _, w = N("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me)
				rel, lvl = r or -1, w or -1
				hx = coords(h)
			end
			local names = { "guard vs you", "guard vs a raider bot", "guard vs you, a raider beside you dies" }
			local n = math.max(fc[1] or 0, 1)
			st_log(if st.fv == 1 then (fc[3] or 0) > 0 and (fc[2] or 0) * 2 > n elseif st.fv == 2 then (fc[3] or 0) > 0 and (fc[4] or 0) > 0 else nil, string.format("armed guard fires: %d %s: samples %d, in combat with its target %d%%, shooting %d%%, damaged target %s, sees target %d%%, relationship guard->target %s, wanted %s, guard alive %s",
				st.fv, names[st.fv] or "?", fc[1] or 0, math.floor((fc[2] or 0) * 100 / n), math.floor((fc[3] or 0) * 100 / n), tostring((fc[4] or 0) > 0),
				math.floor((fc[5] or 0) * 100 / n), tostring(rel), tostring(lvl), tostring(hx ~= nil)))
			if st.fv == 1 then
				local pb = st_player_bot()
				local seen = pb ~= nil and pb.hitAt ~= nil and pb.hitAt >= Icons.fightAt
				st_log(if Icons.hpDrops > 0 then seen else nil, string.format("a guard's shot at you is seen as an enemy hit: %s (you lost health %d times)", tostring(seen), Icons.hpDrops))
			elseif st.fv == 3 then
				local prey = Icons.prey
				local died = prey ~= nil and prey.dead
				st_log(if died then string.sub(Icons.firstHitBy, 1, 5) == "death" and S.firstHit else nil,
					string.format("a raider killed in one blow under fire starts the police timer (first hit: '%s'; died %s)", Icons.firstHitBy, tostring(died)))
			end
			st.fv += 1
			Icons.x.handsOff = {}
			if h ~= nil and valid(h) then
				local okc, cur = N("PED::GET_CURRENT_TARGET_FOR_PED", "h->h", h)
				dbg(string.format("fight test %d: guard's current target is the %s", st.fv,
					if okc and cur == st.ftarget then "chosen one" elseif okc and cur == me then "player" elseif okc and valid(cur) then "someone else" else "none (" .. tostring(okc) .. ")"))
			end
			if st.fv <= 3 and h ~= nil and valid(h) then
				st.step, st.t = 81, 0.0
			else
				if me ~= nil then
					pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", me, true)
				end
				stop_match(true)
				st_log(nil, "fight test: done")
				st.step, st.t = 9, 0.0
			end
		end
	elseif st.step == 3 then -- let the clearing run, then check
		if st.t > 15.0 and S.lastSweep.n >= st.sweeps0 + 3 then
			-- The game keeps walking fresh ambient peds in at the 100 m edge; each is removed on sight.
			-- What must never happen: one surviving removal, or any within 60 m of the base.
			st_log(S.lastSweep.back == 0 and S.lastSweep.near == 0, string.format("gang/world peds within 60 m of the base in the last full sweep: %d, back after removal: %d (new walk-ins removed out to 100 m: %d)", S.lastSweep.near, S.lastSweep.back, S.lastSweep.found))
			local want, have = 0, st_props_total()
			for _, sp in S.lootSpots do
				want += sp.left
			end
			st_log(have == want, string.format("loot props in place: %d of %d", have, want))
			local kinds = {}
			for _, sp in S.lootSpots do
				table.insert(kinds, sp.kind)
			end
			st_log(nil, "loot kinds: " .. table.concat(kinds, ", "))
			st_log(living_role("guard") == 5, string.format("guards alive %d/5", living_role("guard")))
			st_log(living_role("raider") >= 4, string.format("raiders alive %d (4 bots + you)", living_role("raider")))
			st_log(#marks.car == CFG.RAIDER_CARS, string.format("car marks: %d (want %d)", #marks.car, CFG.RAIDER_CARS))
			st_cars_at_marks("")
			-- Taking packages: stand at a loot spot and "press" the game prompts.
			local sp = S.lootSpots[1]
			if sp ~= nil then
				st.spot = sp
				st.startBagsPot = S.pot
				st.propsBefore = #sp.props
				local pb0 = st_player_bot()
				if pb0 ~= nil then
					-- You hold one bag with $15k; 3 more bags are out with your team (4 of 5 in play).
					pb0.bag, pb0.bags = 15000, 1
					S.bagsOut = 4
				end
				st_teleport(sp.x + 0.8, sp.y, sp.z)
				st.step, st.t = 4, 0.0
			else
				st_log(false, "no loot spots")
				st.step, st.t = 5, 0.0
			end
		elseif st.t > 60.0 then
			st_log(false, "clear_gang sweeps did not complete")
			st.step, st.t = 5, 0.0
		end
	elseif st.step == 4 then -- taking packages through the game prompts
		local pb = st_player_bot()
		local sp = st.spot
		if me ~= nil and sp ~= nil and st.t < 16.0 then
			local x, y = coords(me) -- keep the player at the spot (bots may push)
			if x ~= nil and dist2d(x, y, sp.x, sp.y) > 2.0 then
				st_teleport(sp.x + 0.8, sp.y, sp.z)
			end
		end
		if st.t > 1.5 and sp ~= nil and Icons.restZ == nil then
			local rest: { [string]: number } = {}
			Icons.restZ = rest
			for _, h in sp.props do
				local hx, hy, hz = coords(h)
				if hx ~= nil then
					Icons.restXY[h] = { hx, hy }
				end
				rest[h] = if type(hz) == "number" then hz else 0.0
				pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 0.0, 0.0, -1.0)
			end
		end
		if st.t > 2.0 and sp ~= nil and me ~= nil and Icons.kick == nil and #sp.props > 1 then
			local h = sp.props[#sp.props]
			local hx, hy = coords(h)
			if hx ~= nil then -- a kick: it slides away and must not count as taken
				if Icons.restZ ~= nil then
					Icons.restZ[h] = nil
				end
				Icons.kick = { h = h, x = hx, y = hy, n = S.promptsMade }
				pcall(N, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, 4.0, 0.0, 2.0)
			end
		end
		if st.t > 3.8 and st.takes == 0 and Icons.kick ~= nil and Icons.kick.n >= 0 then
			local k = Icons.kick
			local hx, hy = coords(k.h)
			local far = if hx ~= nil then dist2d(hx, hy, k.x, k.y) else -1.0
			local same = S.promptsMade == k.n
			st_log(if same and far <= 1.2 then nil else same and far > 1.2, string.format("a kicked package slides %.1f m and is not counted as taken (booked %d)", far, S.promptsMade - k.n))
			k.n = -1
			-- Two half-full bags stay two bags, and each has its own limit.
			local out0 = S.bagsOut
			local t = table.clone(S.bots[1])
			t.isPlayer, t.bag, t.bags, t.fill = false, 15000, 2, { 10000, 5000 }
			local a, a2, a3 = bag_add(t), bag_add(t), bag_add(t)
			local f = Icons.fills(t)
			st_log(a == 1 and a2 == 1 and a3 == 2 and f[1] == 20000 and f[2] == 10000 and S.bagsOut == out0,
				string.format("half-full bags are filled one by one: $%d + $%d (want $20000 + $10000), new bags %d", f[1] or -1, f[2] or -1, S.bagsOut - out0))
			bag_add(t)
			bag_add(t)
			st_log(not bag_room(t) and t.bag == 40000 and t.bags == 2, string.format("two full bags take nothing more: %d bags, $%d", t.bags, t.bag))
			S.bagsOut = out0
		end
		if st.t > 3.0 and not st.promptChecked then
			st.promptChecked = true
			local props = 0
			local mx, my, mz = coords(me or "")
			for _, s2 in S.lootSpots do
				for _, h in s2.props do
					local hx, hy, hz = coords(h)
					if mx ~= nil and hx ~= nil and dist2d(mx, my, hx, hy) <= PROMPT_RANGE and math.abs(mz - hz) <= 2.5 then
						props += 1
					end
				end
			end
			local blocked = 0
			for _, s2 in S.lootSpots do
				for _, h in s2.props do
					if blockedNow[h] then
						blocked += 1
					end
				end
			end
			st_log(S.prompts_up == props and props > 0 and blocked == 0, string.format("the game may offer all %d packages within %.0f m (offered: %d, blocked anywhere: %d)", props, PROMPT_RANGE, S.prompts_up, blocked))
			st.calm0 = S.promptsMade
			local lowest, highest = math.huge, -math.huge
			if sp ~= nil then
				for _, h in sp.props do
					local _, _, hz = coords(h)
					if type(hz) == "number" then
						lowest, highest = math.min(lowest, hz), math.max(highest, hz)
					end
				end
				st_log(lowest >= sp.z - 3.5 and highest <= sp.z - 0.25, string.format("packages at that spot rest between z %.2f and %.2f (floor about %.2f)", lowest, highest, sp.z - 1.0))
				local fell, n = 0.0, 0
				for _, h in sp.props do
					local hx, hy, hz = coords(h)
					local z0 = (Icons.restZ or {})[h]
					if type(hz) == "number" and z0 ~= nil then
						fell = math.max(fell, z0 - hz)
						n += 1
						local xy = Icons.restXY[h]
						if z0 - hz > 0.1 and xy ~= nil then
							dbg(string.format("package %d fell %.2f m to z %.2f, %.2f m sideways", n, z0 - hz, hz, dist2d(hx or 0, hy or 0, xy[1], xy[2])))
						end
					end
				end
				st_log(n > 0 and fell < 0.1, string.format("no package floats: pushed down, the %d packages fell %.2f m at most (%d put back)", n, fell, Icons.lootResets))
			end
			dbg("SELFTEST SNAP prompts")
		end
		if st.takes < 5 and st.t > 4.0 + st.takes * 2.2 then
			st.takes += 1
			S.forceTake = true -- as if the game's pickup took the nearest package
		end
		if st.t > 16.5 and not st.ok2 then
			st.ok2 = true
			dbg("SELFTEST SNAP full")
		end
		if st.t > 18.0 then
			st.ok2 = false
			local bag = if pb ~= nil then pb.bag else -1
			local bags = if pb ~= nil then pb.bags else -1
			st_log(bag == 2 * CFG.BAG_MAX and bags == 2, string.format("5 packages: first bag topped up to $20k, then a second bag filled: %d bags, $%d (want 2, $%d)", bags, bag, 2 * CFG.BAG_MAX))
			st_log(S.clock - Icons.shutT < 0.5, "bags full by the goods: the pickup button is kept from the game")
			st_log(S.bagsOut == CFG.BAGS_PER_ROUND, string.format("bags in play this round %d/%d", S.bagsOut, CFG.BAGS_PER_ROUND))
			st_log(S.pot == st.startBagsPot - 5 * CFG.ITEM_VALUE, string.format("pot %d -> %d", st.startBagsPot, S.pot))
			st_log(sp ~= nil and #sp.props == st.propsBefore - 5, string.format("packages at that spot %d -> %d", st.propsBefore, if sp ~= nil then #sp.props else -1))
			local open = 0
			for _, s2 in S.lootSpots do
				for _, h in s2.props do
					if not blockedNow[h] then
						open += 1
					end
				end
			end
			st_log(open == 0 and S.prompts_up == 0, string.format("both bags full: the game may not offer any package now (open: %d, offered: %d)", open, S.prompts_up))
			local booked = S.promptsMade - st.calm0
			st_log(booked == 5, string.format("packages booked into your bags: %d (want 5)", booked))
			st.bot = nil -- (an earlier step leaves a handle here)
			st.step, st.t = 42, 0.0 -- dropped bags
		end
	elseif st.step == 42 then -- a raider bot with a bag dies: the bag falls
		if st.t > 0.5 and st.bot == nil then
			Drops.botsOff = true
			for _, o in S.bots do
				if not o.isPlayer and not o.dead and bot_role(o) == "raider" and o.handle ~= nil and valid(o.handle) then
					o.bag, o.bags = 10000, 1
					st.bot = o.handle
					st_log(nil, string.format("bag bot %s%d gets a $10000 bag (dead flag %s, game dead %s)", o.team, o.idx, tostring(o.dead), tostring(ask("ENTITY::IS_ENTITY_DEAD", "h->b", o.handle))))
					pcall(N, "ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", o.handle, 0, ZERO16, false, false)
					break
				end
			end
			if st.bot == nil then
				st_log(false, "no raider bot to drop a bag")
				st.bot = "none"
			end
		elseif st.t > 0.5 and st.t < 3.0 and st.bot ~= nil and st.bot ~= "none" and valid(st.bot)
			and not ask("ENTITY::IS_ENTITY_DEAD", "h->b", st.bot) then
			pcall(N, "ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", st.bot, 0, ZERO16, false, false) -- the first try may not take
		elseif st.t > 4.0 then
			for _, o in S.bots do
				if o.handle == st.bot then
					local _, hp = N("ENTITY::GET_ENTITY_HEALTH", "h->i32", o.handle)
					st_log(nil, string.format("bag bot %s%d: dead flag %s, game dead %s, health %s, bags %d $%d, in vehicle %s", o.team, o.idx, tostring(o.dead),
						tostring(ask("ENTITY::IS_ENTITY_DEAD", "h->b", o.handle)), tostring(hp), o.bags, o.bag, tostring(ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", o.handle, false))))
				end
			end
			local d = Drops.list[1]
			st_log(#Drops.list == 1 and d ~= nil and d.money == 10000, string.format("a dead raider's bag lies on the ground: %d bag(s), $%d", #Drops.list, if d ~= nil then d.money else 0))
			st_log(nil, string.format("dropped bag object made: %s", tostring(d ~= nil and d.h ~= nil)))
			if d ~= nil then
				st_teleport(d.x, d.y, d.z) -- both your hands are full: you may not take it
			end
			st.bot = nil
			st.step, st.t = 43, 0.0
		end
	elseif st.step == 43 then
		if st.t > 2.0 and st.bot == nil then
			st_log(#Drops.list == 1, string.format("with 2 bags you leave the dropped bag where it is (on the ground: %d)", #Drops.list))
			local d0 = Drops.list[1]
			st_log(d0 ~= nil and d0.h ~= nil and valid(d0.h), "the dropped bag shows on the floor")
			dbg("SELFTEST SNAP dropbag")
			local pb = st_player_bot()
			if pb ~= nil then
				pb.bag, pb.bags = 20000, 1 -- as if one full bag were handed over: one hand free
				st_log(not bag_room(pb), string.format("all %d bags of the round in play: no new bag for you (in play %d)", CFG.BAGS_PER_ROUND, S.bagsOut))
			end
			st.bot = "moved"
			local d = Drops.list[1]
			if d ~= nil then
				st_teleport(d.x + 3.0, d.y, d.z)
			end
		elseif st.t > 3.5 and st.bot == "moved" then
			local d = Drops.list[1]
			if d ~= nil then
				st_teleport(d.x, d.y, d.z) -- walk back onto it with a free hand
			end
			st.bot = "back"
		elseif st.t > 6.0 and st.bot == "back" then
			local pb = st_player_bot()
			st_log(#Drops.list == 0 and pb ~= nil and pb.bags == 2 and pb.bag == 30000, string.format("picked up the dropped bag: on the ground %d, you carry %d bags, $%d (want 0, 2, $30000)",
				#Drops.list, if pb ~= nil then pb.bags else -1, if pb ~= nil then pb.bag else -1))
			st.bot = nil
			Drops.botsOff = false
			if st.quick then
				st_log(nil, "quick test: last, the getaway cars")
				st.takes = 0
				st.step, st.t = 74, 9.0
				return
			end
			local rx, ry, rz = st_roof_spot()
			st_teleport(rx, ry, rz) -- the roof while guards live: must be put back
			st.step, st.t = 41, 0.0
		end
	elseif st.step == 41 then
		if st.t > 2.5 then
			local x, y, z = coords(me or "")
			st_log(x ~= nil and not on_roof(x, y, z or 0), string.format("raider (you) kept off the roof while guards live (now z %.1f)", z or 0))
			-- First hit: a guard loses health with no attacker (a fall): must not count.
			S.firstHit, S.policeTimer, Icons.firstHitBy = false, -1.0, ""
			st.bot = nil
			for _, b in S.bots do
				local h = b.handle
				if st.bot == nil and not b.isPlayer and not b.dead and bot_role(b) == "guard" and h ~= nil and valid(h) then
					st.bot = h
					local _, hp = N("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
					pcall(N, "ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", h)
					pcall(N, "ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", h, math.max((if type(hp) == "number" then hp else 200) - 20, 1), ZERO16, false, false)
				end
			end
			st.step, st.t = 50, 0.0
		end
	elseif st.step == 50 then
		if st.t > 1.0 then
			local tag, near = "?", false
			for _, b in S.bots do
				if st.bot ~= nil and b.handle == st.bot then
					tag = b.team .. b.idx
					near = Icons.enemy_hit(b, st.bot)
				end
			end
			st_log(if near then nil else tag ~= "?" and Icons.firstHitBy ~= "hit " .. tag, string.format("guard %s hurt by nobody does not start the police timer (first hit: '%s'; an enemy near or firing: %s)", tag, Icons.firstHitBy, tostring(near)))
			-- ...then that guard dies in one blow right beside you (an enemy within reach).
			S.firstHit, S.policeTimer, Icons.firstHitBy = false, -1.0, ""
			local px, py, pz = coords(me or "")
			if st.bot ~= nil and me ~= nil and px ~= nil then
				set_ped_pos(st.bot, px + 1.2, py, pz)
				pcall(N, "ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", st.bot, 0, me, false, false)
			end
			st.step, st.t = 51, 0.0
		end
	elseif st.step == 51 then
		if st.t > 1.0 then
			local tag = "?"
			for _, b in S.bots do
				if st.bot ~= nil and b.handle == st.bot and b.dead then
					tag = b.team .. b.idx
				end
			end
			st_log(S.firstHit and Icons.firstHitBy == "death " .. tag, string.format("guard %s killed in one blow starts the police timer (first hit: '%s')", tag, Icons.firstHitBy))
			st.bot = nil
			st.step, st.t = 5, 0.0
		end
	elseif st.step == 5 then -- police: fake the first hit and skip the 60 s wait
		S.firstHit = true
		S.policeTimer = CFG.POLICE_DELAY - 0.5
		st_log(nil, "first hit forced; police dispatch now")
		st.step, st.t = 6, 0.0
	elseif st.step == 6 then
		local arrived = 0
		for k = 1, CFG.POLICE_CARS do
			local cs = S.carState[k]
			if cs ~= nil and cs.arrived then
				arrived += 1
			end
		end
		if arrived == CFG.POLICE_CARS or st.t > 150.0 then
			st_log(arrived == CFG.POLICE_CARS, string.format("police cars on scene: %d/%d after %.0f s", arrived, CFG.POLICE_CARS, st.t))
			for k = 1, CFG.POLICE_CARS do
				local c = S.policeCars[k]
				if c ~= nil and valid(c) then
					st_log(Icons.sirenOn[k] == true, string.format("police car %d drove in with its siren on (now %s)", k, tostring(ask("VEHICLE::IS_VEHICLE_SIREN_ON", "h->b", c))))
					st_log(Icons.sirenHeard[k] == true, string.format("police car %d: siren sounded on the way", k))
				end
			end
			local c1 = S.policeCars[1]
			local x1: number?, y1: number = nil, 0.0
			if c1 ~= nil and valid(c1) then
				local ax, ay = coords(c1)
				x1, y1 = ax, ay
			end
			for k = 1, CFG.POLICE_CARS do
				local c = S.policeCars[k]
				if c ~= nil and valid(c) then
					local x, y, z = coords(c)
					if x ~= nil then
						local dm = dist2d(x, y, CFG.MOTEL.x, CFG.MOTEL.y)
						local d1 = if x1 ~= nil then dist2d(x, y, x1, y1) else -1
						st_log(dm < 110.0, string.format("police car %d: %.0f m from the motel, %.0f m from car 1, z %.0f", k, dm, d1, z))
					end
				else
					st_log(false, string.format("police car %d missing", k))
				end
			end
			st.step, st.t = 7, 0.0
		end
	elseif st.step == 7 then -- officers out?
		if st.t > 8.0 then
			local out, alive = 0, 0
			for _, b in S.bots do
				if b.team == "P" and not b.dead and b.handle ~= nil and valid(b.handle) then
					alive += 1
					if not ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", b.handle, false) then
						out += 1
					end
				end
			end
			st_log(alive > 0 and out == alive, string.format("officers alive %d (the rest fell in the fight), out of their cars %d", alive, out))
			-- Like a real fight: two guards die before the round ends (their bodies must not stay).
			local killed = 0
			for _, b in S.bots do
				if killed < 2 and not b.isPlayer and bot_role(b) == "guard" and b.handle ~= nil and valid(b.handle) then
					pcall(N, "ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", b.handle, 0, string.rep("\0", 16), false, false)
					killed += 1
				end
			end
			st_log(nil, string.format("killed %d guards before ending round 1", killed))
			-- Police zone: an officer who has not been in it yet may stand outside it.
			st.bot = nil
			local inside = 0
			for _, b in S.bots do
				local h = b.handle
				if b.team == "P" and not b.dead and h ~= nil and valid(h) then
					inside += if b.inZone then 1 else 0
					if st.bot == nil then
						st.bot = h
						b.inZone = nil
						set_ped_pos(h, CFG.MOTEL.x + 1015.0, CFG.MOTEL.y, base_z() + 30.0)
					end
				end
			end
			st_log(inside == alive, string.format("officers marked as in the police zone: %d of %d", inside, alive))
			st.step, st.t = 70, 0.0
		end
	elseif st.step == 70 or st.step == 71 then
		if st.t > 0.6 then
			local x, y = coords(st.bot or "")
			local d = if x ~= nil then dist2d(x, y, CFG.MOTEL.x, CFG.MOTEL.y) else -1.0
			if st.step == 70 then
				st_log(d > CFG.POLICE_ZONE, string.format("officer not in the zone yet is left alone outside it (%.0f m)", d))
				for _, b in S.bots do
					if st.bot ~= nil and b.handle == st.bot then
						b.inZone = true
					end
				end
				st.step, st.t = 71, 0.0
			else
				st_log(d >= 0 and d <= CFG.POLICE_ZONE, string.format("officer who was in the zone is put back into it (%.0f m)", d))
				st.bot = nil
				st.step, st.t = 76, 0.0
			end
		end
	elseif st.step == 76 or st.step == 77 then -- the police go into the locked building
		if Icons.x.police_in_check(st) then
				-- Heli: a floor below it, guards "dead": no escape.
				S.guardsDead = true
				local hx, hy, hz = heli_spot()
				st_teleport(hx - 2.5, hy + 2.5, hz - 5.0)
				st.step, st.t = 72, 0.0
		end
	elseif st.step == 72 then
		if st.t > 1.0 then
			local pb = st_player_bot()
			local _, _, z = coords(me or "")
			st_log(pb ~= nil and not pb.escaped, string.format("under the heli (z %.1f, heli %.1f) you have not escaped", z or 0, S.heliPos.z))
			local rx, ry, rz = st_roof_spot()
			st_teleport(rx, ry, rz)
			st.step, st.t = 73, 0.0
		end
	elseif st.step == 73 then
		if st.t > 1.0 then
			local pb = st_player_bot()
			local _, _, z = coords(me or "")
			st_log(pb ~= nil and pb.escaped, string.format("on the roof at the heli (z %.1f) you have escaped", z or 0))
			st.takes = 0
			st.step, st.t = 74, 9.0
		end
	elseif st.step == 74 then -- a picture of each getaway car, taken from where the camera looks
		if st.t > 4.0 then
			st.takes += 1
			local c = marks.car[st.takes]
			if c ~= nil and st.takes <= CFG.RAIDER_CARS then
				local okr, _, _, yaw = N("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
				local a = if okr and type(yaw) == "number" then yaw else 0.0
				st_teleport(c.x + math.sin(a) * 5.0, c.y - math.cos(a) * 5.0, c.z + 0.5)
				st.t = 0.0
				st.promptChecked = false
			elseif st.takes == CFG.RAIDER_CARS + 1 and not st.quick then -- the heli on the roof as well
				st_teleport(S.heliPos.x + 5.0, S.heliPos.y, S.heliPos.z + 0.5)
				st.t = 0.0
				st.promptChecked = false
			elseif st.takes > CFG.RAIDER_CARS + 1 and st.takes <= CFG.RAIDER_CARS + 1 + CFG.POLICE_CARS and not st.quick and valid(S.policeCars[st.takes - CFG.RAIDER_CARS - 1]) then -- a police car
				local okr, _, _, yaw = N("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
				local a = if okr and type(yaw) == "number" then yaw else 0.0
				local cx, cy, cz = coords(S.policeCars[st.takes - CFG.RAIDER_CARS - 1])
				st_teleport((cx or 0.0) + math.sin(a) * 6.0, cy - math.cos(a) * 6.0, cz + 0.5)
				st.t = 0.0
				st.promptChecked = false
			else
				local hz = if S.heli ~= nil then Icons.height(S.heli) else nil
				st_log(nil, string.format("heli %.2f m over the roof", hz or -1.0))
				if st.quick then
					stop_match(true)
					st.step, st.t = 9, 0.0
					return
				end
				end_round("forced")
				st.bank = { r = S.roundBanked.B, g = S.pot - S.roundBanked.P, p = S.roundBanked.P }
				st.step, st.t = 8, 0.0
			end
		elseif st.t > 2.5 and not st.promptChecked then
			st.promptChecked = true
			local rc = S.raiderCars[st.takes]
			if rc ~= nil and valid(rc) then
				local up = Icons.height(rc)
				local pitch, roll = Icons.tilt(rc)
				local mx, my = coords(me or "")
				local rx, ry = coords(rc)
				local away = if mx ~= nil and rx ~= nil then dist2d(mx, my, rx, ry) else 999.0
				st_log(if away < 15.0 then up ~= nil and up < 0.8 and math.abs(pitch) < 15.0 and math.abs(roll) < 15.0 else nil,
					string.format("%.0f m from getaway car %d: on the ground (%.2f m, pitch %.0f, roll %.0f)", away, st.takes, up or -1.0, pitch, roll))
			end
			dbg("SELFTEST SNAP car" .. tostring(st.takes))
			if st.takes == CFG.RAIDER_CARS and rc ~= nil and valid(rc) then -- four passengers beside a driver?
				local riders: { string } = {}
				st.riders = riders
				st.ridersMax = 0
				for _, b in S.bots do
					local h = b.handle
					if h ~= nil and not b.isPlayer and not b.dead and valid(h) and #riders < 4 and bot_role(b) ~= "guard" then -- (guards are pulled back into the building)
						pcall(N, "PED::SET_PED_INTO_VEHICLE", "h,h,i32->", h, rc, #riders)
						table.insert(riders, h)
					end
				end
			end
		elseif st.t <= 3.0 and st.riders ~= nil then -- the most seated at once (a fighting bot climbs out again)
			local n = 0
			for _, h in st.riders do
				n += if ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", h, false) then 1 else 0
			end
			st.ridersMax = math.max(st.ridersMax or 0, n)
		elseif st.riders ~= nil then
			local n = st.ridersMax or 0
			for _, h in st.riders do
				pcall(N, "TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", h, false, false)
			end
			st_log(if #st.riders == 4 then n == 4 else nil, string.format("the raiders' van seats a driver and %d passengers (%d tried)", n, #st.riders))
			st.riders = nil
		end
	elseif st.step == 8 then -- round 2: the player is a guard now
		if S.state == "active" and S.round == 2 then
			if st.t < 200.0 and st.ff0 < 0 then
				st.ff0 = S.ffHits
				st.t = 0.0
				local pb = st_player_bot()
				st_log(pb ~= nil and bot_role(pb) == "guard", "round 2: you are " .. (if pb ~= nil then bot_role(pb) else "?"))
				st_log(S.setupLeft > 0, string.format("round 2 setup phase running: %.0f s left", S.setupLeft))
				local ga, rb = 0, 0
				for _, b in S.bots do
					local okg, g = N("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->u32", b.handle or "")
					if okg and g == group_of(bot_role(b)) then
						ga += if b.team == "A" and bot_role(b) == "raider" then 1 else 0
						rb += if b.team == "B" and bot_role(b) == "guard" then 1 else 0
					end
				end
				st_log(ga == 5 and rb == 5, string.format("round 2 sides switched: %d of team A raid, %d of team B guard (want 5, 5)", ga, rb))
				local k = st.bank
				if k ~= nil then
					st_log(k.r > 0 and S.banked.B == k.r and S.banked.A == k.g and S.banked.P == k.p,
						string.format("round 1 money is in the totals: raiders (B) $%d, guards (A) $%d, police $%d (want $%d, $%d, $%d)", S.banked.B, S.banked.A, S.banked.P, k.r, k.g, k.p))
				end
				local carried = 0
				for _, b in S.bots do
					carried += b.bags
				end
				st_log(carried == 0 and S.pot == CFG.POT and S.bagsOut == 0 and #Drops.list == 0,
					string.format("round 2 starts clean: pot $%d, bags carried %d, bags used %d, bags on the floor %d", S.pot, carried, S.bagsOut, #Drops.list))
				st_log(Drops.kits(me or "")[Drops.LOOT_BAG] == nil, "no game loot bag on your shoulder in round 2")
				local open = 0
				for _, s2 in S.lootSpots do
					for _, h in s2.props do
						if not blockedNow[h] then
							open += 1
						end
					end
				end
				st_log(S.prompts_up == 0 and open == 0, string.format("round 2 (guard): packages the game may offer you %d (open %d)", S.prompts_up, open))
				st.sweeps0 = S.lastSweep.n
				local rx, ry, rz = st_roof_spot()
				st_teleport(rx, ry, rz) -- guards may never stand on the roof
			elseif st.ff0 >= 0 and st.t > 3.0 and not st.ok2 then
				st.ok2 = true
				local x, y, z = coords(me or "")
				st_log(x ~= nil and not on_roof(x, y, z or 0) and in_outline(x, y), string.format("guard (you) put back off the roof, inside the building (now z %.1f)", z or 0))
			elseif st.ok2 and st.t > 4.0 and st.t < 24.0 then
				-- Look around the base from the loot spots and guard marks (screenshots for leftovers).
				local spots: { Spot } = {}
				for _, l in marks.loot do
					table.insert(spots, l)
				end
				for _, g in marks.guard do
					table.insert(spots, g)
				end
				local k = math.floor((st.t - 4.0) / 2.8) + 1
				local sp = spots[k]
				if sp ~= nil and st.takes ~= -k then
					st.takes = -k
					st_teleport(sp.x, sp.y, sp.z)
					if me ~= nil then
						pcall(N, "ENTITY::SET_ENTITY_HEADING", "h,f32->", me, math.rad((k * 97) % 360))
					end
					st.bot = nil
				elseif sp ~= nil and st.bot == nil and (st.t - 4.0) % 2.8 > 1.6 then
					st.bot = "snapped"
					dbg("SELFTEST SNAP tour" .. k)
				end
			elseif st.ff0 >= 0 and st.t > 24.0 and st.t < 60.0 then
				if S.setupLeft > 0 and st.setupAt >= 0 then
					st.setupAt = -1 -- once
					S.setupLeft = 0.05 -- setup over: raiders attack, you stand with your guards
					st.calm0 = S.ffCalm
					st_log(living_role("guard") == 5, string.format("round 2 guards alive %d/5 (you + 4 bots)", living_role("guard")))
					local spg = marks.guard[1]
					if spg ~= nil then
						st_teleport(spg.x, spg.y, spg.z)
					end
				end
			elseif st.ff0 >= 0 and st.t >= 60.0 then
				st_log(S.ffHits == st.ff0, string.format("teammate (guard) hits on you in round 2: %d", S.ffHits - st.ff0))
				st_log(S.ffCalm - st.calm0 <= 3, string.format("guard teammates that turned on you in 36 s of fighting: %d", S.ffCalm - st.calm0))
				st_log(S.lastSweep.back == 0 and S.lastSweep.near == 0, string.format("round 2 gang/world peds within 60 m of the base: %d, back after removal: %d (walk-ins removed: %d)", S.lastSweep.near, S.lastSweep.back, S.lastSweep.found))
				st_log(census.last == 0, string.format("round 2 census: game peds in/around the building: %d", census.last))
				st_cars_at_marks("round 2 ")
				-- End the whole match like holding 7.
				stop_match(true)
				st_log(nil, "match ended (as hold 7)")
				st.step, st.t = 9, 0.0
			end
		elseif st.t > 120.0 then
			st_log(false, "round 2 never went live (state " .. S.state .. ")")
			stop_match(true)
			st.step, st.t = 9, 0.0
		end
	elseif st.step == 9 then -- nothing of ours may drop back into the world
		if st.t > 4.0 then
			for i, c in marks.car do
				st_log(not st_vehicle_near(MODEL_RAIDER_CAR, c.x, c.y, c.z, 15.0), string.format("no raider car left at car mark %d after the match", i))
			end
			local hx, hy, hz = heli_spot()
			st_log(not st_vehicle_near(MODEL_HELI, hx, hy, hz, 20.0), "no heli left on the roof after the match")
			local px, py, pz = police_car_spot(1)
			st_log(not st_vehicle_near(Icons.SUV, CFG.MOTEL.x, CFG.MOTEL.y, base_z(), 100.0) and not st_vehicle_near(MODEL_POLICE_CAR, CFG.MOTEL.x, CFG.MOTEL.y, base_z(), 100.0), "no police car left at the motel after the match")
			st_log(not st_vehicle_near(Icons.SUV, px, py, pz, 40.0) and not st_vehicle_near(MODEL_POLICE_CAR, px, py, pz, 40.0), "no police car left at the police start after the match")
			st_log(S.vlookFaults == 0, string.format("no vehicle lookup faulted during the match (%d)", S.vlookFaults))
			local start = st.start
			if start ~= nil then
				st_teleport(start.x, start.y, start.z)
			end
			if me ~= nil then
				pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", me, false)
			end
			local ub = st.userB
			if ub ~= nil then
				marks.building = ub -- your own corners back (the test copy was never saved)
				st.userB = nil
			end
			st_log(nil, string.format("DONE: %d failed check(s)", st.fails))
			S.roundTag = string.format("Self-test done: %d failed check(s)", st.fails)
			ST = nil
		end
	end
end

vise.events.on("thraxa:selftest", function(payload: any)
	if ST ~= nil then
		return
	end
	Icons.restZ, Icons.lootResets = nil, 0
	Icons.kick = nil
	Icons.x.forced = true
	ST = { step = 0, t = 0.0, start = nil, results = {}, fails = 0, sweeps0 = 0, startBagsPot = 0, propsBefore = 0, ff0 = -1, spot = nil, promptChecked = false, bot = nil, calm0 = 0, setupAt = 0.0, ok1 = false, ok2 = false, takes = 0, worn = false, quick = payload == "quick", fight = payload == "fight", fv = 0, fc = {}, fc0 = 200, ftarget = nil, fflags = 0, mark = payload == "mark", blocks = payload == "blocks", cars = payload == "cars", savedB = {}, markN = 0, role0 = 1, userB = nil }
	dbg("SELFTEST INFO: requested" .. (if payload == "quick" then " (quick: packages and bag only)" else ""))
end)

vise.events.on("thraxa:goodslook", function(payload: any) -- only reads and logs the drugs you own
	Icons.x.goods_do(if type(payload) == "string" then payload else "look")
end)

Icons.gear.init({ N = N, player_ped = player_ped, dbg = dbg, me_bot = me_bot, bot_role = bot_role, side = function(): string
	return Icons.x.side
end })

-- Side test (tools/side_test.sh): a match on the side named, or "stop". What you chose yourself stays.
vise.events.on("thraxa:side", function(payload: any)
	if ST ~= nil or type(payload) ~= "string" then
		return
	end
	Icons.x.rush = payload == "police-now" or payload == "police-lost"
	Icons.x.loseCar = if payload == "police-lost" then 2 else 0
	if Icons.x.rush then
		payload = "police"
	end
	payload = Icons.lab.event(payload, Icons.x.T)
	if payload == nil then
		return
	end
	if Icons.x.SEAT[payload] == nil then
		stop_match(true)
		return
	end
	local own = Icons.x.side
	Icons.x.side, Icons.x.forced = payload, false
	start_match()
	Icons.x.side = own
	dbg("side test: " .. payload .. ", you are " .. Icons.x.my_role() .. (if S.active then "" else " (not started)"))
end)

-- Loot practice (tools/loot_practice.sh): a match with you alone as a raider, put at the goods.
vise.events.on("thraxa:loottest", function(payload: any)
	if ST ~= nil then
		return
	end
	if S.active then
		stop_match(false)
	end
	S.lootTest, S.lootPlaced = true, false
	start_match()
	S.lootTest = S.active
	if S.active and payload == "auto" then
		Icons.x.auto_start()
	end
	dbg("loot practice: " .. (if S.active then "starting" else "not started: " .. S.roundTag))
end)

Icons.x.init({
	delete_object = delete_object,
	place_player = place_player,
	police_car_spot = police_car_spot,
	car_of = car_of,
	V_FLAGS = V_FLAGS,
	forget_slot = function(key: string)
		vslots[key] = nil
	end,
	outside_point = outside_point,
	bldg_ground_z = bldg_ground_z,
	CREDIT_RANGE = CREDIT_RANGE,
	credit = credit,
	label_of = function(h: string): string
		return propLabel[h] or ""
	end,
	me_bot = me_bot,
	CFG = CFG,
	Icons = Icons,
	MODEL_POLICE_CAR = MODEL_POLICE_CAR,
	N = N,
	S = S,
	WorldNav = WorldNav,
	ask = ask,
	bot_role = bot_role,
	coords = coords,
	dbg = dbg,
	return_vehicle = return_vehicle,
	dist2d = dist2d,
	find_object = find_object,
	get_vehicle = get_vehicle,
	in_building = in_building,
	in_outline = in_outline,
	marks = marks,
	mm3 = mm3,
	player_ped = player_ped,
	player_vehicle = player_vehicle,
	seg_dist = seg_dist,
	set_ped_pos = set_ped_pos,
	st_bot_of = st_bot_of,
	st_log = st_log,
	st_teleport = st_teleport,
	stop_match = stop_match,
	living_role = living_role,
	valid = valid,
	vehicle_failed = vehicle_failed,
	raid_target = raid_target,
	add_blip_at = add_blip_at,
	remove_blip = remove_blip,
	role = function(): string
		return MARK_ROLES[markRole]
	end,
})

local junkVeh: string? = nil

-- Where the vehicle pool looks for strays of our models when the script starts.
vpoolHook.centres = function(): { { number } }
	local px, py, pz = police_car_spot(1)
	local hx, hy, hz = heli_spot()
	local m = CFG.MOTEL
	local c: { { number } } = { { m.x, m.y, base_z(), 60.0 }, { hx, hy, hz, 40.0 }, { px, py, pz, 60.0 } }
	for _, cm in marks.car do
		table.insert(c, { cm.x, cm.y, cm.z, 15.0 })
	end
	for _, list in { marks.roadblock, marks.spikes } do
		for _, p in list do
			table.insert(c, { p.x, p.y, p.z, 12.0 })
		end
	end
	return c
end

local firstTick = true
local hold7, hold7Done = 0.0, false
local holdMinus = 0.0
vise.on_tick(function(dt: number)
	S.clock += dt
	if S.active and (S.state == "active" or S.state == "spawning") then
		Icons.watch_shots()
		protect_player_from_team()
		calm_teammates(dt)
	end
	loot_tick(dt)
	Icons.x.icons_tick()
	if S.active and S.state == "active" then
		Drops.tick()
	end
	local ct = census.tick
	if ct ~= nil then
		ct()
	end
	local vt = vpoolHook.tick
	if vt ~= nil then
		vt(player_vehicle())
	end
	if S.active then
		-- Stop the game re-populating the base (the gang kept respawning after each sweep).
		pcall(N, "PED::SET_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
		pcall(N, "PED::SET_SCENARIO_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
		pcall(N, "PED::_SET_WANDERING_PED_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
		pcall(N, "VEHICLE::SET_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
		pcall(N, "VEHICLE::SET_RANDOM_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
		pcall(N, "VEHICLE::SET_PARKED_VEHICLE_DENSITY_MULTIPLIER_THIS_FRAME", "f32->", 0.0)
	end
	if firstTick then
		firstTick = false

		sweep_helis() -- remove strays left by older versions
	end
	if vise.input.just_pressed(Icons.x.KEYS.wall) then -- ' : pink wall on/off. Never 186, 218 or 219 ([): The Contractor's helper takes a read of those as "hold the game's controls", and you can't leave a car
		Icons.x.wall_toggle()
	end
	if vise.input.just_pressed(Icons.x.KEYS.save) then -- save a spawn here
		mark_here()
	end
	if vise.input.just_pressed(Icons.x.KEYS.role) then -- next team to mark
		markRole = (markRole % #MARK_ROLES) + 1
		S.roundTag = Icons.x.MARK_HELP[MARK_ROLES[markRole]] or "Marking spawns for: " .. MARK_ROLES[markRole]
	end
	-- undo: tap = take back the last mark of this kind, hold 2 s = clear them all
	if vise.input.is_down(Icons.x.KEYS.undo) then
		holdMinus += dt
		if holdMinus >= 2.0 and holdMinus - dt < 2.0 then
			marks[MARK_ROLES[markRole]] = {}
			save_marks()
			S.roundTag = "Cleared all " .. MARK_ROLES[markRole] .. " marks"
		end
	elseif holdMinus > 0.0 then
		if holdMinus < 2.0 then
			local list = marks[MARK_ROLES[markRole]]
			if #list > 0 then
				table.remove(list)
				save_marks()
			end
			S.roundTag = string.format("Took back the last %s mark (%d left)", MARK_ROLES[markRole], #list)
		end
		holdMinus = 0.0
	end
	Icons.shot_tick()
	Icons.mark_tick()
	Icons.x.wall_tick()
	Icons.x.heads_tick()
	Icons.x.doors_tick()
	Icons.gear.tick(dt, S.active)
	Icons.lab.tick(dt, Icons.x.T)
	Icons.x.goods_tick(N, player_ped, dbg)
	Icons.x.count_tick(dt, Icons.x.T)
	Icons.x.auto_tick(dt, Icons.x.T)
	if vise.input.just_pressed(Icons.x.KEYS.flag) then -- remove the vehicle you're sitting in, every round from now on
		local v = player_vehicle()
		if v ~= nil then
			local okm, mv = N("ENTITY::GET_ENTITY_MODEL", "h->u64", v)
			local mk = if okm then model_key(mv) else nil
			if mk ~= nil and not table.find(extraModels, mk) then
				table.insert(extraModels, mk)
				pcall(vise.storage.set, "extra_vehicle_models", extraModels)
			end
			junkVeh = v
			S.roundTag = "Vehicle flagged — get out and it disappears (and is cleared every round)"
			dbg("flagged vehicle model " .. tostring(mk))
		else
			local me = player_ped()
			if me ~= nil and flagScan == nil then
				local x, y, z = coords(me)
				if x ~= nil then
					start_flag_scan(x, y, z)
				end
			end
		end
	end
	flag_scan_tick()
	if junkVeh ~= nil and player_vehicle() ~= junkVeh then
		local v = junkVeh :: string
		junkVeh = nil
		remove_entity(v, false, true) -- flagged junk: never comes back
	end
	if vise.input.just_pressed(Icons.x.KEYS.hud) then
		S.hudOn = not S.hudOn
	end
	if vise.input.just_pressed(Icons.x.KEYS.start) then
		Icons.x.forced = false
		start_match()
	end
	if not S.active and vise.input.just_pressed(Icons.x.KEYS.side) then
		Icons.x.side_next()
	end
	if S.active then
		Icons.x.police_wait(Icons.x.T)
	end
	-- stop: tap = end this round | hold 2 s = end the whole match (bots, cars and loot removed,
	-- the area's own people and cars given back to the game).
	if S.active and vise.input.is_down(Icons.x.KEYS.stop) then
		hold7 += dt
		if hold7 >= 2.0 and not hold7Done then
			hold7Done = true
			stop_match(true)
			S.roundTag = "MATCH ENDED — press 7 to start a new one"
			dbg("match ended by the player (hold 7)")
		elseif not hold7Done then
			S.roundTag = "Keep holding 0 to end the whole match..."
		end
	elseif hold7 > 0.0 then
		if not hold7Done and S.active and S.state == "active" then
			end_round("forced") -- a tap: end only this round
		end
		hold7 = 0.0
		hold7Done = false
	end
	if S.active then
		round_tick(dt)
	end
	selftest_tick(dt)
end)

load_marks()

vise.on_unload(function(_reason)
	stop_match(true)
	pcall(Icons.gear.flush)
end)
