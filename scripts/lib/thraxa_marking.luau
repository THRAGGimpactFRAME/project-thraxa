--!strict
-- Project THRAXA: marking (spawn marks, the building outline, the map and world preview while marking).
-- Moved out of project_thraxa.luau (VISE refuses scripts over 262,144 bytes). Goes in scripts\lib\.
-- M.marks = the saved marks, M.ROLES = the kinds, M.role = index of the kind being marked.
-- M.init(T) also defines T.Icons.letter / aim / shot_tick / mark_tick.
local M = {} :: any

type Spot = { x: number, y: number, z: number, h: number? }

function M.init(T: any)
	local N, ask, S, CFG, Icons, COL = T.N, T.ask, T.S, T.CFG, T.Icons, T.COL
	local coords, dbg, dist2d, player_ped = T.coords, T.dbg, T.dist2d, T.player_ped
	local add_blip_at, remove_blip = T.add_blip_at, T.remove_blip

	-- "car" = raiders' getaway cars (up to 3 spots, heading kept; a 4th mark replaces the oldest);
	-- "building" = the motel outline: walk around the outer walls on the ground floor and save each
	-- corner in order (the zone joins them in that order).
	local MARK_ROLES = { "raider", "police", "guard", "heli", "car", "building", "loot", "roadblock", "spikes", "prepzone", "floor1", "floor2", "floor3" }
	local SINGLE_MARK: { [string]: boolean } = { heli = true }
	local MARK_CAP: { [string]: number } = { car = CFG.RAIDER_CARS, roadblock = CFG.ROADBLOCKS, spikes = CFG.SPIKE_TRAPS }
	local marks: { [string]: { Spot } } = { raider = {}, police = {}, guard = {}, heli = {}, car = {}, building = {}, loot = {}, roadblock = {}, spikes = {}, prepzone = {}, floor1 = {}, floor2 = {}, floor3 = {} }
	M.role = 1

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
		local role = MARK_ROLES[M.role]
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
		local yDown = S.clock < sh.fakeUntil or Icons.keys.down("shot")
		if yDown and not sh.yWas and not Icons.x.OUTLINE[MARK_ROLES[M.role]] then
			M.role = table.find(MARK_ROLES, "building") or M.role
			S.roundTag = "Building marking: hold {shot} and shoot a corner (each shot = the next corner). {undo} takes back the last"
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
		local role = MARK_ROLES[M.role]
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
		local role = MARK_ROLES[M.role]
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

	M.ROLES, M.marks = MARK_ROLES, marks
	M.load, M.save, M.here = load_marks, save_marks, mark_here
	M.shot_tick, M.tick = Icons.shot_tick, Icons.mark_tick
	M.current = function(): string
		return MARK_ROLES[M.role]
	end
end

return M
