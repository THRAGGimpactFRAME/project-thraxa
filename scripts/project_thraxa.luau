--!strict
-- ============================================================================
-- PROJECT THRAXA — offline prototype (Phase 1)
-- 5v5v5: Guards (defend base + loot) vs Raiders (steal) vs Police (sabotage).
-- Location: La Cascara Motel, Port Gellhorn (-6866.5, 3958.5).
-- 6 rounds; Guards & Raiders swap roles each round; Police never swap.
--
-- Controls:
--   6 = start / restart a match (15 bots; you spectate & can take a slot later)
--   7 = force end current round
--   8 = toggle this HUD
--
-- Safe removal: delete or rename this file. VISE hot-reloads; nothing in the
-- game is modified. On unload every spawned bot/vehicle/blip is cleaned up.
-- ============================================================================
local WorldNav = require("world_nav")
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
	BAG_VALUE = 10000,
	BAGS_PER_RAIDER = 2,
	FILL_SECONDS = 12.0, -- seconds per 10k bag (bots only; tune 1-2 min/team)
	POLICE_DELAY = 60.0, -- 1 min after first real hit
	ROUND_TIME = 600.0, -- 10 min safety cap
	CONFISCATE_PCT = 0.25,
	HELI_OFFSET = { x = 0.0, y = 0.0, z = 18.0 }, -- above motel roof
	CLEAR_RADIUS = 100.0, -- peds/animals/vehicles/helis/planes removed around the base each round
	POLICE_CARS = 3, -- officers 1+2, 3+4, 5
	BLDG_MARGIN = 1.5, -- metres of slack around the marked building outline
}

