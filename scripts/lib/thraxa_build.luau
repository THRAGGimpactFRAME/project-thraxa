--!strict
-- Build mode: set up a heist anywhere on the map, and keep several named setups. Lives in scripts\lib\.
-- Hold 8 (no match on) to open it, tap 8 to close it. Inside: 7 previous step, 0 next step,
-- 9 mark here, / undo. Marking itself is the main script's (same caps, same crosshair corners).
-- The marks in use stay where they always were (storage "spawn_marks"). The setups are copies under
-- "thraxa_setups"; "thraxa_marks_backup" is today's marks, written once and never again.
type Spot = { x: number, y: number, z: number, h: number? }
type Marks = { [string]: { Spot } }
type Setup = { name: string, marks: Marks, routeHeading: boolean? }
type Problem = { level: string, text: string, role: string?, index: number?, at: Spot? }

local Mark = require("thraxa_marking") :: any -- only its line functions (no game calls)
local M: any = {}
M.HOLD = 1.5 -- seconds 8 is held to open
M.ORIGIN_KEEP = 150.0 -- a setup this close to the script's own motel point keeps that point
M.problems = {} :: { Problem }

local ROLES = { "raider", "police", "guard", "heli", "car", "building", "loot", "roadblock", "spikes", "prepzone", "floor1", "floor2", "floor3", "policezone", "escape" }
local OUTLINE: { [string]: boolean } = { building = true, prepzone = true, floor1 = true, floor2 = true, floor3 = true, policezone = true, escape = true }
local NAMES: { [string]: string } = {
	raider = "raider spawn", police = "police spot", guard = "guard spawn", heli = "helicopter spot", car = "getaway car",
	building = "building point", loot = "loot spot", roadblock = "road block", spikes = "spike trap",
	prepzone = "prep zone point", floor1 = "flat block 1 corner", floor2 = "flat block 2 corner", floor3 = "flat block 3 corner",
	policezone = "police zone corner", escape = "escape line corner",
}

local STEPS: { { id: string, title: string, role: string?, want: number?, optional: boolean?, help: string } } = {
	{ id = "setup", title = "Which setup", help = "9 switches to your next setup. / removes this one, only when it has no marks at all." },
	{ id = "new", title = "New setup", help = "Stand at the new place and press {save} twice. The other setups stay as they are." },
	{ id = "building", title = "Building lines", role = "building", want = 4, help = "Aim at one end of a wall and press {save}, then at its other end: one line. The next line can start anywhere. Go round the building; openings are closed straight." },
	{ id = "heli", title = "Roof helicopter", role = "heli", want = 1, help = "Stand on the roof where the helicopter waits and press {save}." },
	{ id = "tour", title = "Walk tour", optional = true, help = "{save} starts, walk through the whole building on foot, {save} again: guard spawns and loot spots are spread for you." },
	{ id = "guard", title = "Guard spawns", role = "guard", want = 5, help = "Stand where a guard starts, inside the building, and press {save}." },
	{ id = "loot", title = "Loot spots", role = "loot", want = 1, help = "Stand on a table or floor inside the building where goods lie, and press {save}." },
	{ id = "raider", title = "Raider spawns", role = "raider", want = 5, help = "Stand outside the building where a raider starts and press {save}." },
	{ id = "car", title = "Getaway cars", role = "car", want = 3, help = "Stand where a car parks, face the way it should point, and press {save}. One is enough to play." },
	{ id = "route", title = "Drive the police route", optional = true, help = "Get in a car far away, press {save}, drive the road to the building, {save} again: police spot and road blocks are placed along it." },
	{ id = "police", title = "Police spot", role = "police", want = 1, help = "Stand on a road far from the building, where police cars start, and press {save}. Up to 3." },
	{ id = "roadblock", title = "Road blocks", role = "roadblock", optional = true, help = "Stand in the middle of a road, face along it, press {save}. Up to 10; the menu says how many appear each round." },
	{ id = "spikes", title = "Spike traps", role = "spikes", optional = true, help = "Stand in the middle of a road, face along it, press {save}. Up to 10; the menu says how many appear each round." },
	{ id = "prepzone", title = "Prep zone", role = "prepzone", optional = true, help = "Lines round where guards may go during the prep: {save} at one end, {save} at the other. The next line can start anywhere." },
	{ id = "floor1", title = "Flat block 1", role = "floor1", optional = true, help = "Closes a roof, a floor or a piece of ground: stand on it and mark its corners in order with {save}." },
	{ id = "floor2", title = "Flat block 2", role = "floor2", optional = true, help = "Closes a roof, a floor or a piece of ground: stand on it and mark its corners in order with {save}." },
	{ id = "floor3", title = "Flat block 3", role = "floor3", optional = true, help = "Closes a roof, a floor or a piece of ground: stand on it and mark its corners in order with {save}." },
	{ id = "policezone", title = "Police zone", role = "policezone", optional = true, help = "Corners joined A-B-C and back to A, easiest with map waypoints: police who are in cannot leave. None: 1 km round." },
	{ id = "escape", title = "Escape line", role = "escape", optional = true, help = "Corners joined A-B-C and back to A, easiest with map waypoints: raiders past it got away. None: 1 km round." },
	{ id = "check", title = "What is missing", help = "Problems are listed here and marked in the world. {save} checks again." },
	{ id = "share", title = "Share this setup", help = "{save} writes the setup as text to storage and vise.log. tools/setup_share.py saves it to a file." },
}

