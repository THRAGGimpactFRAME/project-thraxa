--!strict
-- Prep features. Lives in scripts\lib\. T is the main script's helper table (the one given to X.init).
-- 1. Pick your entry: during the prep a raider presses the side key (T) to start from another marked spawn.
-- 2. Barricades: three per round for the guards (you: the save key, 9; guard bots place the rest).
-- 3. M.outside: "Get back!" with a 2 s countdown before the player is moved back.
-- 4. M.alarm: the first package taken by a raider starts the police minute.
local M = {}
M.WAIT = 2.0 -- seconds of warning before you are moved back
M.ALARM = true -- a taken package calls the police (M.set_alarm keeps the choice)
M.MAX = 3 -- barriers per round for the guard team
M.GAP = 0.8 -- metres that must stay free past a barrier (and between two barriers)
M.NAVBLOCK = false -- tell the game's path finding about the barriers
M.fake = {} :: { entry: boolean?, place: boolean? } -- tests: the key is pressed
M.log = { placed = 0, refused = 0, lost = 0, moved = 0, warned = 0 }

local MODELS = { "prop_am_barrier_concrete_02a", "prop_am_barrier_concrete_01a", "prop_am_barrier_plastic_01a", "prop_am_barrier_metal_01a" }
local AHEAD = 1.2 -- your barrier: this far in front of your feet
local SPOT_ROOM = 1.0 -- an entry spot keeps this far from anyone

local T: any = nil
local bars: { any } = {} -- standing: { x, y, z (floor), hd, ax, ay, half, dep, h, nav }
local job: any = nil -- the barrier the game is making
local model: any = nil -- { mdl, half, dep, low, turn }
local tryModel, loadT = 1, 0.0
local round = -1
local botNext = 0.0
local entry: number? = nil -- which raider mark you start from
local entryT = 0.0
local labels: { any } = {} -- entry spots on screen: { x, y, text, on }
local waits: { [string]: any } = {} -- warnings running, by reason
local note, noteUntil = "", 0.0
local alarmUntil = 0.0
local stuckT = 0.0
local stuck: { [string]: any } = {}

local function clock(): number
	return T.S.clock
end
local function test_mode(): boolean -- the self-test and the loot test: no waiting, no alarm, no bot barriers
	return T ~= nil and (T.Icons.x.forced == true or T.S.lootTest == true)
end
local function say(text: string, ms: number?)
	note, noteUntil = text, clock() + (ms or 3000) / 1000
	pcall(vise.subtitle.show, text, ms or 3000)
end

-- ---- Pure decisions (no game calls) ---------------------------------------------------------------

-- Countdown: left = nil before the warning. Returns the new left and true when it is time to move.
function M.step(left: number?, dt: number, out: boolean, wait: number?): (number?, boolean)
	if not out then
		return nil, false
	end
	local w = wait or M.WAIT
	local l = if left == nil then w else left - dt
	if l <= 0.001 or w <= 0.0 then
		return nil, true
	end
	return l, false
end

-- May a barrier stand here? endL / endR: free metres from its middle along it, each way. throughL /
-- throughR: the gap past that end is open in front and behind. One end must let you past.
function M.passage(half: number, endL: number, endR: number, throughL: boolean, throughR: boolean): boolean
	return (throughL and endL - half >= M.GAP) or (throughR and endR - half >= M.GAP)
end

local function point_seg(px: number, py: number, ax: number, ay: number, bx: number, by: number): number
	local dx, dy = bx - ax, by - ay
	local l2 = dx * dx + dy * dy
	local t = if l2 > 0 then math.clamp(((px - ax) * dx + (py - ay) * dy) / l2, 0.0, 1.0) else 0.0
	local qx, qy = ax + dx * t - px, ay + dy * t - py
	return math.sqrt(qx * qx + qy * qy)
end
local function ends(b: any): (number, number, number, number)
	return b.x - b.ax * b.half, b.y - b.ay * b.half, b.x + b.ax * b.half, b.y + b.ay * b.half
end

