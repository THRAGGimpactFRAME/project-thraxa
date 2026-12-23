--!strict
-- Project THRAXA: marking (spawn marks, the building outline, the map and world preview while marking).
-- Moved out of project_thraxa.luau (VISE refuses scripts over 262,144 bytes). Goes in scripts\lib\.
-- M.marks = the saved marks, M.ROLES = the kinds, M.role = index of the kind being marked.
-- M.init(T) also defines T.Icons.letter / aim / shot_tick / mark_tick.
local M = {} :: any

type Spot = { x: number, y: number, z: number, h: number? }

-- ---- Lines: the building and the prep zone are marked as loose lines (A-B, then C-D, ...), the
-- closed floor zones as corners walked in order (A-B-C-...-A). A loose line is two points one after
-- the other whose h is M.LINE (a corner has no use for a heading, and radians never get that big), so
-- saved setups and share texts need nothing new. Marks from before (corners in order) still work: they
-- become loose lines when you add to them.
M.LINE = 9.0
M.LINED = { building = true, prepzone = true } :: { [string]: boolean }
type Edge = { a: Spot, b: Spot, kind: string } -- "line" marked, "close" last corner to first, "gap" between two lines, "solo" a line that is no part of the zone

local function apart(a: Spot, b: Spot): number
	return math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y))
end

function M.loose(list: { Spot }): boolean
	return list[1] ~= nil and list[1].h == M.LINE
end

-- Joins loose lines end to end, always on to the nearest free end, starting with line `first`.
local function join(lines: { { Spot } }, first: number, flip: boolean): ({ { Edge } }, number)
	local used: { [number]: boolean } = {}
	local loops: { { Edge } } = {}
	local open = 0.0
	local i: number?, turn = first, flip
	while i ~= nil do
		local loop: { Edge } = {}
		used[i] = true
		local s, e = lines[i][if turn then 2 else 1], lines[i][if turn then 1 else 2]
		table.insert(loop, { a = s, b = e, kind = "line" })
		local count = 1
		while true do
			local best: number?, far, back = nil, math.huge, false
			for j, l in lines do
				if not used[j] then
					local d1, d2 = apart(e, l[1]), apart(e, l[2])
					if math.min(d1, d2) < far then
						best, far, back = j, math.min(d1, d2), d2 < d1
					end
				end
			end
			-- round already: what is left over is another outline
			if best == nil or (count >= 3 and apart(e, s) <= 2.0 and far > 2.0) then
				break
			end
			local l = lines[best]
			used[best] = true
			local p, q = l[if back then 2 else 1], l[if back then 1 else 2]
			table.insert(loop, { a = e, b = p, kind = "gap" })
			table.insert(loop, { a = p, b = q, kind = "line" })
			open += far
			e = q
			count += 1
		end
		if count == 1 then
			loop[1].kind = "solo"
		else
			table.insert(loop, { a = e, b = s, kind = "gap" })
			open += apart(e, s)
		end
		table.insert(loops, loop)
		i, turn = nil, false
		for j in lines do
			if not used[j] then
				i = j
				break
			end
		end
	end
	return loops, open
end