-- Ped model keys = low 64 bits of MurmurHash3_x64_128(seed 0) of the lower-case name
-- (Kerosene's rule; checked against granger/buzzard). Fixed models so the sweep never
-- mistakes a bot for the base's own gang.
local ROLE_MODEL: { [string]: string } = {
	guard = "0x981AF9CDFF8A08EC", -- vise-validate: model-hash  cmp_hotel_m_00 (spawned by contractor_crew)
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
type LootSpot = { x: number, y: number, z: number, left: number, props: { string } } -- left = 10k bags still here

type Bot = {
	team: string, -- "A" | "B" (swap roles each round) | "P" (police, never swap)
	idx: number, -- 1..5 inside its team
	handle: string?, -- ped handle once claimed
	veh: string?, -- vehicle handle (police car)
	bags: number, -- filled bag count (raiders)
	bagProgress: number, -- 0..1 toward next bag
	spawn: { x: number, y: number, z: number },
	escaped: boolean,
	dead: boolean,
	health: number, -- last seen health (first-hit detection)
	entered: boolean, -- raider has entered the base zone (lock-in)
	isPlayer: boolean, -- the human player's slot (never spawned/deleted)
	blip: number?, -- moving map marker (coords blip refreshed each second)
	target: string?, -- current combat target (re-task only when it changes)
	last: { x: number, y: number, z: number }?, -- last allowed position (building lock-in)
}

type CarState = { started: boolean, fallback: boolean, checkT: number, checkD: number, arrived: boolean, born: number }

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
	raiderCar = nil :: string?,
	raiderCarSpawned = false,
	raiderLock = false, -- every raider is inside the building: nobody leaves until the guards are dead
	vehProtect = {} :: { [string]: boolean },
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
	driveStarted = false,
	driveFallback = false,
	driveCheckT = 0.0,
	driveCheckD = 0.0,
	vehBlips = {} :: { number },
	blipClock = 0.0,
	modelT = {} :: { [string]: number },
	hidden = {} :: { string },
	statClock = 0.0,
	cnt = { g = 0, r = 0, p = 0 },
	winner = "",
}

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

local function add_blip_at(x: number, y: number, z: number, colour: number, scale: number?): number?
	local ok, id = N("MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", STYLE_WAYPOINT, x, y, z)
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
	if S.raiderCar ~= nil then
		c[S.raiderCar] = true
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
local V_FLAGS = { 0, 0x7000, 0x2, 0x40, 0x42, 0x1000, 0x1002, 0x1040, 0x1042 } -- 0x1000 = helicopters

-- Call every tick until it returns the vehicle handle (nil while loading/pending).
local function get_vehicle(key: string, model: string, x: number, y: number, z: number, heading: number): string?
	local slot = vslots[key]
	if slot == nil then
		pcall(N, "STREAMING::REQUEST_MODEL", "u64->", model)
		if not ask("STREAMING::HAS_MODEL_LOADED", "u64->b", model) then
			return nil
		end
		local ok, r = N("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", model, x, y, z, math.rad(heading))
		vslots[key] = { x = x, y = y, z = z, t = S.clock, nextLook = 0.0, tries = 0, failed = not (ok and r == 1) }
		dbg(string.format("create vehicle %s at %.0f,%.0f,%.0f -> ok=%s r=%s", key, x, y, z, tostring(ok), tostring(r)))
		return nil
	end
	if slot.failed or S.clock < slot.nextLook then
		return nil
	end
	slot.nextLook = S.clock + LOOK_EVERY
	slot.tries += 1
	local claimed = claimed_set()
	local flag = V_FLAGS[(slot.tries % #V_FLAGS) + 1]
	-- Every other look asks for any model (0) and checks the model itself.
	local want = if slot.tries % 2 == 0 then model else "0x0000000000000000"
	local ok, v = N("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", slot.x, slot.y, slot.z, 25.0, want, flag)
	local okm, mv = N("ENTITY::GET_ENTITY_MODEL", "h->u64", v)
	if ok and valid(v) and not claimed[v] and okm and model_key(mv) == model_key(model) then
		pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", v, true, true)
		pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", v, true)
		pcall(N, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", model)
		dbg(string.format("vehicle %s found after %.1fs (flag 0x%X)", key, S.clock - slot.t, flag))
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
local MODEL_POLICE_CAR = "0x1226EFAFEE3CCE80" -- vise-validate: model-hash granger (Kerosene vehicles list, police preset)
local MODEL_HELI = "0x964E35F77D2E6F77" -- vise-validate: model-hash buzzard (Kerosene vehicles list)

local REL_COMPANION, REL_HATE, REL_NEUTRAL = 0, 5, 3

local function hash32(name: string): number
	local ok, h = pcall(vise.joaat, name)
	return (ok and type(h) == "number") and h or 0
end

local function setup_relationships()
	S.relG = hash32("SIERRA_GUARD")
	S.relR = hash32("SIERRA_RAIDER")
	S.relP = hash32("SIERRA_POLICE")
	local g, r, p = S.relG, S.relR, S.relP
	for _, pair in { { g, r }, { g, p }, { r, p }, { r, g }, { p, g }, { p, r } } do
		pcall(N, "PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", REL_HATE, pair[1], pair[2])
	end
	for _, grp in { g, r, p } do
		pcall(N, "PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", REL_COMPANION, grp, grp)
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
				bags = 0,
				bagProgress = 0.0,
				spawn = { x = 0.0, y = 0.0, z = 0.0 },
				escaped = false,
				dead = false,
				health = -1,
				entered = false,
				isPlayer = (team == "B" and i == 1),
				blip = nil,
				target = nil,
				last = nil,
			}
		end
	end
end

-- ---- Spawn marks: the player stands on a spot and saves it per team (persisted) ----
type Spot = { x: number, y: number, z: number, h: number? }
-- "car" = raiders' getaway car (one spot, heading kept); "building" = the motel outline:
-- walk around the building on the ground floor and save each corner in order.
local MARK_ROLES = { "raider", "police", "guard", "heli", "car", "building", "loot" }
local SINGLE_MARK: { [string]: boolean } = { heli = true, car = true }
local marks: { [string]: { Spot } } = { raider = {}, police = {}, guard = {}, heli = {}, car = {}, building = {}, loot = {} }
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
	if SINGLE_MARK[role] then
		marks[role] = {} -- a single spot
	end
	local okh, hd = N("ENTITY::GET_ENTITY_HEADING", "h->f32", me)
	local heading: number? = if okh and type(hd) == "number" then hd else nil
	table.insert(marks[role], { x = x, y = y, z = z, h = heading })
	save_marks()
	S.roundTag = string.format("Saved %s %s #%d", role, if role == "building" then "corner" else "spawn", #marks[role])
	dbg(string.format("MARK %s #%d %.2f,%.2f,%.2f h=%s", role, #marks[role], x, y, z, tostring(heading)))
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

-- Inside the marked outline (corners in walking order), with a little slack at the walls.
local function in_outline(x: number, y: number): boolean
	local poly = marks.building
	local n = #poly
	local inside = false
	local j = n
	for i = 1, n do
		local a, b = poly[i], poly[j]
		if (a.y > y) ~= (b.y > y) and x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x then
			inside = not inside
		end
		if seg_dist(x, y, a.x, a.y, b.x, b.y) <= CFG.BLDG_MARGIN then
			return true
		end
		j = i
	end
	return inside
end

local function in_building(x: number, y: number, z: number): boolean
	return bldg_ready() and in_outline(x, y) and z >= bldg_ground_z() - 3.0 and z <= bldg_roof_z() + 3.0
end

-- Guards: any floor between the ground floor and the roof (both excluded).
local function guard_floor_ok(z: number): boolean
	local g, r = bldg_ground_z(), bldg_roof_z()
	if r - g < 5.0 then
		return true -- roof height unknown: only the outline applies
	end
	return z >= g + 2.5 and z <= r - 2.0
end

local function bldg_center(): (number, number)
	local sx, sy = 0.0, 0.0
	for _, p in marks.building do
		sx += p.x
		sy += p.y
	end
	return sx / #marks.building, sy / #marks.building
end

local function assign_round_spawns()
	local m = CFG.MOTEL
	local z = base_z()
	for _, b in S.bots do
		local role = bot_role(b)
		local list = marks[role]
		if #list > 0 then
			-- Marked spots; when there are fewer spots than bots, spread them 2 m apart.
			local spot = list[((b.idx - 1) % #list) + 1]
			local lap = (b.idx - 1) // #list
			local ox, oy = 0.0, 0.0
			if lap > 0 then
				ox, oy = circle_point(0.0, 0.0, 1.2, b.idx * 72.0 + lap * 25.0)
			end
			b.spawn = { x = spot.x + ox, y = spot.y + oy, z = spot.z }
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
local LOADOUT_POLICE, REASON_LOADOUT = 0xADBC0C67, 0x066532DD -- lo_police_officer (npc_director.luau)
local LOOT_OFFSETS = {
	{ x = 6.0, y = 8.0 },
	{ x = -7.0, y = 6.0 },
	{ x = 8.0, y = -6.0 },
	{ x = -6.0, y = -8.0 },
	{ x = 0.0, y = 12.0 },
}
local LOOT_PICK = 4 -- loot spots used per round (random from the marked ones)
local SPAWN_COOLDOWN = 0.12
local spawn_clock = 0.0

-- Visible loot: cash piles at each active spot (one per 10k bag), removed as bags are filled.
local LOOT_MODELS = {
	"0xA58F01EEDEA115E1", -- vise-validate: model-hash prop_am_com_cash_pile_used_04a
	"0x4AC0C875D0CA22B7", -- vise-validate: model-hash prop_am_com_cash_pile_used_01a
	"0x57147A01FDD70491", -- vise-validate: model-hash prop_am_con_bag_player_rucksack_01a
}
local lootModel: string? = nil
type PropJob = { spot: LootSpot, x: number, y: number, z: number, t: number, created: boolean }
local propJobs: { PropJob } = {}

local function loot_model(): string
	if lootModel == nil then
		lootModel = LOOT_MODELS[1]
		for _, mdl in LOOT_MODELS do
			if ask("STREAMING::IS_MODEL_VALID", "u64->b", mdl) then
				lootModel = mdl
				break
			end
		end
		dbg("loot prop model " .. tostring(lootModel))
	end
	return lootModel :: string
end

local function delete_object(h: string)
	pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	pcall(N, "OBJECT::DELETE_OBJECT", "buf->", buffer.fromstring(h))
end

local function find_object(x: number, y: number, z: number, radius: number, taken: { [string]: boolean }): string?
	local mdl = loot_model()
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

-- Removes cash piles left near any marked loot spot (older rounds / script reloads).
local function sweep_loot_props()
	local n = 0
	for _, p in marks.loot do
		for _ = 1, 8 do
			local h = find_object(p.x, p.y, p.z - 0.9, 3.0, {})
			if h == nil then
				break
			end
			delete_object(h)
			if valid(h) then
				break
			end
			n += 1
		end
	end
	if n > 0 then
		dbg(string.format("loot props swept: %d", n))
	end
end

local function take_loot_prop(spot: LootSpot)
	local h = table.remove(spot.props)
	if h ~= nil then
		delete_object(h)
	end
end

local function queue_loot_props()
	propJobs = {}
	for _, sp in S.lootSpots do
		for i = 1, sp.left do
			local ox, oy = circle_point(0.0, 0.0, if i == 1 then 0.0 else 0.45, i * 120.0)
			table.insert(propJobs, { spot = sp, x = sp.x + ox, y = sp.y + oy, z = sp.z - 0.9, t = 0.0, created = false })
		end
	end
end

-- One cash pile at a time: create, then find it (VISE creation gives no handle).
local function loot_props_tick()
	local job = propJobs[1]
	if job == nil then
		return
	end
	local mdl = loot_model()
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
	local h = find_object(job.x, job.y, job.z, 1.0, taken_props())
	if h ~= nil then
		pcall(N, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
		pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
		table.insert(job.spot.props, h)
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
	-- Pick LOOT_PICK random spots this round and split the pot's bags across them (3/3/2/2).
	for i = #pool, 2, -1 do
		local j = math.random(1, i)
		pool[i], pool[j] = pool[j], pool[i]
	end
	local n = math.min(LOOT_PICK, #pool)
	local bags = CFG.POT // CFG.BAG_VALUE
	for i = 1, n do
		local p = pool[i]
		local share = bags // n + (if i <= bags % n then 1 else 0)
		S.lootSpots[i] = { x = p.x, y = p.y, z = p.z, left = share, props = {} }
	end
	local desc = {}
	for i, sp in S.lootSpots do
		desc[i] = string.format("%.0f,%.0f,%.0f=%d", sp.x, sp.y, sp.z, sp.left)
	end
	dbg("loot this round: " .. table.concat(desc, " | "))
end

-- Nearest spot that still has bags (nil when the base is empty).
local function nearest_loot_spot(x: number, y: number): LootSpot?
	local best: LootSpot?, bestD = nil, math.huge
	for _, s in S.lootSpots do
		local d = dist2d(x, y, s.x, s.y)
		if s.left > 0 and d < bestD then
			best, bestD = s, d
		end
	end
	return best
end

local SIGHT_RANGE = 60.0 -- bots only engage enemies they can actually see within this range
local CLOSE_RANGE = 20.0 -- ...or hear/feel this close

local function can_see(h: string, o: string): boolean
	local ok, los = N("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,i32->b", h, o, 17)
	return ok and los == true
end

local function nearest_enemy(role: string, h: string): string?
	local x, y = coords(h)
	if x == nil then
		return nil
	end
	local best, bestD = nil, SIGHT_RANGE
	for _, o in S.bots do
		local oh = o.handle
		if bot_role(o) ~= role and not o.dead and not o.escaped and oh ~= nil and valid(oh) then
			local ox, oy = coords(oh)
			if ox ~= nil then
				local d = dist2d(x, y, ox, oy)
				local hear = if role == "police" then 50.0 else CLOSE_RANGE
				if d < bestD and (d < hear or can_see(h, oh)) then
					best, bestD = oh, d
				end
			end
		end
	end
	return best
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
	pcall(N, "TASK::TASK_COMBAT_PED", "h,h,u32,i32,i32,i32->", h, target, 0, 16, 0, 0)
	pcall(N, "PED::SET_PED_KEEP_TASK", "h,b->", h, true)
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
	local t = nearest_enemy(role, h)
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

-- Deletes ambient peds (the original gang etc.) standing inside the base.
local function clear_gang()
	if next(pending) ~= nil then
		return -- a freshly queued bot could be mistaken for an ambient ped
	end
	local m = CFG.MOTEL
	local z = base_z()
	local claimed = claimed_set()
	local me = player_ped()
	local step = 16.0
	local r = CFG.CLEAR_RADIUS
	local probes, hits, removed, backAgain = 0, 0, 0, 0
	local gx = -r
	while gx <= r do
		local gy = -r
		while gy <= r do
			if gx * gx + gy * gy <= r * r then
				for probe = 1, 9 do
					local out = buffer.create(16)
					local ok, found = N(
						"PED::GET_CLOSEST_PED",
						"v3,f32,b,b,buf,b,b,b,b->b",
						m.x + gx,
						m.y + gy,
						z + ((probe - 1) % 3) * 7.0, -- ground floor, middle floors, roof
						12.0,
						true,
						true,
						out,
						false,
						false,
						false,
						false
					)
					probes += 1
					if not ok or found ~= true then
						continue
					end
					local h = buffer.readstring(out, 0, 16)
					if not valid(h) or h == me or claimed[h] then
						continue
					end
					local okm0, mv0 = N("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
					local mk0 = if okm0 then model_key(mv0) else nil
					if mk0 ~= nil and (mk0 == ROLE_MODEL.raider or mk0 == ROLE_MODEL.police or mk0 == ROLE_MODEL.guard) then
						continue -- one of ours (claimed or still arriving)
					end
					for _, hh in S.hidden do
						if hh == h then
							backAgain += 1
						end
					end
					hits += 1
					if S.gangModel == nil then
						local okm, mv = N("ENTITY::GET_ENTITY_MODEL", "h->u64", h)
						if okm then
							S.gangModel = model_key(mv)
							dbg("gang model " .. tostring(S.gangModel))
						end
					end
					delete_entity(h)
					if valid(h) then
						-- Owned by the game's own script (cannot be deleted): kill it, then park the
						-- body frozen and invisible under the base so the gang script cannot use it.
						pcall(N, "ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", h, 0, string.rep("\0", 16), false, false)
						pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, m.x + gx, m.y + gy, z - 60.0, false, false, false, 0.0)
						pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
						pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
						table.insert(S.hidden, h)
					end
					removed += 1
				end
			end
			gy += step
		end
		gx += step
	end
	if hits > 0 or S.stateClock < 1.0 then
		dbg(string.format("clear_gang probes=%d found=%d removed=%d came_back=%d hidden_total=%d", probes, hits, removed, backAgain, #S.hidden))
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
local wl = { i = 1, n = 0 } -- world-loot sweep cursor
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

local function world_loot_tick()
	local m = CFG.MOTEL
	local z = base_z()
	local ours = taken_props()
	local last = math.min(wl.i + 10, #WORLD_LOOT_MODELS)
	for i = wl.i, last do
		local mdl = WORLD_LOOT_MODELS[i]
		for _, mission in { false, true } do
			for _ = 1, 6 do
				local ok, h = N("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h", m.x, m.y, z + 6.0, 70.0, mdl, 0, mission)
				if not ok or not valid(h) or ours[h] then
					break
				end
				delete_object(h)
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
	wl.i = last + 1
	if wl.i > #WORLD_LOOT_MODELS then
		S.sweepDone = true
		dbg(string.format("world loot removed: %d", wl.n))
	end
end

-- Every GTA VI vehicle model (Kerosene list): GET_CLOSEST_VEHICLE only answers for a given model.
local ALL_VEHICLE_MODELS = {
	"0x9132B1FA6B156C7C", -- vise-validate: model-hash emerus
	"0x53A3F4AE497E0C3B", -- vise-validate: model-hash furia
	"0xC5DFEB180225A12A", -- vise-validate: model-hash tempesta
	"0x98616824B640027A", -- vise-validate: model-hash thrax
	"0xB6D4DCD1E5ACCBE0", -- vise-validate: model-hash vitello
	"0xE2DB600C92AC9F01", -- vise-validate: model-hash zorrusso
	"0x96F79E5E3405B7E9", -- vise-validate: model-hash coquette4
	"0x4892BE1F9E76DE37", -- vise-validate: model-hash banshee
	"0xAB50F48174204E80", -- vise-validate: model-hash carbonizzare
	"0xF061C09618DF81F2", -- vise-validate: model-hash comet7
	"0xD13C87879EDBAE35", -- vise-validate: model-hash cometretro
	"0xEAAF21F38026627D", -- vise-validate: model-hash coquette
	"0xD3A19CECE719C563", -- vise-validate: model-hash elegy
	"0x45F41128D3E3CCE2", -- vise-validate: model-hash growler
	"0xFC18EF4CCE88602D", -- vise-validate: model-hash italirsx
	"0x910B1F8191B0BE04", -- vise-validate: model-hash jugular
	"0xE37CF089BDAFE9F0", -- vise-validate: model-hash neon
	"0xA7F6AF9F0637077C", -- vise-validate: model-hash cheetah2
	"0xD71B36A1BD18A62C", -- vise-validate: model-hash coquette2
	"0xE0E74980BEB45423", -- vise-validate: model-hash devanity
	"0x263BED25BE0A4AFA", -- vise-validate: model-hash impaler6
	"0x541613F9417C82BA", -- vise-validate: model-hash infernus2
	"0xEBFC100021CE01E2", -- vise-validate: model-hash lasso
	"0x7BC49229355A3150", -- vise-validate: model-hash mambagt
	"0x3FF96578A9E94CCE", -- vise-validate: model-hash manana
	"0xB0BE6E84D970FC62", -- vise-validate: model-hash parkland
	"0x4956E53AFB9AE09A", -- vise-validate: model-hash sentinelclassic2
	"0xE5735C4129014981", -- vise-validate: model-hash stanier55
	"0x4491DD0C59FF2889", -- vise-validate: model-hash sungrazer
	"0x78BDE0055076A5DE", -- vise-validate: model-hash woodland
	"0x4D7D198C1208432D", -- vise-validate: model-hash wymankitcar
	"0x5E9E7A5F19DC7A1A", -- vise-validate: model-hash buccaneer
	"0x6B51DDE796318472", -- vise-validate: model-hash chino
	"0xA6476A758597B199", -- vise-validate: model-hash deviant
	"0x01A1AE9AB2380F78", -- vise-validate: model-hash dominator
	"0x72D7BF7ED381CA0C", -- vise-validate: model-hash dominator9
	"0x5C47104599AA0B25", -- vise-validate: model-hash dominatorclassic
	"0x1E4C5B339626C217", -- vise-validate: model-hash gauntlet4
	"0x89A0FB6C8537830E", -- vise-validate: model-hash gauntlet5
	"0x7D409A35DAD5745B", -- vise-validate: model-hash phoenix
	"0xFD7543F31248CA3A", -- vise-validate: model-hash ruiner
	"0x48AE8B3AD2BCF538", -- vise-validate: model-hash stallion
	"0x72439F02BA1A9AC3", -- vise-validate: model-hash transgressor
	"0x3D45E1E69EC09232", -- vise-validate: model-hash tulip
	"0x606B327520962239", -- vise-validate: model-hash tulip2
	"0x4D2A4F546914F0A4", -- vise-validate: model-hash vamos
	"0x81C17FD1616D25F4", -- vise-validate: model-hash akane
	"0xDA58F0E6EFC40711", -- vise-validate: model-hash animus
	"0x6CA96923A869BA29", -- vise-validate: model-hash arcturus
	"0x3E06C57806FDECD2", -- vise-validate: model-hash asterope2
	"0x2C2AED8CDC208C27", -- vise-validate: model-hash blista2
	"0xF2AE22B4FF884488", -- vise-validate: model-hash bogan
	"0x4A107770FE63D53A", -- vise-validate: model-hash buffalo
	"0x006FB8715D528CAE", -- vise-validate: model-hash buffalo6
	"0x08B52B6B0C6D8F2C", -- vise-validate: model-hash chavosxs
	"0x321B763D05866BAD", -- vise-validate: model-hash cypher
	"0xC9B18CF6B7CCF553", -- vise-validate: model-hash dominator7
	"0x23C17EE8ED35894A", -- vise-validate: model-hash drafter
	"0x8DB3B5E206EACA67", -- vise-validate: model-hash emperor
	"0x096412BE222F408B", -- vise-validate: model-hash feroci
	"0xD8AD81C94214C243", -- vise-validate: model-hash fr36
	"0x4C4015FEB328AF2C", -- vise-validate: model-hash futo
	"0x1A57DBC37E9F7092", -- vise-validate: model-hash greta
	"0xD9B8ECE077B55D68", -- vise-validate: model-hash grouse
	"0xD15B07BA93B816BD", -- vise-validate: model-hash hermes
	"0x2F81C06CC0A606B0", -- vise-validate: model-hash hustler
	"0xA8F68CE7E46E0D83", -- vise-validate: model-hash impaler5
	"0xF859BABFBA9680C7", -- vise-validate: model-hash intruder
	"0xDFEDAFE6AF0544CA", -- vise-validate: model-hash jubilee
	"0xE72C86983FEF4C16", -- vise-validate: model-hash lowline
	"0xD955DFF62D34D472", -- vise-validate: model-hash meritlx
	"0xD97CB42A0C5CC67D", -- vise-validate: model-hash paragon
	"0xF213540D1A44A7F7", -- vise-validate: model-hash penumbra
	"0xAB82B7E169E2278E", -- vise-validate: model-hash penumbraff
	"0x3907B800D6180FB1", -- vise-validate: model-hash pmp700
	"0x334A71C4C0F2E29E", -- vise-validate: model-hash primo
	"0xF2126B1FE8E6E83C", -- vise-validate: model-hash raiden
	"0x503D4B6178ED53FF", -- vise-validate: model-hash schafter3
	"0xFC18BB001EEEAB2F", -- vise-validate: model-hash schafters
	"0x2334AD44ED971FF4", -- vise-validate: model-hash schutzen
	"0xC5101D817A676095", -- vise-validate: model-hash slamvan
	"0x72373068D9E0599E", -- vise-validate: model-hash stanier
	"0xBF0A70C52349C98F", -- vise-validate: model-hash stanierg2
	"0x370BE17E0B6B7ED5", -- vise-validate: model-hash sugoi
	"0x17E47FD641C94862", -- vise-validate: model-hash sultan
	"0x973E6181F0D879DD", -- vise-validate: model-hash tailgater2
	"0xCAD62DB35E82D608", -- vise-validate: model-hash vectre
	"0x30034415462A23E1", -- vise-validate: model-hash vigero3
	"0xFD47A5EC186F2E11", -- vise-validate: model-hash vstr
	"0xB30F87FE30CA5AC0", -- vise-validate: model-hash willard
	"0xE35F4C932B2E9C3F", -- vise-validate: model-hash windsor2
	"0x460AE9E4BC7992D1", -- vise-validate: model-hash zion2
	"0x96CED66C211414ED", -- vise-validate: model-hash aleutian
	"0xF6A2671DB763F034", -- vise-validate: model-hash allander
	"0x233129AD7F008CCF", -- vise-validate: model-hash astron
	"0xAC66DA55BED1EB5F", -- vise-validate: model-hash baller2
	"0x40992EE4E6B8203D", -- vise-validate: model-hash baller8
	"0x81BDC927EE9C8D03", -- vise-validate: model-hash bison
	"0x090032E09079F6FE", -- vise-validate: model-hash bison1800
	"0x8F3AF4A6D6096AE5", -- vise-validate: model-hash bison3800
	"0x9F29DF31FB88898F", -- vise-validate: model-hash bison900
	"0x5003005B5D442414", -- vise-validate: model-hash bobcatxl
	"0x72FF33CB56CBAFCB", -- vise-validate: model-hash caracara4x4
	"0xE10EC77986103679", -- vise-validate: model-hash cavalcade3
	"0xDEAC79748CD8CB2C", -- vise-validate: model-hash contender
	"0xAEBBE86DFF3FAC68", -- vise-validate: model-hash crawler
	"0xB9B9435DF4F32CE5", -- vise-validate: model-hash declasse500
	"0x109C27150483CB0F", -- vise-validate: model-hash dorado
	"0x2E0B7176D1978A5C", -- vise-validate: model-hash dubsta
	"0x65A46D35B8A9CFAD", -- vise-validate: model-hash ganado
	"0x1226EFAFEE3CCE80", -- vise-validate: model-hash granger
	"0xEAA63C6E490A96D5", -- vise-validate: model-hash granger3600lx
	"0x879E06ECBD2569E2", -- vise-validate: model-hash gresleyxt
	"0xFDF0D712CD97F52C", -- vise-validate: model-hash hellion
	"0x42DC813EB4C33611", -- vise-validate: model-hash kamacho
	"0x0969E976D376E60B", -- vise-validate: model-hash landstalker2
	"0xAB8A9425D879B1C4", -- vise-validate: model-hash montagne
	"0xF8725D4D916C3935", -- vise-validate: model-hash montagnepu
	"0xA50F1E0137DD851F", -- vise-validate: model-hash montagnexl
	"0x0BF60E4074345147", -- vise-validate: model-hash picador
	"0xFDC2384703533C75", -- vise-validate: model-hash rancher
	"0xE6D023B848F1A02C", -- vise-validate: model-hash rebel
	"0x98DF87F7F6F8963D", -- vise-validate: model-hash reblagts
	"0x2C53994D504CB073", -- vise-validate: model-hash reclaimer
	"0x272CFEA2B47C0A26", -- vise-validate: model-hash reclaimerclassic
	"0x1798B68C10F9C5D6", -- vise-validate: model-hash riata
	"0xFD9FB6022CD2E727", -- vise-validate: model-hash riataclassic
	"0x5414B212485DF7C9", -- vise-validate: model-hash sandking_4dr
	"0x0BC314DB3E5FF14F", -- vise-validate: model-hash sandkingxt
	"0xA01897A6CC17886A", -- vise-validate: model-hash toros
	"0xB74B3DC9EF39491E", -- vise-validate: model-hash walton
	"0x4BAA0F622BBAB2AD", -- vise-validate: model-hash xls
	"0x3A3B70BC9FAEDEE9", -- vise-validate: model-hash yosemite
	"0x896C98E9E590C2EB", -- vise-validate: model-hash yosemite1500
	"0xAE4C6DB4025AB2FE", -- vise-validate: model-hash bandito
	"0xE1548070616D0EAA", -- vise-validate: model-hash bfinjection4
	"0x6034E585C058FD02", -- vise-validate: model-hash bison4
	"0xFDA9BEA1D416F987", -- vise-validate: model-hash blast
	"0xF72D33977C9E3BBB", -- vise-validate: model-hash blazer4
	"0x10B562DEC1E138AA", -- vise-validate: model-hash dominatorbuggy
	"0x218ED6596DF2B209", -- vise-validate: model-hash marshall
	"0xBFB1B6CF400D352A", -- vise-validate: model-hash mesa
	"0x047F7E807B407545", -- vise-validate: model-hash outlaw
	"0x1064EA864C37F874", -- vise-validate: model-hash swamp
	"0x4B82320CC5293143", -- vise-validate: model-hash verus
	"0x37BBC46694970469", -- vise-validate: model-hash wastelander
	"0x303FCE14BF767611", -- vise-validate: model-hash alvinov1
	"0x64C00B97DCD65192", -- vise-validate: model-hash aphid
	"0x94A0AD092C470C9D", -- vise-validate: model-hash avarus
	"0x70D54E4D43616BCB", -- vise-validate: model-hash bmx
	"0x736D06980A834213", -- vise-validate: model-hash carbonrs
	"0x0664E3ECEF2012C2", -- vise-validate: model-hash cliffhanger
	"0xC90B5928E300DA7F", -- vise-validate: model-hash cruiser
	"0x475005FA83394E3E", -- vise-validate: model-hash crusher
	"0xBBE573F0B7DA49A8", -- vise-validate: model-hash double
	"0x8EA8FC103C513F9A", -- vise-validate: model-hash eboost
	"0xC63881012176A9D4", -- vise-validate: model-hash enduro
	"0x80E3E11FE143AFD4", -- vise-validate: model-hash erode
	"0x87B6C9B709DD0B2F", -- vise-validate: model-hash esskey
	"0xC7F646CD87F9A2F4", -- vise-validate: model-hash fcr
	"0x3E6C5CF47EB6609D", -- vise-validate: model-hash lectro
	"0x51FE21298AB08763", -- vise-validate: model-hash lombike
	"0x502184DCCEADEC47", -- vise-validate: model-hash manchez
	"0x3CBD42C50F146E14", -- vise-validate: model-hash mobilityscooter
	"0xA31EFFE428B7274C", -- vise-validate: model-hash nightblade2
	"0xA4E829B7E368EF47", -- vise-validate: model-hash nimbe
	"0x036FE6FD0A3959A0", -- vise-validate: model-hash pulsebike
	"0x5CC62112F58B4E42", -- vise-validate: model-hash ragno
	"0x10D323D555AC74DB", -- vise-validate: model-hash sanchez
	"0xB8A9409BD69C586C", -- vise-validate: model-hash scorcher
	"0x074C429DDE950BC5", -- vise-validate: model-hash sfb1000
	"0x9E726DFFC8D22DEC", -- vise-validate: model-hash sovereign107
	"0xC6886898E7AAE4AF", -- vise-validate: model-hash tribike
	"0x7F6580222551992E", -- vise-validate: model-hash wheelchair
	"0xABC6A0AF403D7B74", -- vise-validate: model-hash zombieb
	"0x3B0670BEA7102573", -- vise-validate: model-hash ambulance
	"0x4987C27AFC041E6D", -- vise-validate: model-hash ambulance2
	"0x3E44C05A19E2EBBD", -- vise-validate: model-hash apc
	"0x813B4B530E463889", -- vise-validate: model-hash brigade
	"0x27169B29EB40B641", -- vise-validate: model-hash cargobob
	"0x12AD0BECCB5DE87C", -- vise-validate: model-hash coastguard
	"0x785D0AEFE4DFABBB", -- vise-validate: model-hash crake
	"0x9F174535F0776A5B", -- vise-validate: model-hash firetruk2
	"0x6C0088BE0B1440A1", -- vise-validate: model-hash lazer
	"0x4F973E5E23201EB3", -- vise-validate: model-hash patriot3
	"0x58FC7079F9A30ABA", -- vise-validate: model-hash polmav
	"0x833F7939ECB6A4E3", -- vise-validate: model-hash rhino
	"0x4F0A932DE35A0E73", -- vise-validate: model-hash ridgway
	"0x0BB9FDEFC4BDE3DB", -- vise-validate: model-hash riot
	"0xBD6121AD56729DC4", -- vise-validate: model-hash stockade
	"0x8BE72B3190F3264E", -- vise-validate: model-hash valkyrie
	"0x964E35F77D2E6F77", -- vise-validate: model-hash buzzard
	"0x7261F9EAA39B720E", -- vise-validate: model-hash maverick
	"0xA71A14DE62ABC578", -- vise-validate: model-hash seasparrow
	"0x1B71D2901009EB57", -- vise-validate: model-hash supervolito
	"0x82DB2B6C2C21A79A", -- vise-validate: model-hash swift
	"0xD1AC77F0E14DBC67", -- vise-validate: model-hash volatus
	"0xA10BB1F7EDA7D841", -- vise-validate: model-hash 216cstreamer
	"0xAFBE251620DAF34D", -- vise-validate: model-hash dodo
	"0xA44599A225B944EE", -- vise-validate: model-hash duster
	"0x01707A893E970344", -- vise-validate: model-hash duster2
	"0xA63BAA8E11CBBCFF", -- vise-validate: model-hash dzy200
	"0x82626DC593D0A997", -- vise-validate: model-hash dzy80
	"0x719E595BD68E4625", -- vise-validate: model-hash jet
	"0xC4B9356855245200", -- vise-validate: model-hash jet2
	"0xF9C61F0E90752BED", -- vise-validate: model-hash mallard
	"0x67A1CBFE0ADDFD54", -- vise-validate: model-hash mammatus
	"0xE083106878133705", -- vise-validate: model-hash nimbus
	"0xA12D0ADFB58E0BC1", -- vise-validate: model-hash shamal
	"0x10880FEC5B245C35", -- vise-validate: model-hash airgator
	"0x56A1339AB42CC155", -- vise-validate: model-hash azure
	"0x0AF5430C4343839E", -- vise-validate: model-hash blade500
	"0xC82C4ABAAC7897A2", -- vise-validate: model-hash bombora
	"0x7929BE798B1D0469", -- vise-validate: model-hash calder
	"0xE8C66FF6F335D9C2", -- vise-validate: model-hash clarion
	"0xEB823EA1DAEE0460", -- vise-validate: model-hash cretacean
	"0x253F459366E7DC59", -- vise-validate: model-hash dibnah
	"0xCA0D7CD291657C2A", -- vise-validate: model-hash dinghy
	"0xC5BD523449A93C6F", -- vise-validate: model-hash flatdeck
	"0x14B868D41CBF2B96", -- vise-validate: model-hash fortune
	"0x743D62FABE07D567", -- vise-validate: model-hash hemming
	"0x3B2B126772B99471", -- vise-validate: model-hash inflatableflamingo
	"0xB65A13C589DAA389", -- vise-validate: model-hash inflatabletowring
	"0x590417B30B283C70", -- vise-validate: model-hash kayak
	"0x4788466D317AC90C", -- vise-validate: model-hash lurepredator
	"0xBACEFD457E065833", -- vise-validate: model-hash marquis
	"0x32C29D59D28ACF7A", -- vise-validate: model-hash nepa
	"0x786497C08FD081F8", -- vise-validate: model-hash pontoon
	"0x9B5FFA9D722EF2D7", -- vise-validate: model-hash rhode
	"0x00408EADCA42BEF4", -- vise-validate: model-hash seacab
	"0x1D607A69053F1E1D", -- vise-validate: model-hash seaenchantress
	"0x22E9AE3CD4DC5EFF", -- vise-validate: model-hash seashark
	"0x5C11A6E01395A464", -- vise-validate: model-hash sedna
	"0x59428F74A4FF74E6", -- vise-validate: model-hash shasa
	"0xAF87F68524660D3C", -- vise-validate: model-hash skivvy
	"0xEED924E131E0F119", -- vise-validate: model-hash speeder700gt
	"0x1894B0C683E7E218", -- vise-validate: model-hash squalo
	"0xFA7E8F53297907DC", -- vise-validate: model-hash tao
	"0x132AA45AE110FEDB", -- vise-validate: model-hash torlan
	"0x13BE53D008CE965F", -- vise-validate: model-hash yakuruna
	"0xF5CCDB992CA0BFD0", -- vise-validate: model-hash airtug
	"0x36A5593334CF0B3A", -- vise-validate: model-hash baletrailer
	"0xB1AABBE379E6C06B", -- vise-validate: model-hash benson
	"0xDDEF8843112B2F92", -- vise-validate: model-hash biff
	"0xDB4399E43A1C19DE", -- vise-validate: model-hash bulldozer
	"0x7859CDC26928CE2D", -- vise-validate: model-hash caddy
	"0xB961DE72C18EDF77", -- vise-validate: model-hash caddy2
	"0xF93024C990FA5BEE", -- vise-validate: model-hash crane
	"0xC5D7B9CD1CA9D5DE", -- vise-validate: model-hash digger
	"0x14A504B2366C4081", -- vise-validate: model-hash dump
	"0x1E24E10BAA8F013A", -- vise-validate: model-hash forklift
	"0xEF09B242B682B9A9", -- vise-validate: model-hash furrowtc2350
	"0xB59FFDA014CF5C1A", -- vise-validate: model-hash golfcarthotrod
	"0xE629C6719A92536F", -- vise-validate: model-hash graintrailer
	"0xA3BA78A119B73731", -- vise-validate: model-hash guardiantx2
	"0xA2D98D0BFF75BABB", -- vise-validate: model-hash hauler
	"0x585D8E38D55ED8B4", -- vise-validate: model-hash iota
	"0x449A8943A9DA8B26", -- vise-validate: model-hash mb210
	"0xF3482F1C2BBA4F6F", -- vise-validate: model-hash muckspreader
	"0x2E5F37F8732E594F", -- vise-validate: model-hash mule
	"0xD9DFB2A33DCC6CD0", -- vise-validate: model-hash packer
	"0xEFA16C1FC306C197", -- vise-validate: model-hash phantom3
	"0x61E7A0A5901B7F5C", -- vise-validate: model-hash ripley
	"0xA8E5B3B75595F855", -- vise-validate: model-hash rubble
	"0x87B4C6DC5B0F23AE", -- vise-validate: model-hash sprayer
	"0x93081C85322F5E40", -- vise-validate: model-hash spreader
	"0xE335F1738A073FEB", -- vise-validate: model-hash telehandler
	"0x81641535832FBD74", -- vise-validate: model-hash tiptruck
	"0x3F0D910B190DB6FC", -- vise-validate: model-hash towtruck
	"0x384976E3228FB145", -- vise-validate: model-hash tractor2
	"0xEEBAE6AD3830E800", -- vise-validate: model-hash airbus
	"0xEFBDE46D13A6E565", -- vise-validate: model-hash boxville
	"0x6D2E53BDC0867BE1", -- vise-validate: model-hash burrito
	"0x684A6B97B6B0AC27", -- vise-validate: model-hash bus2
	"0x04183F18C5BB63B7", -- vise-validate: model-hash bus2_dmg
	"0x8B94586263CA99C1", -- vise-validate: model-hash bus2_frag
	"0x49BCB0CD2D5CEE43", -- vise-validate: model-hash coach
	"0x21D5061307A28EDC", -- vise-validate: model-hash journey
	"0xAFB9906D03F76A66", -- vise-validate: model-hash minivan
	"0x071F190F26C024CC", -- vise-validate: model-hash moocher
	"0x8FDCF2BD589C7CA0", -- vise-validate: model-hash rentalbus
	"0xF1F7FF01F23FE089", -- vise-validate: model-hash rumpo
	"0x72B512241F9BB986", -- vise-validate: model-hash shifter
	"0xC38702A78B32861B", -- vise-validate: model-hash shuttle
	"0xFBE64412FD712CE6", -- vise-validate: model-hash speedo
	"0xCECE28CC3ED61D3E", -- vise-validate: model-hash spritz
	"0x17CBD2686317A450", -- vise-validate: model-hash taco
	"0x2559BA9E0E35B891", -- vise-validate: model-hash trotter
	"0xBCAF15C845737BDD", -- vise-validate: model-hash vivanite
	"0x2D3AD15FD56BCBC0", -- vise-validate: model-hash voyager
	"0x9694FFEC76339500", -- vise-validate: model-hash youga2
	"0x96E180FBD7265F71", -- vise-validate: model-hash yougaxl
	"0x36D5B35F2DB4DECF", -- vise-validate: model-hash airmule
	"0x9C1EF98E53D915CF", -- vise-validate: model-hash freight
	"0x9D6CE81487AAFE39", -- vise-validate: model-hash freightcar
	"0x64784D26585B4C19", -- vise-validate: model-hash freightgrain
	"0x1D8B67FC5923E749", -- vise-validate: model-hash freighttrailer
	"0xFC6D3606FCE5C4B4", -- vise-validate: model-hash metromule
	"0x0D9CA116D9C1B64A", -- vise-validate: model-hash metrotrain2
	"0x2E6077A8514A5F6C", -- vise-validate: model-hash quadtrailer
	"0xDDED95FD84DEC483", -- vise-validate: model-hash tankercar
	"0x812159B63354BDF5", -- vise-validate: model-hash traileradvert
	"0x95419D130DB9CFC8", -- vise-validate: model-hash trailerbaggage1
	"0x5206C866C9A12887", -- vise-validate: model-hash trailerbaggage2
	"0xC6046E50D9AAB079", -- vise-validate: model-hash trailerboats1
	"0xB237161F01B3A9AD", -- vise-validate: model-hash trailerboats2
	"0x3D4C96A3B2BD14FE", -- vise-validate: model-hash trailerboats3
	"0x5E5E5958D4AD69D2", -- vise-validate: model-hash trailerboats4
	"0xE9C20F736C4ECA84", -- vise-validate: model-hash trailerboats5
	"0x8AB3B730A31FA764", -- vise-validate: model-hash trailerbox
	"0x1AE7FB9402B19C09", -- vise-validate: model-hash trailercar
	"0xC7D11853C8F8DDBD", -- vise-validate: model-hash trailerfood
	"0x4B07DB8965F39AB4", -- vise-validate: model-hash trailerfuel
	"0x482842F930E9CB85", -- vise-validate: model-hash trailergenerator
	"0x524EE43F28963650", -- vise-validate: model-hash trailergooseneck
	"0xDB8CB92A4CBA3353", -- vise-validate: model-hash trailerjetfuel
	"0x590D9A862B150F3B", -- vise-validate: model-hash trailerlivestock
	"0xDDAEB6DEB3F0CBDA", -- vise-validate: model-hash trailermotorbike
	"0xFE29572E616C25AD", -- vise-validate: model-hash trailers
	"0x7D26ACDBD3BCB481", -- vise-validate: model-hash trailersmall
	"0xFD51227D82ADB62F", -- vise-validate: model-hash trailersmoker
	"0x8FFF5E427EB5B1CE", -- vise-validate: model-hash trailertip
	"0x8970C692A0DAE75C", -- vise-validate: model-hash traileruld1
	"0x15A062E3FD993486", -- vise-validate: model-hash traileruld2
	"0x7B4E1D9F1CB85552", -- vise-validate: model-hash trailerwyman
	"0xB93E52D4DD9036FF", -- vise-validate: model-hash train
	"0x2B33B0680B745963", -- vise-validate: model-hash traincar2
}
local VSWEEP_FLAGS = { 0x2, 0x1002, 0x7000, 0x0, 0x42, 0x40 } -- cars/bikes/boats, helicopters, planes, others

local function vehicle_sweep_tick()
	if S.sweepDone then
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
				local ok, v = N("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", m.x, m.y, z + 6.0, CFG.CLEAR_RADIUS, mdl, flag)
				if not ok or not valid(v) or claimed[v] or v == mine then
					break
				end
				dbg("sweep vehicle " .. mdl)
				delete_entity(v)
				if valid(v) then
					-- Owned by a game script: park it hidden under the map (restored on stop).
					local vx, vy, vz = coords(v)
					if vx ~= nil then
						pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", v, vx, vy, vz - 60.0, false, false, false, 0.0)
					end
					pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", v, true)
					pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", v, false)
					table.insert(S.hidden, v)
					claimed[v] = true
					vsweep.hid += 1
				else
					vsweep.removed += 1
				end
			end
		end
	end
	vsweep.i = last + 1
	if vsweep.i > #ALL_VEHICLE_MODELS + #extraModels then
		dbg(string.format("vehicle sweep done: models=%d deleted=%d hidden=%d", #ALL_VEHICLE_MODELS + #extraModels, vsweep.removed, vsweep.hid))
	end
end

-- Escape vehicles cannot be damaged while nobody sits in them.
local function vehicle_empty(v: string): boolean
	for _, b in S.bots do
		local h = b.handle
		if h ~= nil and not b.dead and valid(h) then
			local ok, u = N("PED::GET_VEHICLE_PED_IS_USING", "h,b->h", h, false)
			if ok and u == v then
				return false
			end
		end
	end
	return true
end

local function protect_empty_vehicles()
	for _, v in { S.raiderCar, S.heli } do
		if v ~= nil and valid(v) then
			local want = vehicle_empty(v)
			if S.vehProtect[v] ~= want then
				S.vehProtect[v] = want
				pcall(N, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", v, want)
			end
		end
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
	pcall(N, "WEAPON::_GIVE_WEAPON_COLLECTION_TO_PED", "h,u32,u32->", h, LOADOUT_POLICE, REASON_LOADOUT)
	-- VISE-created peds can arrive hidden (npc_director/contractor restore this too).
	pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
	pcall(N, "ENTITY::SET_ENTITY_ALPHA", "h,i32,b->", h, 255, false)
	-- No friendly fire: teammates (and the player, when on this team) cannot hurt this bot.
	pcall(N, "ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP", "h,b,u32->", h, false, group_of(role))
	for _, pb in S.bots do
		if pb.isPlayer and bot_role(pb) == role and S.origGroup ~= 0 then
			pcall(N, "ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP", "h,b,u32->", h, false, S.origGroup)
		end
	end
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
		if b.handle == nil and not b.dead and not b.isPlayer and not is_pending(b) then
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
					local car = get_vehicle(key, MODEL_POLICE_CAR, px, py, pz, ph)
					if car ~= nil then
						S.policeCars[k] = car
						S.carState[k] = { started = false, fallback = false, checkT = 0.0, checkD = 0.0, arrived = false, born = S.clock }
					else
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
			end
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

-- Raiders' getaway car, parked at the "car" mark (one per round).
local MODEL_RAIDER_CAR = "0xE10EC77986103679" -- vise-validate: model-hash cavalcade3 (Kerosene vehicles list)
local function update_raider_car()
	if S.raiderCarSpawned or #marks.car == 0 then
		return
	end
	local c = marks.car[1]
	local car = get_vehicle("rcar", MODEL_RAIDER_CAR, c.x, c.y, c.z, c.h or 0.0)
	if car ~= nil then
		S.raiderCar = car
		S.raiderCarSpawned = true
	elseif vehicle_failed("rcar") then
		S.raiderCarSpawned = true
	end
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
		if h ~= nil and valid(h) and not b.dead and not b.escaped and not b.isPlayer then
			local x, y = coords(h)
			if x ~= nil then
				local d = dist2d(x, y, m.x, m.y)
				if role == "guard" then
					if not bldg_ready() and d > CFG.BASE_RADIUS then
						move_bot_to(b, m.x, m.y, 5.0, dt)
					else
						engage(b, h, role) -- the building lock (status_tick) keeps them inside
					end
				elseif role == "raider" then
					if living_role("guard") > 0 then
						local tx, ty = raid_target()
						if not engage(b, h, role) and dist2d(x, y, tx, ty) > 4.0 then
							move_bot_to(b, tx, ty, 4.0, dt)
						end
					elseif b.bags >= CFG.BAGS_PER_RAIDER or S.pot < CFG.BAG_VALUE then
						local hx, hy = S.heliPos.x, S.heliPos.y
						if S.heli ~= nil and valid(S.heli) then
							local ex, ey = coords(S.heli)
							if ex ~= nil then
								hx, hy = ex, ey
							end
						end
						move_bot_to(b, hx, hy, 7.5, dt)
						if S.heli ~= nil and valid(S.heli) and dist2d(x, y, hx, hy) <= 8.0 then
							b.escaped = true
							S.roundBanked[S.raiderTeam] += b.bags * CFG.BAG_VALUE
						end
					else
						local spot = nearest_loot_spot(x, y)
						if spot == nil then
							continue
						end
						move_bot_to(b, spot.x, spot.y, 6.0, dt)
						if dist2d(x, y, spot.x, spot.y) <= 2.5 then
							if #marks.loot > 0 then -- bots can't climb stairs: lift them to the loot's floor
								pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, spot.x, spot.y, spot.z, false, false, false, 0.0)
							end
							b.bagProgress += dt / CFG.FILL_SECONDS
							if b.bagProgress >= 1.0 then
								b.bagProgress = 0.0
								if S.pot >= CFG.BAG_VALUE and spot.left > 0 then
									b.bags += 1
									spot.left -= 1
									take_loot_prop(spot)
									S.pot -= CFG.BAG_VALUE
								end
							end
						end
					end
				elseif role == "police" and b.entered then -- out of the car
					if not engage(b, h, role) and d > 40.0 then
						move_bot_to(b, m.x, m.y, 8.0, dt)
					end
				end
			end
		end
	end
end

local DRIVE_STYLE = 786469 -- rushed: ignores lights, overtakes
local function tick_police_car(dt: number)
	if not S.dispatchStarted then
		return
	end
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
			pcall(N, "VEHICLE::SET_VEHICLE_SIREN", "h,b->", car, true)
			-- Spread the stop points so the three cars don't pile into each other.
			local ax, ay = circle_point(m.x, m.y, 8.0 * (k - 1), 120.0 * k)
			pcall(N, "TASK::TASK_VEHICLE_DRIVE_TO_COORD", "h,h,v3,f32,i32,u64,i32,f32,f32->",
				driver, car, ax, ay, base_z(), 30.0, 0, MODEL_POLICE_CAR, DRIVE_STYLE, 25.0, 0.0)
			pcall(N, "PED::SET_PED_KEEP_TASK", "h,b->", driver, true)
			dbg(string.format("police car %d driving to base (%d officers, %.0f m)", k, #crew, d))
		end
		-- Stuck for 8 s (task ignored or blocked)? Fall back to pulling the car along the ground.
		if st.started and not st.fallback and S.clock - st.checkT > 8.0 then
			if st.checkD - d < 10.0 then
				st.fallback = true
				dbg(string.format("police car %d not moving; pulling it to the base", k))
			end
			st.checkT = S.clock
			st.checkD = d
		end
		local stopAt = 60.0 + 12.0 * (k - 1)
		if d > stopAt then
			local lead = S.policeCars[1]
			local leadSt = S.carState[1]
			if st.fallback and k > 1 and lead ~= nil and valid(lead) and leadSt ~= nil and not leadSt.fallback then
				-- Stuck behind: keep it 15 m behind car 1 (which drives the roads) instead of
				-- dragging it straight through the hills.
				local lx, ly, lz = coords(lead)
				if lx ~= nil and dist2d(cx, cy, lx, ly) > 25.0 then
					local ld = math.max(dist2d(lx, ly, m.x, m.y), 1.0)
					local fx = lx + (lx - m.x) / ld * 15.0 * (k - 1)
					local fy = ly + (ly - m.y) / ld * 15.0 * (k - 1)
					pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", car, fx, fy, lz + 0.5, false, false, false, 0.0)
				end
			elseif st.fallback or driver == nil then
				local step = math.min(d - stopAt, 30.0 * dt)
				local nx = cx + (m.x - cx) / d * step
				local ny = cy + (m.y - cy) / d * step
				local nz = cz
				local gz, hit = WorldNav.resolve_ground_z(nx, ny, cz, cz)
				if hit then
					nz = gz + 0.8
				end
				pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", car, nx, ny, nz, false, false, false, 0.0)
			end
		else
			st.arrived = true
			S.policeInZone = true
			S.policeOut = true
			S.roundTag = string.format("POLICE CAR %d ON SCENE", k)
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
local BLIP_STEP = 1.0

-- Map markers for every bot: guards yellow, raiders white, police red. Coordinate blips
-- (the style other mods use successfully) re-placed every second so they follow the bot.
local function refresh_bot_blips()
	for _, b in S.bots do
		if b.blip ~= nil then
			remove_blip(b.blip)
			b.blip = nil
		end
		local h = b.handle
		if h ~= nil and not b.isPlayer and not b.dead and not b.escaped and valid(h) then
			local x, y, z = coords(h)
			if x ~= nil then
				local role = bot_role(b)
				local colour = if role == "police" then COL.RED elseif role == "guard" then COL.YELLOW else COL.WHITE
				b.blip = add_blip_at(x, y, z, colour, 0.6)
			end
		end
	end
	local vehs: { string } = {}
	for _, car in S.policeCars do
		table.insert(vehs, car)
	end
	if S.heli ~= nil then
		table.insert(vehs, S.heli)
	end
	if S.raiderCar ~= nil then
		table.insert(vehs, S.raiderCar)
	end
	for _, v in vehs do
		if valid(v) then
			local x, y, z = coords(v)
			if x ~= nil then
				local police = v ~= S.heli and v ~= S.raiderCar
				local id = add_blip_at(x, y, z, if police then COL.RED else COL.WHITE, 0.9)
				if id ~= nil then
					table.insert(S.vehBlips, id)
				end
			end
		end
	end
end

local function clear_vehicle_blips()
	for _, id in S.vehBlips do
		remove_blip(id)
	end
	S.vehBlips = {}
end

local STATUS_STEP = 0.2 -- seconds between death/hit/zone checks
local AI_STEP = 0.25 -- seconds between bot AI passes
local SPAWN_TIMEOUT = 60.0 -- max seconds to wait for all bots to spawn
local ROUND_END_DELAY = 6.0 -- seconds the result stays up before the next round

-- Deletes every helicopter of our model around the roof spot (also strays from older runs).
local function sweep_helis()
	local m = CFG.MOTEL
	local hx, hy, hz = m.x + CFG.HELI_OFFSET.x, m.y + CFG.HELI_OFFSET.y, base_z() + CFG.HELI_OFFSET.z
	local removed = 0
	for _, flag in V_FLAGS do
		for _ = 1, 4 do
			local ok, v = N("VEHICLE::GET_CLOSEST_VEHICLE", "v3,f32,u64,i32->h", hx, hy, hz, 40.0, MODEL_HELI, flag)
			if not ok or not valid(v) then
				break
			end
			delete_entity(v)
			if valid(v) then
				break
			end
			removed += 1
		end
	end
	if removed > 0 then
		dbg(string.format("sweep_helis removed=%d", removed))
	end
end

-- The game's own area clear: ambient peds, animals, vehicles, helis, planes around the base.
local function clear_area()
	local m = CFG.MOTEL
	local z = base_z()
	pcall(N, "MISC::CLEAR_AREA", "v3,f32,u64->", m.x, m.y, z, CFG.CLEAR_RADIUS, "0x0000000000000000")
	pcall(N, "MISC::CLEAR_AREA_OF_PEDS", "v3,f32,b,b,b->", m.x, m.y, z, CFG.CLEAR_RADIUS, false, false, false)
	dbg(string.format("clear_area %.0f m", CFG.CLEAR_RADIUS))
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

local function clear_round_entities()
	pending = {}
	vslots = {}
	walks = {}
	local mine = player_vehicle()
	local function del_vehicle(v: string?)
		if v ~= nil and v ~= mine then -- deleting the car you sit in crashes the game
			delete_entity(v)
		end
	end
	for _, b in S.bots do
		if not b.isPlayer then
			delete_entity(b.handle)
		end
		delete_entity(b.veh)
		b.handle = nil
		b.veh = nil
		b.bags = 0
		b.bagProgress = 0.0
		b.escaped = false
		b.dead = false
		b.health = -1
		b.entered = false
		b.blip = nil
		b.target = nil
		b.last = nil
	end
	S.vehBlips = {}
	for _, car in S.policeCars do
		del_vehicle(car)
	end
	del_vehicle(S.heli)
	del_vehicle(S.raiderCar)
	S.policeCars = {}
	S.carState = {}
	S.raiderCar = nil
	S.vehProtect = {}
	S.heli = nil
	sweep_helis()
	clear_blips()
	propJobs = {}
	for _, sp in S.lootSpots do
		for _, h in sp.props do
			delete_object(h)
		end
		sp.props = {}
	end
end

local function reset_round_state()
	S.pot = CFG.POT
	S.t_round = 0.0
	S.firstHit = false
	S.policeTimer = -1.0
	S.policeArrived = false
	S.dispatchStarted = false
	S.heliSpawned = false
	S.raiderCarSpawned = false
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
	-- Belt and braces in case the player's group cannot be changed: tie the player's own
	-- group to the teams too (friend of own team, enemy of the others), and no friendly fire.
	if S.origGroup ~= 0 then
		for _, other in { "guard", "raider", "police" } do
			local rel = if other == role then REL_COMPANION else REL_HATE
			pcall(N, "PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", rel, S.origGroup, group_of(other))
			pcall(N, "PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", rel, group_of(other), S.origGroup)
		end
	end
	for _, grp in { S.relG, S.relR, S.relP } do
		pcall(N, "ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP", "h,b,u32->", me, grp ~= group_of(role), grp)
	end
	if ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) then
		pcall(N, "TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", me, false, false)
	end
	if #marks[bot_role(b)] > 0 and not ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) then
		set_ped_pos(me, b.spawn.x, b.spawn.y, b.spawn.z) -- only move the player to a spot they marked
	end
end

local function start_round()
	clear_round_entities()
	reset_round_state()
	S.round += 1
	-- Guards & Raiders swap every round (A guards on odd rounds); Police never swap.
	if S.round % 2 == 1 then
		S.guardTeam, S.raiderTeam = "A", "B"
	else
		S.guardTeam, S.raiderTeam = "B", "A"
	end
	assign_round_spawns()
	for _, b in S.bots do
		if b.isPlayer then
			place_player(b)
		end
	end
	init_loot_spots()
	sweep_loot_props()
	queue_loot_props()
	for _, sp in S.lootSpots do
		add_blip_at(sp.x, sp.y, sp.z, COL.OBJECTIVE, 0.7) -- loot spots on the map
	end
	local m = CFG.MOTEL
	local z = base_z()
	S.state = "spawning"
	S.roundTag = string.format("ROUND %d/%d — Team %s guards, Team %s raids", S.round, CFG.ROUNDS, S.guardTeam, S.raiderTeam)
end

local function stop_match(restore: boolean)
	clear_round_entities()
	-- Give hidden world peds/vehicles back to the game only when the script unloads; a restart (6)
	-- keeps them hidden so they don't pop back into the base.
	for _, h in (if restore then S.hidden else {}) do
		if valid(h) then
			local x, y, z = coords(h)
			if x ~= nil then
				pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, x, y, z + 60.0, false, false, false, 0.0)
			end
			pcall(N, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, false)
			pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
		end
	end
	if restore then
		S.hidden = {}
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
	S.active = false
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
			dbg(string.format("start_match player=%.1f,%.1f,%.1f dist_to_motel=%.0f", px, py, pz, dist2d(px, py, m.x, m.y)))
		end
	end
	if me ~= nil then
		local x, y = coords(me)
		if x ~= nil and dist2d(x, y, m.x, m.y) > 1200.0 then
			S.roundTag = "Go to La Cascara Motel (-6866, 3958) first, then press 6"
			return
		end
	end
	if S.active then
		stop_match(false)
	end
	S.active = true
	S.banked = { A = 0, B = 0, P = 0 }
	S.round = 0
	S.winner = ""
	S.policeDist = CFG.POLICE_STANDOFF
	setup_relationships()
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
local function put_back(h: string, b: Bot, raider: boolean)
	local p = b.last
	local x, y, z
	if p ~= nil then
		x, y, z = p.x, p.y, p.z
	elseif raider then
		x, y = bldg_center()
		z = bldg_ground_z()
	else
		x, y, z = b.spawn.x, b.spawn.y, b.spawn.z
	end
	set_ped_pos(h, x, y, z)
end

-- Deaths, first real hit, dispatch timer, zone locks, street escape, round-end checks.
local function status_tick(dt: number)
	local m = CFG.MOTEL
	for _, b in S.bots do
		local h = b.handle
		if h ~= nil and not b.dead and not b.escaped then
			if not valid(h) or ask("ENTITY::IS_ENTITY_DEAD", "h->b", h) then
				b.dead = true
			else
				local ok, hp = N("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
				if ok and type(hp) == "number" then
					if b.health >= 0 and hp < b.health and not S.firstHit then
						S.firstHit = true
						S.policeTimer = 0.0
						S.roundTag = "FIRST HIT — police dispatch in 60 s"
					end
					b.health = hp
				end
				local x, y, z = coords(h)
				if x ~= nil then
					local d = dist2d(x, y, m.x, m.y)
					local role = bot_role(b)
					if role == "raider" then
						if b.isPlayer and b.bags < CFG.BAGS_PER_RAIDER and S.pot >= CFG.BAG_VALUE then
							local spot = nearest_loot_spot(x, y)
							if spot ~= nil and dist2d(x, y, spot.x, spot.y) <= 3.0 and math.abs(z - spot.z) <= 2.5 then
								b.bagProgress += dt / CFG.FILL_SECONDS
								if b.bagProgress >= 1.0 then
									b.bagProgress = 0.0
									b.bags += 1
									spot.left -= 1
									take_loot_prop(spot)
									S.pot -= CFG.BAG_VALUE
								end
							end
						end
						local inside = if bldg_ready() then in_building(x, y, z) else d <= CFG.BASE_RADIUS
						if S.guardsDead and b.isPlayer and S.heli ~= nil and valid(S.heli) and dist2d(x, y, S.heliPos.x, S.heliPos.y) <= 12.0 then
							b.escaped = true -- player reached the helicopter
							S.roundBanked[S.raiderTeam] += b.bags * CFG.BAG_VALUE
						elseif S.guardsDead and d > CFG.POLICE_ZONE then
							b.escaped = true -- street escape: crossed the 1 km line
							S.roundBanked[S.raiderTeam] += b.bags * CFG.BAG_VALUE
						elseif inside then
							b.entered = true
							S.raidersIn = true
							b.last = { x = x, y = y, z = z }
						elseif S.raiderLock and not S.guardsDead then
							-- Locked in (every raider got inside): no way out until all guards are dead.
							if bldg_ready() then
								put_back(h, b, true)
							elseif d > CFG.BASE_RADIUS + 2.0 then
								clamp_to_radius(h, x, y, z, CFG.BASE_RADIUS)
							end
						end
					elseif role == "guard" then
						if bldg_ready() then
							-- Guards: inside the building, any floor except ground floor and roof.
							if in_building(x, y, z) and guard_floor_ok(z) then
								b.last = { x = x, y = y, z = z }
							else
								put_back(h, b, false)
							end
						elseif d > CFG.BASE_RADIUS + 2.0 then
							clamp_to_radius(h, x, y, z, CFG.BASE_RADIUS)
						end
					elseif role == "police" and S.policeInZone and d > CFG.POLICE_ZONE then
						clamp_to_radius(h, x, y, z, CFG.POLICE_ZONE - 2.0)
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
		clear_vehicle_blips()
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
		vehicle_sweep_tick()
		if S.clearClock >= 0.7 or S.stateClock < 0.1 then
			S.clearClock = 0.0
			clear_gang()
			S.roundTag = "Clearing 100 m around the base..."
		end
		if S.stateClock < 2.5 or (not S.sweepDone and S.stateClock < 12.0) then
			return
		end
		spawn_tick(dt)
		update_heli()
		update_raider_car()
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
			S.roundTag = string.format("ROUND %d — GO", S.round)
		end
	elseif S.state == "active" then
		S.t_round += dt
		spawn_tick(dt)
		S.clearClock += dt
		if S.clearClock >= 4.0 then
			S.clearClock = 0.0
			clear_gang()
		end
		tick_police_car(dt)
		update_heli()
		update_raider_car()
		loot_props_tick()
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
				S.state = "match_end"
				S.winner = winner_label()
				S.roundTag = string.format(
					"MATCH OVER — %s  (A $%d | B $%d | Police $%d)  6 = new match",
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
	if not S.hudOn then
		return
	end
	local lines: { string } = {}
	if not S.active then
		lines = {
			"PROJECT THRAXA — 6 start | 7 end round | 8 hide HUD",
			string.format(
				"MARK: %s (raider %d | police %d | guard %d | heli %d | car %d | building corners %d | loot %d) — 9 save here | 0 next | - clear",
				MARK_ROLES[markRole],
				#marks.raider,
				#marks.police,
				#marks.guard,
				#marks.heli,
				#marks.car,
				#marks.building,
				#marks.loot
			),
			if bldg_ready() then "Building lock-in: ON" else "Building lock-in: OFF — mark 3+ building corners (walk around it in order)",
			S.roundTag,
		}
	else
		local police = if S.dispatchStarted
			then "POLICE: on the way"
			elseif S.firstHit then string.format("POLICE in %s", fmt_time(CFG.POLICE_DELAY - S.policeTimer))
			else "POLICE: waiting for first hit"
		lines = {
			string.format("PROJECT THRAXA  Round %d/%d  [%s]  %s", S.round, CFG.ROUNDS, S.state, fmt_time(S.t_round)),
			string.format(
				"Guards(%s) alive %d | Raiders(%s) alive %d | Police alive %d",
				S.guardTeam,
				S.cnt.g,
				S.raiderTeam,
				S.cnt.r,
				S.cnt.p
			),
			string.format(
				"Pot left $%d | Raiders carried $%d | %s",
				S.pot,
				S.roundBanked[S.raiderTeam],
				police
			),
			string.format("TOTAL  A $%d | B $%d | Police $%d", S.banked.A, S.banked.B, S.banked.P),
			if S.raiderLock then "RAIDERS LOCKED IN THE BUILDING" elseif S.guardsDead then "Building open — escape by heli or 1 km street" else "",
			S.roundTag,
		}
		for _, b in S.bots do
			if b.isPlayer then
				lines[#lines + 1] = string.format("YOU: %s | bags %d/%d (+%d%%)", bot_role(b), b.bags, CFG.BAGS_PER_RAIDER, math.floor(b.bagProgress * 100))
				if bot_role(b) == "raider" and b.handle ~= nil then
					local px, py, pz = coords(b.handle)
					local left = {}
					for _, sp in S.lootSpots do
						table.insert(left, tostring(sp.left))
					end
					local sp = if px ~= nil then nearest_loot_spot(px, py) else nil
					if sp ~= nil and px ~= nil then
						local floor = if sp.z - pz > 2.0 then " (upstairs)" elseif pz - sp.z > 2.0 then " (downstairs)" else ""
						lines[#lines + 1] = string.format("LOOT bags left per spot: %s | nearest %.0f m%s", table.concat(left, "/"), dist2d(px, py, sp.x, sp.y), floor)
					end
				end
			end
		end
	end
	for i, text in lines do
		vise.ui.draw_text(30, 120 + (i - 1) * 22, text, 255, 255, 255, 255)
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
		local myRole = ""
		for _, b in S.bots do
			if b.isPlayer then
				myRole = bot_role(b)
			end
		end
		for _, b in S.bots do
			local h = b.handle
			if not b.isPlayer and bot_role(b) == myRole and h ~= nil and valid(h)
				and ask("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", me, h, true, true) then
				pcall(N, "ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", me, myHp, string.rep("\0", 16), false, false)
				hp = myHp
				break
			end
		end
		pcall(N, "ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", me)
	end
	myHp = hp
end

local junkVeh: string? = nil
local firstTick = true
vise.on_tick(function(dt: number)
	S.clock += dt
	if S.active and (S.state == "active" or S.state == "spawning") then
		protect_player_from_team()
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
	if vise.input.just_pressed(57) then -- 9: save a spawn here
		mark_here()
	end
	if vise.input.just_pressed(48) then -- 0: next team to mark
		markRole = (markRole % #MARK_ROLES) + 1
		S.roundTag = "Marking spawns for: " .. MARK_ROLES[markRole]
	end
	if vise.input.just_pressed(189) then -- minus: clear this team's marks
		marks[MARK_ROLES[markRole]] = {}
		save_marks()
		S.roundTag = "Cleared " .. MARK_ROLES[markRole] .. " spawns"
	end
	if vise.input.just_pressed(187) then -- "=": remove the vehicle you're sitting in, every round from now on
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
			S.roundTag = "Sit in the vehicle you want removed, then press ="
		end
	end
	if junkVeh ~= nil and player_vehicle() ~= junkVeh then
		local v = junkVeh :: string
		junkVeh = nil
		delete_entity(v)
		if valid(v) then
			pcall(N, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", v, false)
			local vx, vy, vz = coords(v)
			if vx ~= nil then
				pcall(N, "ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", v, vx, vy, vz - 60.0, false, false, false, 0.0)
			end
			table.insert(S.hidden, v)
		end
	end
	if vise.input.just_pressed(56) then
		S.hudOn = not S.hudOn
	end
	if vise.input.just_pressed(54) then
		start_match()
	end
	if S.active and vise.input.just_pressed(55) and S.state == "active" then
		end_round("forced")
	end
	if S.active then
		round_tick(dt)
	end
end)

load_marks()

vise.on_unload(function(_reason)
	stop_match(true)
end)