-- Free metres between two barriers { x, y, ax, ay (unit, along it), half, dep }; 0 when they cross.
function M.seg_gap(a: any, b: any): number
	local ax, ay, bx, by = ends(a)
	local cx, cy, dx, dy = ends(b)
	local function side(px: number, py: number, qx: number, qy: number, rx: number, ry: number): number
		return (qx - px) * (ry - py) - (qy - py) * (rx - px)
	end
	local d = 0.0
	if not (side(ax, ay, bx, by, cx, cy) * side(ax, ay, bx, by, dx, dy) < 0 and side(cx, cy, dx, dy, ax, ay) * side(cx, cy, dx, dy, bx, by) < 0) then
		d = math.min(point_seg(ax, ay, cx, cy, dx, dy), point_seg(bx, by, cx, cy, dx, dy), point_seg(cx, cy, ax, ay, bx, by), point_seg(dx, dy, ax, ay, bx, by))
	end
	return math.max(d - (a.dep + b.dep) / 2, 0.0)
end

-- A free spot at or around (mx, my): nobody within SPOT_ROOM, and `allowed` says yes.
function M.free_spot(mx: number, my: number, bodies: { { number } }, allowed: ((number, number) -> boolean)?): (number?, number)
	for _, r in { 0.0, 1.2, 1.8, 2.5 } do
		for k = 0, (if r == 0 then 0 else 7) do
			local a = k * math.pi / 4
			local x, y = mx + math.cos(a) * r, my + math.sin(a) * r
			local free = true
			for _, p in bodies do
				if (p[1] - x) ^ 2 + (p[2] - y) ^ 2 < SPOT_ROOM * SPOT_ROOM then
					free = false
					break
				end
			end
			if free and (allowed == nil or allowed(x, y)) then
				return x, y
			end
		end
	end
	return nil, 0.0
end

-- ---- Warn before moving you back ------------------------------------------------------------------

-- Call for the PLAYER each time a rule finds them on the wrong side. True = move them now (with what
-- `whereBack` returned when the warning began, so a vault is undone to the spot before it).
-- dt may be nil (the clock is used). `key` tells rules apart. isOut = false ends that warning; a
-- warning that is not asked about for 0.6 s ends by itself.
function M.outside(dt: number?, isOut: boolean, whereBack: (() -> any)?, key: string?): (boolean, any)
	local k = key or "line"
	local now = clock()
	local w = waits[k]
	if w ~= nil and now - w.seen > 0.6 then
		w = nil
	end
	local d = if dt ~= nil then dt elseif w ~= nil then now - w.seen else 0.0
	local left, move = M.step(if w ~= nil then w.left else nil, d, isOut, if test_mode() then 0.0 else nil)
	if move then
		waits[k] = nil
		M.log.moved += 1
		local back = if w ~= nil then w.back elseif whereBack ~= nil then whereBack() else nil
		return true, back
	end
	if left == nil then
		waits[k] = nil
		return false, nil
	end
	if w == nil then
		w = { back = if whereBack ~= nil then whereBack() else nil }
		M.log.warned += 1
		pcall(vise.subtitle.show, "Get back!", 2000)
	end
	w.left, w.seen = left, now
	waits[k] = w
	return false, nil
end

local function warn_left(): number?
	local best: number? = nil
	for k, w in waits do
		if clock() - w.seen > 0.6 then
			waits[k] = nil
		else
			best = if best == nil then w.left else math.min(best, w.left)
		end
	end
	return best
end
-- While true: no looting, no picking up bags, no shooting.
function M.warning(): boolean
	return T ~= nil and warn_left() ~= nil
end

-- ---- A loot alarm also calls the police -----------------------------------------------------------

function M.set_alarm(on: boolean)
	M.ALARM = on
	pcall(vise.storage.set, "thraxa_alarm", on)
end

