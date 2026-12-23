--!strict
-- Project THRAXA: the self-test (quick / full / fight / mark / cars / blocks).
-- Moved out of project_thraxa.luau (VISE refuses scripts over 262,144 bytes). Goes in scripts\lib\.
-- The main script registers "thraxa:selftest" with M.request and calls M.tick(dt) at the end of each tick.
local M = {} :: any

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
type Spot = { x: number, y: number, z: number, h: number? }

function M.init(T: any)
	local N, ask, valid, coords, S, CFG, Icons, marks = T.N, T.ask, T.valid, T.coords, T.S, T.CFG, T.Icons, T.marks
	local Mark = Icons.mark -- Mark.role is reassigned by the marking keys: always read through the module
	local MARK_ROLES, save_marks = Mark.ROLES, Mark.save
	local blocked_now = T.blockedNow -- the main script replaces this table (prompts_clear): a getter, never a copy
	local dbg, dist2d, player_ped, bot_role, heli_spot, set_ped_pos = T.dbg, T.dist2d, T.player_ped, T.bot_role, T.heli_spot, T.set_ped_pos
	local living_role, start_match, stop_match, end_round, base_z, police_car_spot = T.living_role, T.start_match, T.stop_match, T.end_round, T.base_z, T.police_car_spot
	local group_of, bag_add, bag_room, can_see, task_combat, in_building = T.group_of, T.bag_add, T.bag_room, T.can_see, T.task_combat, T.in_building
	local in_outline, on_roof, bldg_roof_z, Drops, census, V_FLAGS = T.in_outline, T.on_roof, T.bldg_roof_z, T.Drops, T.census, T.V_FLAGS
	local ZERO16, PROMPT_RANGE, MODEL_HELI, MODEL_POLICE_CAR, MODEL_RAIDER_CAR = T.ZERO16, T.PROMPT_RANGE, T.MODEL_HELI, T.MODEL_POLICE_CAR, T.MODEL_RAIDER_CAR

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
				marks.building = Icons.mark.to_lines(marks.building) -- what the first new point turns old corners into
				st.markN = #marks.building
				st.role0 = Mark.role
				for i, r in MARK_ROLES do
					if r == "building" then
						Mark.role = i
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
				Icons.x.tt = { rb = marks.roadblock, sp = marks.spikes, pz = marks.prepzone, bd = marks.building, x0 = x0, y0 = y0, x1 = x1, y1 = y1, z = z }
				marks.roadblock = { { x = -6450.0, y = 3949.0, z = 17.0, h = math.pi / 2 } }
				marks.spikes = { { x = -6560.0, y = 3947.0, z = 11.0, h = math.pi / 2 } }
				-- loose lines, out of order, 2 m open at every corner; the building's own corners as loose lines too
				local L = Icons.mark.LINE
				marks.prepzone = {
					{ x = x0 + 2, y = y0, z = z, h = L }, { x = x1 - 2, y = y0, z = z, h = L },
					{ x = x1 - 2, y = y1, z = z, h = L }, { x = x0 + 2, y = y1, z = z, h = L },
					{ x = x0, y = y0 + 2, z = z, h = L }, { x = x0, y = y1 - 2, z = z, h = L },
					{ x = x1, y = y1 - 2, z = z, h = L }, { x = x1, y = y0 + 2, z = z, h = L },
				}
				marks.building = Icons.mark.to_lines(marks.building)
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
				Mark.role = 1 -- another role: holding Y must switch the marking to the building
				Icons.shot.fakeUntil = S.clock + 6.0
				st.step, st.t = 93, 0.0
			end
		elseif st.step == 93 then -- Y held, no shot yet
			if st.t > 1.5 then
				st_log(MARK_ROLES[Mark.role] == "building", "holding Y switched the marking to the building")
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
				Mark.role = st.role0
				st_log(marks.building == st.savedB, string.format("your building corners restored (%d)", #marks.building))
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
				st_log(Icons.x.bags_out(Icons.x.T) == 0, string.format("the game shows no loot bag on you while you carry none (%d)", Icons.x.bags_out(Icons.x.T)))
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
						-- Two bags with room for 2 and 3 packages; 3 more are out with your team (5 of 5 in play).
						local v = CFG.ITEM_VALUE
						pb0.fill = { CFG.BAG_MAX - 2 * v, CFG.BAG_MAX - 3 * v }
						pb0.bag, pb0.bags = 2 * CFG.BAG_MAX - 5 * v, 2
						S.bagsOut = CFG.BAGS_PER_ROUND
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
				-- A bag takes BAG_PACKS packages worth BAG_MAX together, then a second one is started.
				local out0, pot0 = S.bagsOut, S.pot
				S.bagsOut, S.pot = 0, 3 * CFG.BAG_MAX
				local t = table.clone(S.bots[1])
				t.isPlayer, t.bag, t.bags, t.fill = false, 0, 0, {}
				for _ = 1, CFG.BAG_PACKS do
					bag_add(t)
				end
				local one, two = t.bags, t.bag
				bag_add(t)
				local f = Icons.fills(t)
				st_log(one == 1 and two == CFG.BAG_MAX and t.bags == 2 and f[1] == CFG.BAG_MAX and f[2] == CFG.ITEM_VALUE and S.bagsOut == 2,
					string.format("%d packages make one full bag ($%d), the next one starts the second: $%d + $%d", CFG.BAG_PACKS, two, f[1] or -1, f[2] or -1))
				for _ = 2, CFG.BAG_PACKS do
					bag_add(t)
				end
				st_log(not bag_room(t) and t.bag == 2 * CFG.BAG_MAX and t.bags == 2 and S.pot == CFG.BAG_MAX, string.format("two full bags take nothing more: %d bags, $%d, pot $%d", t.bags, t.bag, S.pot))
				S.pot = pot0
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
						if blocked_now()[h] then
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
				st_log(bag == 2 * CFG.BAG_MAX and bags == 2, string.format("5 packages: the first bag topped up, then the second: %d bags, $%d (want 2, $%d)", bags, bag, 2 * CFG.BAG_MAX))
				st_log(S.clock - Icons.shutT < 0.5, "bags full by the goods: the pickup button is kept from the game")
				st_log(S.bagsOut == CFG.BAGS_PER_ROUND, string.format("bags in play this round %d/%d", S.bagsOut, CFG.BAGS_PER_ROUND))
				st_log(S.pot == st.startBagsPot - 5 * CFG.ITEM_VALUE, string.format("pot %d -> %d", st.startBagsPot, S.pot))
				st_log(sp ~= nil and #sp.props == st.propsBefore - 5, string.format("packages at that spot %d -> %d", st.propsBefore, if sp ~= nil then #sp.props else -1))
				local open = 0
				for _, s2 in S.lootSpots do
					for _, h in s2.props do
						if not blocked_now()[h] then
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
							if not blocked_now()[h] then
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

	local function selftest_request(payload: any)
		if ST ~= nil then
			return
		end
		Icons.restZ, Icons.lootResets = nil, 0
		Icons.kick = nil
		Icons.x.forced = true
		ST = { step = 0, t = 0.0, start = nil, results = {}, fails = 0, sweeps0 = 0, startBagsPot = 0, propsBefore = 0, ff0 = -1, spot = nil, promptChecked = false, bot = nil, calm0 = 0, setupAt = 0.0, ok1 = false, ok2 = false, takes = 0, worn = false, quick = payload == "quick", fight = payload == "fight", fv = 0, fc = {}, fc0 = 200, ftarget = nil, fflags = 0, mark = payload == "mark", blocks = payload == "blocks", cars = payload == "cars", savedB = {}, markN = 0, role0 = 1, userB = nil }
		dbg("SELFTEST INFO: requested" .. (if payload == "quick" then " (quick: packages and bag only)" else ""))
	end

	M.log, M.bot_of, M.teleport, M.tick, M.request = st_log, st_bot_of, st_teleport, selftest_tick, selftest_request
	-- Round 1 of the self-test ends when the test says so, not when the bots have wiped each other out.
	M.holds_round = function(): boolean
		return ST ~= nil and not ST.fight and ST.bank == nil and S.round == 1
	end
	M.running = function(): boolean
		return ST ~= nil
	end
end

return M