-- ---- Pure logic (no game calls) ------------------------------------------------------------------

local function dist(ax: number, ay: number, bx: number, by: number): number
	return math.sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by))
end

local function copy_list(list: any): { Spot }
	local out: { Spot } = {}
	if type(list) == "table" then
		for _, p in list do
			if type(p) == "table" and type(p.x) == "number" and type(p.y) == "number" and type(p.z) == "number" then
				table.insert(out, { x = p.x, y = p.y, z = p.z, h = if type(p.h) == "number" then p.h else nil })
			end
		end
	end
	return out
end

local function copy_marks(src: any): Marks
	local out: Marks = {}
	for _, role in ROLES do
		out[role] = copy_list(if type(src) == "table" then src[role] else nil)
	end
	return out
end

local function total(marks: any): number
	local n = 0
	for _, role in ROLES do
		n += if type(marks[role]) == "table" then #marks[role] else 0
	end
	return n
end

-- The same winding rule and wall slack as the main script's in_outline.
function M.inside(poly: { Spot }, x: number, y: number, slack: number): boolean
	local wind = 0
	for _, e in Mark.edges(poly) do
		if e.kind == "solo" then
			continue
		end
		local a, b = e.a, e.b
		local dx, dy = b.x - a.x, b.y - a.y
		local l2 = dx * dx + dy * dy
		local t = if l2 > 0 then math.clamp(((x - a.x) * dx + (y - a.y) * dy) / l2, 0, 1) else 0
		if slack >= 0 and dist(x, y, a.x + t * dx, a.y + t * dy) <= slack then
			return true
		end
		local cross = dx * (y - a.y) - (x - a.x) * dy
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

local function lowest(list: { Spot }): number
	local z = math.huge
	for _, p in list do
		z = math.min(z, p.z)
	end
	return z
end

local function middle(list: { Spot }): (number, number)
	local x, y = 0.0, 0.0
	for _, p in list do
		x += p.x
		y += p.y
	end
	return x / #list, y / #list
end

-- Where this setup is: the building, else its first spawn or loot mark.
function M.centre(marks: Marks): (number?, number?, number?)
	if Mark.ready(marks.building) then
		local x, y = middle(marks.building)
		return x, y, lowest(marks.building)
	end
	for _, role in { "building", "guard", "loot", "raider", "heli", "car" } do
		local p = marks[role][1]
		if p ~= nil then
			return p.x, p.y, p.z
		end
	end
	return nil, nil, nil
end

-- GTA heading (radians) of the way from a to b: forward is (-sin h, cos h).
function M.heading(ax: number, ay: number, bx: number, by: number): number
	return math.atan2(-(bx - ax), by - ay) % (2 * math.pi)
end

local function apart(a: Spot, b: Spot): number -- a floor up counts for more than a metre sideways
	local dz = (a.z - b.z) * 3.0
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + dz * dz)
end

-- Picks up to `n` of the samples, each as far as it can be from `taken` and the ones picked before.
function M.spread(samples: { Spot }, n: number, taken: { Spot }, gap: number): { Spot }
	local used = table.clone(taken)
	local out: { Spot } = {}
	for _ = 1, n do
		local best: Spot? = nil
		local bestD = -1.0
		for _, s in samples do
			local d = 1e9
			for _, u in used do
				d = math.min(d, apart(s, u))
			end
			if d > bestD then
				best, bestD = s, d
			end
		end
		if best == nil or bestD < gap then
			break
		end
		table.insert(used, best)
		table.insert(out, best)
	end
	return out
end

local function path_length(path: { Spot }): number
	local len = 0.0
	for i = 2, #path do
		len += dist(path[i - 1].x, path[i - 1].y, path[i].x, path[i].y)
	end
	return len
end

-- The point `d` metres along the path, heading the way the path runs there.
function M.along(path: { Spot }, d: number): Spot?
	local run = 0.0
	for i = 2, #path do
		local a, b = path[i - 1], path[i]
		local l = dist(a.x, a.y, b.x, b.y)
		if l > 0 and run + l >= d then
			local t = math.max(d - run, 0) / l
			return { x = a.x + (b.x - a.x) * t, y = a.y + (b.y - a.y) * t, z = a.z + (b.z - a.z) * t, h = M.heading(a.x, a.y, b.x, b.y) }
		end
		run += l
	end
	return nil
end

-- Police spots (where the drive starts, far out) and road blocks (60 and 150 m from the building) on a
-- driven path. (cx, cy) is the building: the path is turned so that it runs towards it.
function M.route(path: { Spot }, cx: number, cy: number): ({ Spot }, { Spot })
	local p = table.clone(path)
	if #p >= 2 and dist(p[1].x, p[1].y, cx, cy) < dist(p[#p].x, p[#p].y, cx, cy) then
		local back: { Spot } = {}
		for i = #p, 1, -1 do
			table.insert(back, p[i])
		end
		p = back
	end
	local len = path_length(p)
	local police: { Spot }, blocks: { Spot } = {}, {}
	if len < 60.0 then
		return police, blocks
	end
	for i = 0, 2 do
		local s = M.along(p, 0.5 + i * 12.0)
		if s ~= nil then
			table.insert(police, s)
		end
	end
	for _, fromEnd in { 60.0, 150.0 } do
		if len - fromEnd > 40.0 then
			local s = M.along(p, len - fromEnd)
			if s ~= nil then
				table.insert(blocks, s)
			end
		end
	end
	return police, blocks