-- Call when a raider (you or a bot) books a package.
function M.alarm(b: any)
	local S = if T ~= nil then T.S else nil
	if not M.ALARM or S == nil or not S.active or S.state ~= "active" or S.firstHit or S.setupLeft > 0 or test_mode() or T.bot_role(b) ~= "raider" then
		return
	end
	S.firstHit = true
	S.policeTimer = 0.0
	S.roundTag = string.format("LOOT ALARM — police dispatch in %.0f s", T.CFG.POLICE_DELAY)
	T.Icons.firstHitBy = string.format("alarm %s%d", b.team, b.idx)
	alarmUntil = clock() + 5.0
	pcall(vise.subtitle.show, "Loot alarm: the police are called", 4000)
	T.dbg("first hit: " .. T.Icons.firstHitBy)
end

-- ---- Ground and walls ----------------------------------------------------------------------------

local rayHit, rayAt, rayN, rayE = buffer.create(8), buffer.create(32), buffer.create(32), buffer.create(32)
local NONE = string.rep("\0", 16)
-- The game's ray test. ok = false: it could not be asked. Else the point it hit, or nil.
local function probe(x1: number, y1: number, z1: number, x2: number, y2: number, z2: number): (boolean, number?, number, number)
	local ok, id = T.N("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,u32,h,u32->i32",
		x1, y1, z1, x2, y2, z2, 0xFFFFFFFF, T.player_ped() or NONE, 0)
	if not ok or type(id) ~= "number" or id == 0 then
		return false, nil, 0.0, 0.0
	end
	buffer.writei32(rayHit, 0, 0)
	local ok2, st = T.N("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->u32", id, rayHit, rayAt, rayN, rayE, false)
	if not ok2 or st ~= 2 then
		return false, nil, 0.0, 0.0
	end
	if buffer.readi32(rayHit, 0) == 0 then
		return true, nil, 0.0, 0.0
	end
	return true, buffer.readf32(rayAt, 0), buffer.readf32(rayAt, 4), buffer.readf32(rayAt, 8)
end
M.probe = probe
-- Free metres from (x, y) the way (dx, dy), at height z, up to `max`. 0 when it can't be asked.
local function reach(x: number, y: number, z: number, dx: number, dy: number, max: number): number
	local ok, hx, hy = probe(x, y, z, x + dx * max, y + dy * max, z)
	if not ok then
		return 0.0
	end
	return if hx == nil then max else math.sqrt((hx - x) ^ 2 + (hy - y) ^ 2)
end

-- ---- Barricades -----------------------------------------------------------------------------------

local function model_ready(): boolean
	if model ~= nil then -- asked for again each time: the game drops models nobody uses
		T.N("STREAMING::REQUEST_MODEL", "u64->", model.mdl)
		return T.ask("STREAMING::HAS_MODEL_LOADED", "u64->b", model.mdl) == true
	end
	local name = MODELS[tryModel]
	if name == nil then
		return false
	end
	local mdl = T.mm3(name)
	if mdl == nil or not T.ask("STREAMING::IS_MODEL_VALID", "u64->b", mdl) then
		tryModel += 1
		return false
	end
	T.N("STREAMING::REQUEST_MODEL", "u64->", mdl)
	if not T.ask("STREAMING::HAS_MODEL_LOADED", "u64->b", mdl) then
		if loadT == 0.0 then
			loadT = clock()
		elseif clock() - loadT > 4.0 then
			tryModel, loadT = tryModel + 1, 0.0
		end
		return false
	end
	local lo, hi = buffer.create(32), buffer.create(32)
	if not T.N("MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", mdl, lo, hi) then
		tryModel += 1
		return false
	end
	local lx, ly = buffer.readf32(hi, 0) - buffer.readf32(lo, 0), buffer.readf32(hi, 4) - buffer.readf32(lo, 4)
	local len, dep, low = math.max(lx, ly), math.min(lx, ly), buffer.readf32(lo, 8)
	if len < 0.6 or len > 3.0 then
		T.dbg(string.format("barricade: %s is %.2f m long, not used", name, len))
		tryModel, loadT = tryModel + 1, 0.0
		return false
	end
	model = { mdl = mdl, half = len / 2, dep = dep, low = low, turn = if ly > lx then math.pi / 2 else 0.0 }
	T.dbg(string.format("barricade: %s, %.2f x %.2f m", name, len, dep))
	return true
end