local cache: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any
-- Every side of a marked zone. For loose lines: the joining with the least open space.
function M.edges(list: { Spot }): { Edge }
	local n = #list
	local last = list[n]
	local c = cache[list]
	if c ~= nil and c.n == n and (last == nil or (c.x == last.x and c.y == last.y)) then
		return c.e
	end
	local out: { Edge } = {}
	if M.loose(list) then
		local lines: { { Spot } } = {}
		for i = 1, n - 1, 2 do
			if apart(list[i], list[i + 1]) >= 0.3 then
				table.insert(lines, { list[i], list[i + 1] })
			end
		end
		local best: { { Edge } }, least = {}, math.huge
		for i = 1, math.min(#lines, 40) do
			for _, flip in { false, true } do
				local loops, open = join(lines, i, flip)
				if open < least - 0.001 then
					best, least = loops, open
				end
			end
		end
		for _, loop in best do
			local area, o = 0.0, loop[1].a
			for _, e in loop do
				area += (e.a.x - o.x) * (e.b.y - o.y) - (e.b.x - o.x) * (e.a.y - o.y)
			end
			for _, e in loop do -- all the same way round, so two outlines never cancel each other
				table.insert(out, if area < 0 then { a = e.b, b = e.a, kind = e.kind } else e)
			end
		end
	else
		local corners: { Spot } = {}
		for _, p in list do -- within 0.5 m of the one before it: a double tap
			local prev = corners[#corners]
			if prev == nil or apart(p, prev) >= 0.5 then
				table.insert(corners, p)
			end
		end
		local k = #corners
		for i = 1, if k >= 3 then k else k - 1 do
			table.insert(out, { a = corners[i], b = corners[(i % k) + 1], kind = if i == k then "close" else "line" })
		end
	end
	cache[list] = { n = n, x = if last ~= nil then last.x else 0.0, y = if last ~= nil then last.y else 0.0, e = out }
	return out
end

-- Enough marked to have an inside: 3 corners, or 2 loose lines.
function M.ready(list: { Spot }): boolean
	local n = 0
	for _, e in M.edges(list) do
		n += if e.kind == "solo" then 0 else 1
	end
	return n >= 3
end

-- Corners walked in order as loose lines (a copy).
function M.to_lines(list: { Spot }): { Spot }
	local out: { Spot } = {}
	if #list > 0 and (M.loose(list) or #list == 1) then
		for _, p in list do
			table.insert(out, { x = p.x, y = p.y, z = p.z, h = M.LINE })
		end
		return out
	end
	for _, e in M.edges(list) do
		table.insert(out, { x = e.a.x, y = e.a.y, z = e.a.z, h = M.LINE })
		table.insert(out, { x = e.b.x, y = e.b.y, z = e.b.z, h = M.LINE })
	end
	return out
end

-- Pure checks: no player, no storage, nothing changed.
function M.test(): { { any } }
	local out: { { any } } = {}
	local function lines(...: number): { Spot }
		local v, l = { ... }, {}
		for i = 1, #v, 2 do
			table.insert(l, { x = v[i], y = v[i + 1], z = 0.0, h = M.LINE })
		end
		return l
	end
	local function kinds(l: { Spot }): string
		local c: { [string]: number } = { line = 0, close = 0, gap = 0, solo = 0 }
		for _, e in M.edges(l) do
			c[e.kind] += 1
		end
		return string.format("%d/%d/%d/%d", c.line, c.close, c.gap, c.solo)
	end
	-- the four walls of a 20 m house, out of order and turned round, a door left open in one of them
	local house = lines(0, 20, 20, 20, 20, 0, 0, 0, 0, 1, 0, 19, 20, 8, 20, 1, 20, 12, 20, 19)
	table.insert(out, { kinds(house) == "5/0/5/0" and M.ready(house), "lines: loose walls in any order close into one outline " .. kinds(house) })
	local two = lines(0, 0, 0, 10, 20, 10, 20, 0)
	table.insert(out, { M.ready(two) and not M.ready(lines(0, 0, 0, 10)) and not M.ready(lines(0, 0, 0, 10, 5, 5)), "lines: two lines make a zone, one does not" })
	local corners = { { x = 0, y = 0, z = 0 }, { x = 20, y = 0, z = 0 }, { x = 20, y = 20, z = 0 }, { x = 0, y = 20, z = 0 } } :: { Spot }
	local conv = M.to_lines(corners)
	table.insert(out, { kinds(corners) == "3/1/0/0" and #conv == 8 and M.loose(conv) and kinds(conv) == "4/0/4/0", "lines: old corners stay a closed outline and turn into 4 lines" })
	table.insert(conv, { x = 60, y = 0, z = 0, h = M.LINE })
	table.insert(conv, { x = 60, y = 10, z = 0, h = M.LINE })
	table.insert(out, { kinds(conv) == "4/0/4/1", "lines: a line far from a closed outline is no part of it " .. kinds(conv) })
	return out
end

function M.init(T: any)
	local N, ask, S, CFG, Icons, COL = T.N, T.ask, T.S, T.CFG, T.Icons, T.COL
	local coords, dbg, dist2d, player_ped = T.coords, T.dbg, T.dist2d, T.player_ped
	local add_blip_at, remove_blip = T.add_blip_at, T.remove_blip

	-- "car" = raiders' getaway cars (up to 3 spots, heading kept; a 4th mark replaces the oldest);
	-- "building" = the motel outline: walk around the outer walls on the ground floor and save each
	-- corner in order (the zone joins them in that order).
	local MARK_ROLES = { "raider", "police", "guard", "heli", "car", "building", "loot", "roadblock", "spikes", "prepzone", "floor1", "floor2", "floor3", "policezone", "escape" }
	local SINGLE_MARK: { [string]: boolean } = { heli = true }
	local MARK_CAP: { [string]: number } = { car = 10, roadblock = 10, spikes = 10 } -- how many appear each round: the menu
	local marks: { [string]: { Spot } } = { raider = {}, police = {}, guard = {}, heli = {}, car = {}, building = {}, loot = {}, roadblock = {}, spikes = {}, prepzone = {}, floor1 = {}, floor2 = {}, floor3 = {}, policezone = {}, escape = {} }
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

	-- One more point; says what was saved. The building and the prep zone take loose lines.
	local function add_point(role: string, x: number, y: number, z: number, h: number?): string
		if M.LINED[role] then
			if #marks[role] > 0 and not M.loose(marks[role]) then
				marks[role] = M.to_lines(marks[role])
			end
			h = M.LINE
		end
		table.insert(marks[role], { x = x, y = y, z = z, h = h })
		save_marks()
		local n = #marks[role]
		if not M.LINED[role] then
			return string.format("Saved %s corner %s", role, Icons.letter(n))
		elseif n % 2 == 1 then
			return string.format("%s line: starts at %s. Now mark its other end", role, Icons.letter(n))
		end
		return string.format("%s line %s-%s saved (%d lines). The next one can start anywhere", role, Icons.letter(n - 1), Icons.letter(n), n // 2)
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
		if Icons.x.OUTLINE[role] then
			S.roundTag = add_point(role, x, y, z, heading)
		else
			table.insert(marks[role], { x = x, y = y, z = z, h = heading })
			save_marks()
			S.roundTag = string.format("Saved %s spawn #%d", role, #marks[role])
		end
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
			S.roundTag = "Building marking: hold {shot} and shoot a corner (two shots = one line, the next line can start anywhere). {undo} takes back the last"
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
		S.roundTag = add_point(role, ax, ay, z)
		dbg(string.format("MARK %s #%d %.2f,%.2f,%.2f from a shot", role, #marks[role], ax, ay, z))
	end

	-- While marking the building (and no match is on):
	--  * in the world: the marked lines (cyan), the open stretches between them, which the zone closes
	--    in a straight line (orange), and lines that are no part of the zone (red);
	--    a letter over each point, and a magenta line from the last point to your crosshair;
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
				S.roundTag = add_point(role, wx, wy, z)
				poly = marks[role]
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
			local sides = M.edges(poly)
			local perim = 0.0
			for _, e in sides do
				perim += dist2d(e.a.x, e.a.y, e.b.x, e.b.y)
			end
			local spacing = math.max(3.0, perim / 60.0) -- at most ~60 dots
			for _, a in poly do
				local id = add_blip_at(a.x, a.y, a.z, COL.WHITE, 0.7, "corner")
				if id ~= nil then
					table.insert(pv.corners, id)
				end
			end
			for _, e in sides do
				local a, b = e.a, e.b
				local len = dist2d(a.x, a.y, b.x, b.y)
				local kind = if e.kind == "line" then "line" else "close"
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
			pv.n = n
		end
		-- World: lines every frame (the overlay draws what is queued this tick).
		local dd = Icons.dd
		for i = 1, n do
			local a = poly[i]
			local az = a.z - 1.0 + 0.05
			pcall(dd.line, { a.x, a.y, az }, { a.x, a.y, az + 3.0 }, { color = "white", thickness = 2 })
			pcall(dd.text, { a.x, a.y, az + 3.3 }, Icons.letter(i), { color = "white" })
		end
		for _, e in M.edges(poly) do
			local a, b = e.a, e.b
			local az, bz = a.z - 1.0 + 0.05, b.z - 1.0 + 0.05
			local col = if e.kind == "line" then "cyan" elseif e.kind == "solo" then "red" else "orange"
			pcall(dd.line, { a.x, a.y, az }, { b.x, b.y, bz }, { color = col, thickness = if e.kind == "gap" then 1 else 3 })
			if e.kind ~= "gap" then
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
			if n % 2 == 1 or not M.LINED[role] then -- a finished line: the next one starts where you aim
				pcall(dd.line, { last.x, last.y, last.z - 1.0 + 0.05 }, { ax, pv.ay, pv.az }, { color = "magenta", thickness = 2 })
			end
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