end

-- Everything that is missing or wrong. "error" stops a match, "warn" does not.
function M.check(marks: Marks): { Problem }
	local out: { Problem } = {}
	local function add(level: string, text: string, role: string?, index: number?)
		table.insert(out, { level = level, text = text, role = role, index = index, at = if role ~= nil and index ~= nil then marks[role][index] else nil })
	end
	for _, q in { { "building", 3 }, { "heli", 1 }, { "guard", 5 }, { "loot", 1 }, { "raider", 5 }, { "car", 1 }, { "police", 1 } } do
		local role, want = q[1] :: string, q[2] :: number
		local n = #marks[role]
		if n < want then
			add("error", string.format("too few %ss: %d of %d", NAMES[role], n, want), role)
		end
	end
	if #marks.car > 0 and #marks.car < 3 then
		add("warn", string.format("only %d getaway car(s), 3 is usual", #marks.car), "car")
	end
	for _, role in { "prepzone", "floor1", "floor2", "floor3", "policezone", "escape" } do
		if #marks[role] > 0 and not Mark.ready(marks[role]) then
			add("warn", string.format(if role == "prepzone" then "%s: needs 2 lines or none" else "%s: needs 3 corners or none", NAMES[role]), role, 1)
		end
	end
	for _, role in { "building", "prepzone" } do
		local list = marks[role]
		if Mark.loose(list) and #list % 2 == 1 then
			add("warn", string.format("%s: the last line has no other end yet", role), role, #list)
		end
		for _, e in Mark.edges(list) do
			if e.kind == "solo" and #list > 3 then
				add("warn", string.format("%s: a line stands apart from the others and blocks nobody", role), role, table.find(list, e.a))
			end
		end
	end
	local poly = marks.building
	if #poly >= 3 and not Mark.ready(poly) then
		add("error", "the building needs at least 2 lines", "building", 1)
	elseif #poly >= 3 then
		local area = 0.0
		for _, e in Mark.edges(poly) do
			local a, b = e.a, e.b
			area += (a.x - poly[1].x) * (b.y - poly[1].y) - (b.x - poly[1].x) * (a.y - poly[1].y)
		end
		if math.abs(area) / 2 < 20.0 then
			add("error", "the building outline is too small: mark the lines again", "building", 1)
		end
		for i, p in marks.loot do
			if not M.inside(poly, p.x, p.y, 1.0) then
				add("error", string.format("loot spot %d is outside the building", i), "loot", i)
			end
		end
		for i, p in marks.guard do
			if not M.inside(poly, p.x, p.y, 1.0) then
				add("warn", string.format("guard spawn %d is outside the building", i), "guard", i)
			end
		end
		for i, p in marks.raider do
			if M.inside(poly, p.x, p.y, 0.0) then
				add("warn", string.format("raider spawn %d is inside the building (they are moved out)", i), "raider", i)
			end
		end
		for i, p in marks.police do
			if M.inside(poly, p.x, p.y, 1.0) then
				add("error", string.format("police spot %d is inside the building", i), "police", i)
			end
		end
		if marks.heli[1] ~= nil and not M.inside(poly, marks.heli[1].x, marks.heli[1].y, 1.0) then
			add("warn", "the helicopter spot is not over the building", "heli", 1)
		end
	end
	for i, p in marks.loot do
		for _, role in { "floor1", "floor2", "floor3" } do
			local f = marks[role]
			if #f >= 3 and p.z - lowest(f) >= -1.3 and p.z - lowest(f) <= 1.9 and M.inside(f, p.x, p.y, 0.0) then
				add("error", string.format("loot spot %d is in a flat block", i), "loot", i)
			end
		end
	end
	local hp = marks.heli[1]
	for _, role in { "floor1", "floor2", "floor3" } do
		local f = marks[role]
		if hp ~= nil and #f >= 3 and hp.z - lowest(f) >= -1.3 and hp.z - lowest(f) <= 1.9 and M.inside(f, hp.x, hp.y, 0.0) then
			add("error", "the helicopter stands on a flat block: raiders could not reach it", "heli", 1)
		end
	end
	local cx, cy = M.centre(marks)
	if cx ~= nil and cy ~= nil then
		for _, role in { "policezone", "escape" } do
			if Mark.ready(marks[role]) and not M.inside(marks[role], cx, cy, 0.0) then
				add("error", string.format("the building is outside the %s", if role == "escape" then "escape line" else "police zone"), role, 1)
			end
		end
		for _, role in ROLES do
			local far = if role == "police" or role == "roadblock" or role == "spikes" then 2500.0 elseif role == "policezone" or role == "escape" then 6000.0 else 600.0
			for i, p in marks[role] do
				if dist(p.x, p.y, cx, cy) > far then
					add("error", string.format("%s %d is %.0f m away: from another place?", NAMES[role], i, dist(p.x, p.y, cx, cy)), role, i)
				end
			end
		end
	end
	for _, role in { "guard", "raider", "loot", "car" } do
		local list = marks[role]
		for i = 2, #list do
			for j = 1, i - 1 do
				if apart(list[i], list[j]) < 0.5 then
					add("warn", string.format("%s %d and %d are on the same spot", NAMES[role], j, i), role, i)
				end
			end
		end
	end
	return out
end

local function clean_name(s: any): string
	local n = string.gsub(tostring(s), "[|;\r\n]", " ")
	return if n == "" then "Setup" else string.sub(n, 1, 40)
end

-- One line of text for a setup: THRAXA1|name|0/1|role=x,y,z[,h];...|role=...
function M.encode(setup: Setup): string
	local parts = { "THRAXA1", clean_name(setup.name), if setup.routeHeading then "1" else "0" }
	for _, role in ROLES do
		local spots: { string } = {}
		for _, p in setup.marks[role] or {} do
			local s = string.format("%.2f,%.2f,%.2f", p.x, p.y, p.z)
			local h = p.h
			table.insert(spots, if h ~= nil then s .. string.format(",%.4f", h) else s)
		end
		if #spots > 0 then
			table.insert(parts, role .. "=" .. table.concat(spots, ";"))
		end
	end
	return table.concat(parts, "|")
end

function M.decode(line: string): Setup?
	local parts = string.split(string.gsub(line, "%s+$", ""), "|")
	if parts[1] ~= "THRAXA1" or #parts < 3 then
		return nil
	end
	local marks = copy_marks(nil)
	for i = 4, #parts do
		local role, rest = string.match(parts[i], "^(%w+)=(.+)$")
		if role == nil or rest == nil or marks[role] == nil then
			return nil
		end
		for _, spot in string.split(rest, ";") do
			local v = string.split(spot, ",")
			local x, y, z = tonumber(v[1]), tonumber(v[2]), tonumber(v[3])
			if x == nil or y == nil or z == nil or #marks[role] >= 200 then
				return nil
			end
			table.insert(marks[role], { x = x, y = y, z = z, h = if v[4] ~= nil then tonumber(v[4]) else nil })
		end
	end
	return { name = clean_name(parts[2]), marks = marks, routeHeading = parts[3] == "1" }
end

-- ---- State ----------------------------------------------------------------------------------------

local T: any = nil
local origin = { x = 0.0, y = 0.0, z = 0.0 } -- CFG.MOTEL as the script has it
local store: { current: number, list: { Setup }, pending: number? }? = nil
local readOnly = false -- the stored setups could not be read: never write over them
local loaded = false
local open = false
local step = 1
local held, consumed, tapped = 0.0, false, false
local roleSet, roleBefore = "", ""
local record: { kind: string, path: { Spot } }? = nil
local recT = 0.0
local undo: { { step: string, before: { [string]: { Spot } }, after: string } } = {}
local confirmNew = 0.0
local blips: { number } = {}
local blipSig = ""

local function get(key: string): (boolean, any)
	return pcall(vise.storage.get, key)
end
local function put(key: string, value: any): boolean
	local ok, done = pcall(vise.storage.set, key, value)
	return ok and done ~= false
end

local function say(text: string)
	T.S.roundTag = text
end

local function persist(): boolean
	if readOnly or store == nil then
		return false
	end
	return put("thraxa_setups", store)
end

function M.current(): Setup?
	local s = store
	return if s ~= nil then s.list[s.current] else nil
end

-- The marks in use into the current setup. An all-empty set of marks never replaces a filled setup.
-- (undone: you took the last mark back yourself, so empty is right.)
local function sync(undone: boolean?)
	local cur = M.current()
	if cur == nil or (not undone and total(T.marks) == 0 and total(cur.marks) > 0) then
		return
	end
	local now = copy_marks(T.marks)
	if M.encode({ name = cur.name, marks = now, routeHeading = cur.routeHeading }) ~= M.encode(cur) then
		cur.marks = now
		persist()
	end
end

-- Points the script's base (CFG.MOTEL, changed in place) at the marks in use.
function M.apply()
	if T == nil then
		return
	end
	local x, y, z = M.centre(T.marks)
	if x == nil or y == nil or z == nil then
		return
	end
	local m = T.CFG.MOTEL
	if dist(x, y, origin.x, origin.y) <= M.ORIGIN_KEEP then
		m.x, m.y, m.z = origin.x, origin.y, origin.z
	else
		m.x, m.y, m.z = x, y, if z == 0.0 then 0.01 else z -- 0 would mean "take the player's height"
	end
end

local function live_from(setup: Setup)
	for _, role in ROLES do
		T.marks[role] = copy_list(setup.marks[role])
	end
	put("spawn_marks", T.marks)
end

-- Switch to setup i. "pending" in the store makes a crash between the two writes harmless.
function M.switch(i: number): boolean
	local s = store
	if s == nil or readOnly or s.list[i] == nil or T.S.active then
		return false
	end
	sync()
	put("thraxa_marks_last", copy_marks(T.marks))
	s.pending = i
	if not persist() then
		s.pending = nil
		say("Could not save the setups: not switched")
		return false
	end
	live_from(s.list[i])
	s.current, s.pending = i, nil
	persist()
	undo, record = {}, nil
	M.apply()
	say(string.format("Setup %d of %d: %s", i, #s.list, s.list[i].name))
	T.dbg("build: setup " .. s.list[i].name)
	return true
end

local function free_name(wanted: string): string
	local s = store
	if s == nil then
		return wanted
	end
	local name, k = wanted, 1
	local function used(n: string): boolean
		for _, e in s.list do
			if e.name == n then
				return true
			end
		end
		return false
	end
	while used(name) do
		k += 1
		name = wanted .. " " .. k
	end
	return name
end

function M.new(): boolean
	local s = store
	if s == nil or readOnly or T.S.active then
		return false
	end
	local k = #s.list + 1
	table.insert(s.list, { name = free_name("Setup " .. k), marks = copy_marks(nil), routeHeading = false })
	return M.switch(k)
end

local function take_imports()
	local ok, text = get("thraxa_import")
	local s = store
	if not ok or type(text) ~= "string" or text == "" or s == nil or readOnly then
		return
	end
	local n = 0
	for _, line in string.split(text, "\n") do
		local setup = M.decode(line)
		if setup ~= nil then
			setup.name = free_name(setup.name)
			table.insert(s.list, setup)
			n += 1
		end
	end
	if n > 0 and persist() then
		put("thraxa_import", "")
		say(string.format("%d shared setup(s) added: hold {role} to pick one", n))
		T.dbg(string.format("build: %d setup(s) imported", n))
	end
end

-- First tick: the main script has loaded its marks by now.
local function load_store()
	loaded = true
	local ok, saved = get("thraxa_setups")
	if not ok or (saved ~= nil and (type(saved) ~= "table" or type(saved.list) ~= "table" or #saved.list == 0)) then
		readOnly = true
		T.dbg("build: the stored setups cannot be read; they are left untouched")
		return
	end
	if saved == nil then
		store = { current = 1, list = { { name = "Motel", marks = copy_marks(T.marks), routeHeading = false } } }
		persist()
	else
		local list: { Setup } = {}
		for _, e in saved.list do
			table.insert(list, { name = clean_name(e.name), marks = copy_marks(e.marks), routeHeading = e.routeHeading == true })
		end
		local cur = if type(saved.current) == "number" and list[saved.current] ~= nil then saved.current else 1
		local s = { current = cur, list = list, pending = nil :: number? }
		store = s
		if type(saved.pending) == "number" and list[saved.pending] ~= nil then -- a switch that was cut short
			live_from(list[saved.pending])
			s.current = saved.pending
			persist()
		end
	end
	take_imports()
	M.apply()
end

-- ---- What the main script asks ---------------------------------------------------------------------

function M.is_open(): boolean
	return open
end

-- True once when 8 was tapped with build mode closed (the main script's "next kind of mark").
function M.role_tapped(): boolean
	return tapped
end

function M.place_name(): string
	local cur = M.current()
	return if cur ~= nil then cur.name else "Motel"
end

-- Degrees for police car k when its mark came from a driven route, else nil (nose toward the base).
function M.police_heading(k: number): number?
	local cur = M.current()
	local p = if T ~= nil then T.Icons.spawns.list("police")[k] else nil
	if cur == nil or not cur.routeHeading or p == nil or p.h == nil then
		return nil
	end
	return math.deg(p.h)
end

function M.ready(): (boolean, { string })
	if T == nil then
		return true, {}
	end
	M.apply()
	M.problems = M.check(T.marks)
	if T.Icons.set.want("police") == false then -- guards against raiders: no police spot needed
		for i = #M.problems, 1, -1 do
			if M.problems[i].role == "police" then
				table.remove(M.problems, i)
			end
		end
	end
	local ok, texts = true, {}
	for _, p in M.problems do
		if p.level == "error" then
			ok = false
			table.insert(texts, p.text)
		end
	end
	return ok, texts
end

function M.export(i: number?): string?
	local s = store
	if s == nil or T == nil then
		return nil
	end
	local k = i or s.current
	if k == s.current then
		sync()
	end
	local e = s.list[k]
	if e == nil then
		return nil
	end
	local text = M.encode(e)
	put("thraxa_export", text)
	for at = 1, #text, 800 do
		T.dbg(string.format("SHARE %d %s", at // 800 + 1, string.sub(text, at, at + 799)))
	end
	return text
end

-- ---- Open, close, keys ------------------------------------------------------------------------------

local function drop_blips()
	for _, id in blips do
		T.remove_blip(id)
	end
	blips, blipSig = {}, ""
end

local function set_step(i: number)
	step = (i - 1) % #STEPS + 1
	confirmNew = 0.0
	local d = STEPS[step]
	roleSet = d.role or "heli" -- "heli": no outline preview on steps that mark nothing
	T.set_role(roleSet)
	if d.id == "check" then
		M.ready()
	end
end

function M.open_build()
	if open or T == nil or T.S.active then
		return
	end
	if not loaded then
		load_store()
	end
	open = true
	roleBefore = T.role()
	sync()
	M.apply()
	set_step(step)
	say(if readOnly then "Setups could not be read: marking works, switching is off" else "Build mode open: {role} closes it")
end

function M.close()
	if not open then
		return
	end
	open, record = false, nil
	drop_blips()
	if not T.S.active then
		sync()
		M.apply()
	end
	T.set_role(roleBefore)
	say("Build mode closed: everything is saved")
end

local function signature(roles: { [string]: { Spot } }): string
	local setup: Setup = { name = "u", marks = copy_marks(T.marks) }
	local parts = {}
	for _, role in ROLES do
		if roles[role] ~= nil then
			local text: string = M.encode({ name = "u", marks = { [role] = setup.marks[role] } })
			table.insert(parts, text)
		end
	end
	return table.concat(parts)
end

-- Remembers the lists a change is about to touch, so / can put them back exactly.
local function change(roles: { string }, fn: () -> ())
	local before: { [string]: { Spot } } = {}
	for _, role in roles do
		before[role] = copy_list(T.marks[role])
	end
	fn()
	table.insert(undo, { step = STEPS[step].id, before = before, after = signature(before) })
	M.apply()
	sync()
end

local function take_back()
	local d = STEPS[step]
	local top = undo[#undo]
	if top ~= nil and top.step == d.id and top.after == signature(top.before) then
		table.remove(undo)
		for role, list in top.before do
			T.marks[role] = list
		end
		say("Undone: " .. d.title)
	elseif d.role ~= nil and #T.marks[d.role] > 0 then
		table.remove(T.marks[d.role])
		say(string.format("Took back the last %s (%d left)", NAMES[d.role], #T.marks[d.role]))
	else
		say("Nothing to undo on this step")
		return
	end
	put("spawn_marks", T.marks)
	M.apply()
	sync(true)
end

local function here(): Spot?
	local me = T.player_ped()
	if me == nil then
		return nil
	end
	local x, y, z = T.coords(me)
	if x == nil then
		return nil
	end
	return { x = x, y = y, z = z }
end

-- The walk is over: loot spots far from the door, guard spawns spread over the rest. Only adds.
function M.finish_tour(path: { Spot }): (number, number)
	local marks = T.marks
	local inside: { Spot } = {}
	for _, p in path do
		if not Mark.ready(marks.building) or M.inside(marks.building, p.x, p.y, -0.0) then
			table.insert(inside, p)
		end
	end
	if #inside == 0 then
		return 0, 0
	end
	local loot: { Spot }, guards: { Spot } = {}, {}
	local door: { Spot } = { path[1] }
	for _, p in marks.loot do
		table.insert(door, p)
	end
	change({ "loot", "guard" }, function()
		loot = M.spread(inside, math.max(0, 4 - #marks.loot), door, 4.0)
		for _, p in loot do
			table.insert(marks.loot, p)
		end
		local taken = table.clone(marks.loot)
		for _, p in marks.guard do
			table.insert(taken, p)
		end
		guards = M.spread(inside, math.max(0, 5 - #marks.guard), taken, 1.5)
		for _, p in guards do
			table.insert(marks.guard, p)
		end
		put("spawn_marks", marks)
	end)
	return #guards, #loot
end

-- The drive is over. Only adds: police spots when there are none, road blocks up to two.
function M.finish_route(path: { Spot }): (number, number)
	local marks = T.marks
	local cx, cy = M.centre(marks)
	if cx == nil or cy == nil then
		return 0, 0
	end
	local police, blocks = M.route(path, cx, cy)
	local np, nb = 0, 0
	change({ "police", "roadblock" }, function()
		if #marks.police == 0 then
			for _, p in police do
				table.insert(marks.police, p)
				np += 1
			end
			local cur = M.current()
			if cur ~= nil and np > 0 then
				cur.routeHeading = true
				persist()
			end
		end
		for _, p in blocks do
			if #marks.roadblock < 2 then
				table.insert(marks.roadblock, p)
				nb += 1
			end
		end
		put("spawn_marks", marks)
	end)
	return np, nb
end

local function press_mark()
	local d = STEPS[step]
	local s = store
	if d.id == "setup" then
		if s ~= nil and not readOnly then
			if #s.list == 1 then
				say("Only one setup so far: make another on the next step ({stop})")
			else
				M.switch(s.current % #s.list + 1)
			end
		end
	elseif d.id == "new" then
		if T.S.clock < confirmNew then
			confirmNew = 0.0
			if M.new() then
				set_step(3) -- the building
			end
		else
			confirmNew = T.S.clock + 4.0
			say("Press {save} again to start a new empty setup")
		end
	elseif d.id == "tour" or d.id == "route" then
		local r = record
		if r == nil then
			local p = here()
			if p ~= nil then
				if d.id == "tour" and T.player_vehicle() ~= nil then
					say("Get out of the car for the walk tour")
				elseif d.id == "route" and M.centre(T.marks) == nil then
					say("Mark the building first, so the route knows where it ends")
				else
					record = { kind = d.id, path = { p } }
					say("Recording: {save} again to finish, {undo} to cancel")
				end
			end
		else
			record = nil
			if r.kind == "tour" then
				local g, l = M.finish_tour(r.path)
				say(if g + l > 0 then string.format("Added %d guard spawns and %d loot spots ({undo} undoes)", g, l)
					else "Nothing added: you already have 5 guards and 4 loot spots, or the walk was too short or outside")
			else
				local np, nb = M.finish_route(r.path)
				say(if np + nb > 0 then string.format("Added %d police spots and %d road blocks ({undo} undoes). Check they are not where police drive", np, nb)
					else "Nothing added: drive at least 60 m, or clear the old police spot and road blocks first")
			end
		end
	elseif d.id == "check" then
		M.ready()
		say("Checked again")
	elseif d.id == "share" then
		say(if M.export() ~= nil then "Written to storage and vise.log: run tools/setup_share.py" else "Could not export")
	elseif d.role ~= nil then
		T.set_role(d.role)
		change({ d.role }, T.mark_here)
	end
end

local function press_undo()
	local d = STEPS[step]
	local s = store
	if record ~= nil then
		record = nil
		say("Recording cancelled, nothing changed")
	elseif d.id == "setup" then
		if s ~= nil and not readOnly and #s.list > 1 and total(T.marks) == 0 and total(s.list[s.current].marks) == 0 then
			local gone = s.current
			if M.switch(if gone == 1 then 2 else gone - 1) then
				table.remove(s.list, gone)
				if s.current > gone then
					s.current -= 1
				end
				persist()
				say("Empty setup removed")
			end
		else
			say("Only a setup without any marks can be removed here")
		end
	else
		take_back()
	end
end

-- ---- Frame ------------------------------------------------------------------------------------------

local function record_tick(dt: number)
	local r = record
	if r == nil then
		return
	end
	recT += dt
	if recT < 0.2 then
		return
	end
	recT = 0.0
	local p = here()
	if p == nil or (r.kind == "tour" and T.player_vehicle() ~= nil) then
		return
	end
	local last = r.path[#r.path]
	local d = dist(p.x, p.y, last.x, last.y)
	local min = if r.kind == "tour" then 1.5 else 6.0
	if (d >= min or math.abs(p.z - last.z) >= 1.0) and d < 100.0 and #r.path < 2000 then
		p.h = M.heading(last.x, last.y, p.x, p.y)
		table.insert(r.path, p)
	end
end

-- The marks of the step in the world and on the map (outlines are drawn by the main script).
local function show_marks()
	local d = STEPS[step]
	local dd = T.Icons.dd
	local points: { { at: Spot, label: string, colour: string } } = {}
	if d.role ~= nil and not OUTLINE[d.role] then
		for i, p in T.marks[d.role] do
			table.insert(points, { at = p, label = NAMES[d.role] .. " " .. i, colour = "green" })
		end
	elseif d.id == "check" then
		for i, q in M.problems do
			local at = q.at
			if at ~= nil and #points < 20 then
				table.insert(points, { at = at, label = i .. ": " .. q.text, colour = if q.level == "error" then "red" else "orange" })
			end
		end
	end
	local r = record
	if r ~= nil then
		for i = 2, #r.path do
			local a, b = r.path[i - 1], r.path[i]
			pcall(dd.line, { a.x, a.y, a.z - 0.9 }, { b.x, b.y, b.z - 0.9 }, { color = "cyan", thickness = 2 })
		end
	end
	local sig = d.id
	for _, q in points do
		local p = q.at
		sig ..= string.format(";%.1f,%.1f", p.x, p.y)
		pcall(dd.line, { p.x, p.y, p.z - 0.9 }, { p.x, p.y, p.z + 1.2 }, { color = q.colour, thickness = 3 })
		pcall(dd.text, { p.x, p.y, p.z + 1.5 }, q.label, { color = q.colour })
	end
	if sig ~= blipSig then
		drop_blips()
		blipSig = sig
		for _, q in points do
			local id = T.add_blip_at(q.at.x, q.at.y, q.at.z, if q.colour == "green" then 0x0490DEB3 else 0x333FC632, 0.7, nil) -- the game's colour hashes (COL)
			if id ~= nil then
				table.insert(blips, id)
			end
		end
	end
end

-- The keys of build mode by name, for tests ("open", "7", "0", "9", "/", "close").
function M.press(what: string): { string }
	if what == "open" then
		M.open_build()
	elseif what == "close" then
		M.close()
	elseif open and not T.S.active then
		if what == "7" or what == "0" then
			record = nil
			set_step(step + (if what == "0" then 1 else -1))
		elseif what == "9" then
			press_mark()
		elseif what == "/" then
			press_undo()
		end
	end
	return M.lines()
end

function M.tick(dt: number)
	if T == nil then
		return
	end
	if not loaded then
		load_store()
	end
	tapped = false
	local keys = T.Icons.keys
	if keys.down("role") then
		held += dt
		if not open and not consumed and held >= M.HOLD and not T.S.active then
			consumed = true
			M.open_build()
		end
	else
		if held > 0.0 and not consumed then
			if open then
				M.close()
			else
				tapped = true
			end
		end
		held, consumed = 0.0, false
	end
	if not open then
		return
	end
	if T.S.active then
		M.close()
		return
	end
	-- The main script changed the kind of mark itself (Y held for a shot): follow it.
	local role = T.role()
	if role ~= roleSet then
		for i, d in STEPS do
			if d.role == role then
				set_step(i)
				break
			end
		end
	end
	if keys.tap("start") then
		record = nil
		set_step(step - 1)
	elseif keys.tap("stop") then
		record = nil
		set_step(step + 1)
	elseif keys.tap("save") then
		press_mark()
	elseif keys.tap("undo") then
		press_undo()
	end
	record_tick(dt)
	show_marks()
end

local function wrap(out: { string }, text: string)
	local line = ""
	for word in string.gmatch(text, "%S+") do
		if #line + #word + 1 > 80 and line ~= "" then
			table.insert(out, line)
			line = word
		else
			line = if line == "" then word else line .. " " .. word
		end
	end
	if line ~= "" then
		table.insert(out, line)
	end
end

function M.lines(): { string }
	local d = STEPS[step]
	local s = store
	local out = {
		string.format("BUILD MODE — %s%s", M.place_name(), if s ~= nil then string.format(" (setup %d of %d)", s.current, #s.list) else ""),
		string.format("Step %d of %d: %s%s", step, #STEPS, d.title, if d.optional then " (optional)" else ""),
	}
	if d.role ~= nil then
		local n = #T.marks[d.role]
		local want = d.want
		table.insert(out, if want == nil then string.format("Marked: %d", n)
			else string.format("Marked: %d of %d%s", n, want, if n >= want then " — enough" else ""))
	end
	local r = record
	if r ~= nil then
		table.insert(out, string.format("RECORDING: %d points, %.0f m — {save} finishes, {undo} cancels", #r.path, path_length(r.path)))
	end
	wrap(out, d.help)
	if d.id == "check" then
		if #M.problems == 0 then
			table.insert(out, "Nothing is missing: this setup is ready to play")
		end
		for i, q in M.problems do
			if i > 8 then
				table.insert(out, string.format("... and %d more", #M.problems - 8))
				break
			end
			wrap(out, string.format("%d: %s%s", i, if q.level == "error" then "" else "(may be fine) ", q.text))
		end
	end
	table.insert(out, "{start} back | {stop} next | {save} mark here | {undo} undo | {role} close | {menu} menu")
	table.insert(out, T.S.roundTag or "")
	return out
end

-- Screen callback only.
function M.draw()
	if T == nil or not open then
		return
	end
	local _, vh = vise.ui.viewport_size()
	local k = vh / 1080.0
	local lines = M.lines()
	vise.ui.draw_rect(327 * k, 99 * k, 720 * k, (#lines * 22 + 12) * k, 0.03, 0.04, 0.05, 0.82, 8 * k)
	for i, text in lines do
		vise.ui.draw_text(335 * k, (105 + (i - 1) * 22) * k, T.Icons.keys.text(text), 255, 255, 255, 255)
	end
end

-- T: helpers from the main script: S, CFG, marks, dbg, coords, player_ped, player_vehicle,
-- add_blip_at, remove_blip, Icons (dd, keys), role(), set_role(role), mark_here().
function M.init(helpers: any)
	T = helpers
	local m = T.CFG.MOTEL
	origin = { x = m.x, y = m.y, z = m.z }
	-- Today's marks, as stored, before anything here can change them. Written once.
	local okb, backup = get("thraxa_marks_backup")
	local okm, saved = get("spawn_marks")
	if okb and backup == nil and okm and type(saved) == "table" then
		put("thraxa_marks_backup", saved)
	end
end

function M.unload()
	if T ~= nil then
		M.close()
		drop_blips()
	end
end

-- Pure checks: no player, no storage, nothing changed.
function M.test(): { { ok: boolean, text: string } }
	local out: { { ok: boolean, text: string } } = {}
	local function is(ok: boolean, text: string)
		table.insert(out, { ok = ok, text = "build: " .. text })
	end
	local function at(x: number, y: number, z: number?): Spot
		return { x = x, y = y, z = z or 0.0 }
	end
	local box = { at(0, 0), at(20, 0), at(20, 20), at(0, 20) }
	is(M.inside(box, 10, 10, 0) and not M.inside(box, 25, 10, 0.5) and M.inside(box, 20.3, 10, 0.5), "inside, outside and wall slack")
	is(math.abs(M.heading(0, 0, 0, 5)) < 0.001 and math.abs(M.heading(0, 0, -5, 0) - math.pi / 2) < 0.001, "headings: north 0, west a quarter turn")
	local walk: { Spot } = {}
	for x = 1, 19, 2 do
		for y = 1, 19, 2 do
			table.insert(walk, at(x, y))
		end
	end
	local five = M.spread(walk, 5, { at(1, 1) }, 3.0)
	local near = 1e9
	for i = 1, #five do
		for j = 1, i - 1 do
			near = math.min(near, dist(five[i].x, five[i].y, five[j].x, five[j].y))
		end
	end
	is(#five == 5 and near >= 7.0, string.format("spread: %d spots, nearest two %.1f m apart", #five, near))
	local police, blocks = M.route({ at(0, 0), at(0, 100), at(0, 300) }, 0, 320)
	is(#police == 3 and #blocks == 2 and police[1].y < 1 and math.abs(blocks[1].y - 240) < 0.1, "route: police at the far end, blocks 60 and 150 m out")
	police = M.route({ at(0, 300), at(0, 0) }, 0, 320)
	is(police[1] ~= nil and police[1].y < 1 and math.abs(police[1].h or 9) < 0.001, "route driven backwards is turned toward the building")
	local marks = copy_marks(nil)
	marks.building = box
	marks.loot = { at(40, 10) }
	local found, few = false, 0
	for _, p in M.check(marks) do
		found = found or (p.text == "loot spot 1 is outside the building" and p.level == "error")
		few += if string.sub(p.text, 1, 7) == "too few" then 1 else 0
	end
	is(found and few == 5, "check: loot outside and five kinds missing")
	marks.guard = { { x = 1.5, y = 2.25, z = 3.0, h = 1.5 } }
	local back = M.decode(M.encode({ name = "A|b;c", marks = marks, routeHeading = true }))
	is(back ~= nil and back.name == "A b c" and back.routeHeading == true and #back.marks.building == 4 and back.marks.guard[1].h == 1.5, "share text goes there and back")
	marks.building = Mark.to_lines({ at(20, 0), at(0, 0), at(0, 20), at(20, 20) })
	back = M.decode(M.encode({ name = "l", marks = marks }))
	is(back ~= nil and Mark.loose(back.marks.building) and M.inside(back.marks.building, 10, 10, 0) and not M.inside(back.marks.building, 25, 10, 0.5), "loose lines survive the share text and have an inside")
	is(M.decode("hello") == nil and M.decode("THRAXA1|x|0|guard=1,2") == nil, "broken share text is refused")
	return out
end

return M