local function bodies(z: number): { { number } }
	local out: { { number } } = {}
	local function add(h: string?)
		if h ~= nil and T.valid(h) then
			local x, y, pz = T.coords(h)
			if x ~= nil and math.abs(pz - z) <= 2.0 then
				table.insert(out, { x, y })
			end
		end
	end
	for _, b in T.S.bots do
		if not b.isPlayer and not b.dead and not b.escaped then
			add(b.handle)
		end
	end
	add(T.player_ped())
	return out
end

local function count(): number
	return #bars + (if job ~= nil then 1 else 0)
end

-- Checks the place and asks the game for the barrier. (x, y) its middle, z near the floor there,
-- hd = the way its front faces. Returns nil when accepted, else why not.
local function try_place(x: number, y: number, z: number, hd: number, from: { number }?): string?
	if count() >= M.MAX then
		return "No barriers left"
	end
	if job ~= nil or not model_ready() then
		return "The barrier is not ready yet"
	end
	local ok, gx, _, gz = probe(x, y, z + 0.8, x, y, z - 2.0)
	if not ok or gx == nil or math.abs(gz - z) > 0.8 then
		return "No floor to stand it on"
	end
	local b = { x = x, y = y, z = gz, hd = hd, ax = math.cos(hd), ay = math.sin(hd), half = model.half, dep = model.dep }
	-- Flat floor under both ends and just before and behind it: else it is a barrel, a table or a step.
	for _, q in { { b.ax * b.half, b.ay * b.half }, { -b.ax * b.half, -b.ay * b.half }, { -b.ay * 0.7, b.ax * 0.7 }, { b.ay * 0.7, -b.ax * 0.7 } } do
		local okq, qx, _, qz = probe(x + q[1], y + q[2], gz + 0.8, x + q[1], y + q[2], gz - 1.0)
		if not okq or qx == nil or math.abs(qz - gz) > 0.2 then
			return "The floor is not flat here"
		end
	end
	local nx, ny = -b.ay, b.ax
	local knee = gz + 0.6
	if from ~= nil then
		local okf, hx = probe(from[1], from[2], knee, x, y, knee)
		if not okf or hx ~= nil then
			return "No room here: something is in the way"
		end
	end
	for _, o in bars do
		if math.abs(o.z - gz) < 2.0 and M.seg_gap(b, o) < M.GAP then
			return "Too close to another barrier"
		end
	end
	local x1, y1, x2, y2 = ends(b)
	for _, p in bodies(gz + 1.0) do
		if point_seg(p[1], p[2], x1, y1, x2, y2) < b.dep / 2 + 0.4 then
			return "Somebody is standing there"
		end
	end
	for _, sp in T.S.lootSpots do
		if math.abs(sp.z - 1.0 - gz) < 1.5 and point_seg(sp.x, sp.y, x1, y1, x2, y2) < 1.0 then
			return "Too close to the loot"
		end
	end
	local deep = b.dep / 2 + 0.7
	local function side(s: number): (number, boolean)
		local e = reach(x, y, knee, b.ax * s, b.ay * s, b.half + 2.0)
		if e - b.half < M.GAP then
			return e, false
		end
		local px, py = x + b.ax * s * (b.half + M.GAP / 2), y + b.ay * s * (b.half + M.GAP / 2)
		return e, reach(px, py, knee, nx, ny, deep) >= deep - 0.01 and reach(px, py, knee, -nx, -ny, deep) >= deep - 0.01
	end
	local eL, tL = side(-1.0)
	local eR, tR = side(1.0)
	if not M.passage(b.half, eL, eR, tL, tR) then
		return "No room here: leave a way past"
	end
	local oz = gz - model.low
	local taken: { [string]: boolean } = {}
	for _, o in bars do
		if o.h ~= nil then
			taken[o.h] = true
		end
	end
	local already = T.find_object(x, y, oz, 1.5, taken, model.mdl) -- one of the game's own there
	if already ~= nil then
		taken[already] = true
	end
	local okc, res = T.N("VISE::_CREATE_OBJECT", "u64,v3,b->i32", model.mdl, x, y, oz, false)
	if not okc or res ~= 1 then
		T.dbg("barricade: create failed " .. tostring(res))
		return "The barrier could not be made"
	end
	job = { b = b, oz = oz, t = clock(), taken = taken, drop = false }
	return nil
end

local function nav_block(b: any)
	if M.NAVBLOCK then -- bots path around it
		local ok, id = T.N("PATH::ADD_NAVMESH_BLOCKING_OBJECT", "v3,v3,f32,u64,i32->i32", b.x, b.y, b.z + 0.6, b.half * 2, b.dep + 0.2, 1.6, b.hd, 0, 7)
		if ok and type(id) == "number" then
			b.nav = id
		end
	end
end

local function job_tick()
	local j = job
	if j == nil or clock() - j.t < 0.3 then
		return
	end
	local b = j.b
	local h = T.find_object(b.x, b.y, j.oz, 1.5, j.taken, model.mdl)
	if h == nil then
		if clock() - j.t > 6.0 then
			job = nil
			M.log.lost += 1
			T.dbg("barricade made but not found")
		end
		return
	end
	job = nil
	if j.drop then -- the round ended while the game was making it
		T.delete_object(h)
		return
	end
	T.N("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
	T.N("ENTITY::_PREVENT_ENTITY_INTERACTION", "h,b->", h, true)
	T.N("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, (b.hd + model.turn) % (2.0 * math.pi))
	T.N("ENTITY::SET_ENTITY_COORDS", "h,v3,b,b,b,f32->", h, b.x, b.y, j.oz, false, false, false, 0.0)
	T.N("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
	b.h = h
	nav_block(b)
	table.insert(bars, b)
	M.log.placed += 1
	T.dbg(string.format("barricade %d at %.1f,%.1f,%.1f", #bars, b.x, b.y, b.z))
end

local function clear_bars()
	for _, b in bars do
		if b.nav ~= nil then
			T.N("PATH::REMOVE_NAVMESH_BLOCKING_OBJECT", "u64->", b.nav)
		end
		if b.h ~= nil and T.valid(b.h) then
			T.delete_object(b.h)
		end
	end
	bars, stuck = {}, {}
	if job ~= nil then
		job.drop = true
	end
end

-- Candidates for a guard bot: just inside a door of the building, or a few steps from the loot.
local function bot_candidates(): { { number } } -- { x, y, floor z, heading }
	local out: { { number } } = {}
	local spots: { any } = {}
	for _, sp in T.S.lootSpots do
		if sp.left > 0 then
			table.insert(spots, sp)
		end
	end
	local loot = spots[1]
	if loot == nil then
		return out
	end
	local function add(fromx: number, fromy: number, z: number, dx: number, dy: number, far: number)
		local x, y = fromx + dx * far, fromy + dy * far
		if T.in_building(x, y, z + 0.5, 0.0) then
			table.insert(out, { x, y, z, math.atan2(-dx, dy) })
		end
	end
	for _, d in T.Icons.x.DOORS do
		local ux, uy = loot.x - d.x, loot.y - d.y
		local l = math.sqrt(ux * ux + uy * uy)
		if l > 3.0 and T.in_building(d.x, d.y, d.z, 5.0) then
			add(d.x, d.y, d.z - 1.0, ux / l, uy / l, 2.0)
			add(d.x, d.y, d.z, ux / l, uy / l, 2.0)
		end
	end
	for k = 0, 7 do
		local a = k * math.pi / 4
		for _, far in { 3.0, 4.5 } do
			add(loot.x, loot.y, loot.z - 1.0, math.cos(a), math.sin(a), far)
		end
	end
	for i = #out, 2, -1 do -- every defence different
		local k = math.random(1, i)
		out[i], out[k] = out[k], out[i]
	end
	return out
end

local cand: { { number } }? = nil
local function bot_place() -- one try per call
	local bot = false
	for _, b in T.S.bots do
		if not b.isPlayer and not b.dead and b.handle ~= nil and T.bot_role(b) == "guard" then
			bot = true
			break
		end
	end
	if not bot or not model_ready() or job ~= nil then
		return
	end
	if cand == nil then
		cand = bot_candidates()
	end
	local c = table.remove(cand :: { { number } })
	if c ~= nil then
		try_place(c[1], c[2], c[3], c[4], nil)
	end
end

local function player_place(me: string)
	local x, y, z = T.coords(me)
	local ok, hd = T.N("ENTITY::GET_ENTITY_HEADING", "h->f32", me) -- radians
	if x == nil or not ok or type(hd) ~= "number" or T.ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) then
		return
	end
	local why = try_place(x - math.sin(hd) * AHEAD, y + math.cos(hd) * AHEAD, z - 1.0, hd, { x, y })
	if why ~= nil then
		M.log.refused += 1
		say(why)
	end
end

-- A raider or officer bot that has not moved for 4 s right at a barrier, with nothing to shoot, is put
-- past its end.
local function unstick()
	for _, o in T.S.bots do
		local h = o.handle
		if h == nil or o.isPlayer or o.dead or o.escaped or o.down or o.target ~= nil or T.bot_role(o) == "guard" or T.Icons.x.handsOff[h] or not T.valid(h) then
			continue
		end
		local x, y, z = T.coords(h)
		if x == nil then
			continue
		end
		local at: any = nil
		for _, b in bars do
			local x1, y1, x2, y2 = ends(b)
			if math.abs(z - 1.0 - b.z) < 1.5 and point_seg(x, y, x1, y1, x2, y2) < 1.2 then
				at = b
				break
			end
		end
		local s = stuck[h]
		if at == nil or s == nil or (s.x - x) ^ 2 + (s.y - y) ^ 2 > 0.16 then
			stuck[h] = if at ~= nil then { x = x, y = y, t = clock() } else nil
		elseif clock() - s.t > 4.0 then
			local nx, ny = -at.ay, at.ax
			local across = if (x - at.x) * nx + (y - at.y) * ny > 0 then -1.0 else 1.0 -- the other side
			T.set_ped_pos(h, at.x + nx * across * (at.dep / 2 + 0.8), at.y + ny * across * (at.dep / 2 + 0.8), at.z + 1.0)
			stuck[h] = nil
			T.dbg(string.format("barricade: %s%d was stuck at it, put past", o.team, o.idx))
		end
	end
end

-- ---- Pick your entry ------------------------------------------------------------------------------

local function may_pick(): any
	local S = T.S
	local b = T.me_bot()
	if T.Icons.spawns.used() or not S.active or S.state ~= "active" or S.setupLeft <= 0.5 or b == nil or b.dead or b.handle == nil or T.bot_role(b) ~= "raider" or #T.marks.raider < 2 then
		return nil
	end
	return b
end

local function entry_allowed(mark: any, x: number, y: number): boolean
	local X = T.Icons.x
	if T.in_building(x, y, mark.z, T.CFG.SETUP_MARGIN) or X.in_prep(x, y, mark.z, T.CFG.SETUP_MARGIN) or X.floor_hit(x, y, mark.z) ~= nil then
		return false
	end
	if x == mark.x and y == mark.y then
		return true
	end
	local ok, hx = probe(mark.x, mark.y, mark.z, x, y, mark.z) -- not through a wall
	return ok and hx == nil
end

local function pick_next(b: any, me: string)
	local list = T.marks.raider
	local at = entry or ((b.idx - 1) % #list) + 1
	if T.ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) then
		say("Get out of the car to change your entry")
		return
	end
	for step = 1, #list - 1 do
		local i = (at - 1 + step) % #list + 1
		local mark = list[i]
		local base = { x = mark.x, y = mark.y, z = mark.z }
		if T.in_building(base.x, base.y, base.z, T.CFG.SETUP_MARGIN) then
			base.x, base.y = T.outside_point(base.x, base.y)
		elseif T.Icons.x.in_prep(base.x, base.y, base.z, T.CFG.SETUP_MARGIN) then
			base.x, base.y = T.outside_point(base.x, base.y, T.marks.prepzone)
		end
		local others = bodies(mark.z)
		local x, y = M.free_spot(base.x, base.y, others, function(px: number, py: number): boolean
			return entry_allowed(base, px, py)
		end)
		if x ~= nil then
			T.set_ped_pos(me, x, y, mark.z)
			T.N("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", me, 0.0, 0.0, 0.0)
			if mark.h ~= nil then
				T.N("ENTITY::SET_ENTITY_HEADING", "h,f32->", me, mark.h % (2.0 * math.pi))
			end
			b.spawn = { x = x, y = y, z = mark.z }
			b.hist, b.last, b.lastOut = nil, nil, { x = x, y = y, z = mark.z } -- never snapped back to the old entry
			entry = i
			T.dbg(string.format("entry %d of %d picked (%.1f,%.1f,%.1f)", i, #list, x, y, mark.z))
			return
		end
	end
	say("No other entry is free")
end

local function entry_labels(b: any)
	labels = {}
	local list = T.marks.raider
	local at = entry or ((b.idx - 1) % #list) + 1
	for i, mark in list do
		local sx, sy = T.Icons.x.game_project(mark.x, mark.y, mark.z + 0.6)
		if sx ~= nil and sx >= 0 and sx <= 1 and sy >= 0 and sy <= 1 then
			table.insert(labels, { x = sx, y = sy, text = if i == at then string.format("ENTRY %d (yours)", i) else "ENTRY " .. i, on = i == at })
		end
	end
end

-- ---- Frame ----------------------------------------------------------------------------------------

-- True while the save key (9) places a barrier: the main script must not save a mark with it then.
function M.takes_save(): boolean
	if T == nil then
		return false
	end
	local S, b = T.S, T.me_bot()
	return S.active and S.state == "active" and S.setupLeft > 0 and b ~= nil and not b.dead and b.handle ~= nil and T.bot_role(b) == "guard"
end

function M.init(helpers: any)
	T = helpers
	local ok, kept = pcall(vise.storage.get, "thraxa_alarm")
	M.ALARM = not (ok and kept == false)
end

local function reset()
	clear_bars()
	waits, labels, stuck = {}, {}, {}
	entry, cand, note, alarmUntil = nil, nil, "", 0.0
end

function M.tick(_dt: number)
	if T == nil then
		return
	end
	local S = T.S
	local live = S.active and S.state == "active"
	local r = if live then S.round else -1
	if r ~= round then
		reset()
		round = r
		botNext = 0.0
	end
	job_tick()
	if not live then
		return
	end
	if warn_left() ~= nil then
		T.N("PLAYER::DISABLE_PLAYER_FIRING", "u64,b->", 0, true)
	end
	local me = T.player_ped()
	local keys = T.Icons.keys
	local b = may_pick()
	if b ~= nil and me ~= nil then
		if (M.fake.entry or keys.tap("side")) and clock() - entryT > 0.5 then
			M.fake.entry = false
			entryT = clock()
			pick_next(b, me)
		end
		entry_labels(b)
	else
		labels = {}
	end
	if S.setupLeft > 0 then
		model_ready()
		local mine = M.takes_save()
		if mine and me ~= nil and (M.fake.place or keys.tap("save")) then
			M.fake.place = false
			player_place(me)
		end
		-- Guard bots: the whole lot early when you are not a guard, else what you left, near the end.
		if count() < M.MAX and not test_mode() and clock() >= botNext and S.setupLeft < (if mine then 8.0 else 22.0) then
			botNext = clock() + (if mine then 0.4 else 0.8)
			bot_place()
		end
	end
	stuckT += _dt
	if stuckT >= 0.5 then
		stuckT = 0.0
		if #bars > 0 then
			unstick()
		end
	end
end

local function box(text: string, cx: number, y: number, k: number, r: number, g: number, b: number)
	local ui: any = vise.ui
	local ok, tw = pcall(ui.measure_text, text)
	local w = if ok and type(tw) == "number" and tw > 0 then tw else #text * 9
	ui.draw_rect(cx - w / 2 - 14 * k, y - 8 * k, w + 28 * k, 36 * k, 0.03, 0.04, 0.05, 0.9, 8 * k)
	ui.draw_text(cx - w / 2, y, text, r, g, b, 255)
end

function M.draw() -- from the screen callback only
	if T == nil or not T.S.active or T.S.state ~= "active" then
		return
	end
	local ok, w: any, h: any = pcall((vise.ui :: any).viewport_size)
	if not ok or type(w) ~= "number" or type(h) ~= "number" or h < 100 then
		w, h = 1920, 1080
	end
	local k = h / 1080
	for _, l in labels do
		box(l.text, l.x * w, l.y * h, k, 255, if l.on then 210 else 255, if l.on then 40 else 255)
	end
	local b = T.me_bot()
	if may_pick() ~= nil then
		local list = T.marks.raider
		box(string.format("ENTRY %d of %d  —  %s: start somewhere else", entry or ((b.idx - 1) % #list) + 1, #list, T.Icons.keys.name("side")), w / 2, h * 0.28, k, 255, 255, 255)
	elseif M.takes_save() then
		local left = M.MAX - count()
		box(if left > 0 then string.format("BARRICADES: %d left  —  %s puts one in front of you", left, T.Icons.keys.name("save")) else "BARRICADES: all placed", w / 2, h * 0.28, k, 255, 255, 255)
	end
	if note ~= "" and clock() < noteUntil then
		box(note, w / 2, h * 0.33, k, 255, 210, 40)
	end
	local left = warn_left()
	if left ~= nil then
		box(string.format("GET BACK!  %d", math.ceil(left)), w / 2, h * 0.38, k, 255, 60, 60)
	end
	if clock() < alarmUntil then
		box("LOOT ALARM — the police are called", w / 2, h * 0.43, k, 255, 60, 60)
	end
end

function M.unload()
	if T == nil then
		return
	end
	clear_bars()
	if job ~= nil and model ~= nil then
		local h = T.find_object(job.b.x, job.b.y, job.oz, 1.5, job.taken, model.mdl)
		if h ~= nil then
			T.delete_object(h)
		end
		job = nil
	end
	waits, labels, round = {}, {}, -1
end

function M.test(): { { any } }
	local out: { { any } } = {}
	local function is(ok: boolean, text: string)
		table.insert(out, { ok, "prep: " .. text })
	end
	local l, m = M.step(nil, 0.2, true, 2.0)
	is(l == 2.0 and not m, "countdown starts at 2 s")
	l, m = M.step(l, 1.9, true, 2.0)
	is(l ~= nil and not m, "still warning after 1.9 s")
	l, m = M.step(l, 0.2, true, 2.0)
	is(l == nil and m, "moved after 2 s")
	l, m = M.step(1.0, 0.2, false, 2.0)
	is(l == nil and not m, "back in time: the warning ends")
	is(M.passage(1.0, 2.0, 0.9, true, false), "1 m past the left end is enough")
	is(not M.passage(1.0, 1.5, 1.5, true, true), "0.5 m at each end is refused (a doorway)")
	is(not M.passage(1.0, 3.0, 3.0, false, false), "a gap closed behind is refused")
	local a = { x = 0.0, y = 0.0, ax = 1.0, ay = 0.0, half = 1.0, dep = 0.5 }
	is(math.abs(M.seg_gap(a, { x = 3.0, y = 0.0, ax = 1.0, ay = 0.0, half = 1.0, dep = 0.5 }) - 0.5) < 0.01, "two in a row 1 m apart leave 0.5 m")
	is(M.seg_gap(a, { x = 0.0, y = 0.0, ax = 0.0, ay = 1.0, half = 1.0, dep = 0.5 }) == 0.0, "crossed barriers leave nothing")
	local x, y = M.free_spot(0.0, 0.0, {}, nil)
	is(x == 0.0 and y == 0.0, "an empty mark is taken as it is")
	x, y = M.free_spot(0.0, 0.0, { { 0.2, 0.0 } }, nil)
	is(x ~= nil and ((x :: number) - 0.2) ^ 2 + y ^ 2 >= 1.0, "never onto a spot somebody stands on")
	x = M.free_spot(0.0, 0.0, {}, function(_x: number, _y: number): boolean
		return false
	end)
	is(x == nil, "no allowed spot: no move")
	return out
end

return M
