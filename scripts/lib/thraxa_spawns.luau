--!strict
-- The spawn selector: before each prep everyone has a few seconds to pick one of the marked spots; who does
-- not pick gets a random one. Police also pick where the road blocks and spike traps go. It also holds
-- which marks count this round: more may be marked than the menu lets appear. Lives in scripts\lib\.
-- The page is drawn by thraxa_menu.luau, the map beside it by M.draw_map.
local M = {}

type Spot = { x: number, y: number, z: number, h: number? }
type Row = { label: string, value: (() -> string)?, step: ((number) -> ())?, act: (() -> ())?, help: string? }

M.CAP = 10 -- spots you can mark of each kind
M.skip = false -- a test match: no selector (the tests expect everyone on their own number)
M.force = false -- tools: show it in a test match too
M.log = {} :: { string }

local TEAMS = { "raider", "guard", "police" }
local LIMIT: { [string]: string } = { car = "RAIDER_CARS", roadblock = "ROADBLOCKS", spikes = "SPIKE_TRAPS" } -- kind -> its limit in CFG
local NAME: { [string]: string } = { roadblock = "Road block", spikes = "Spike trap" }

local T: any = nil
local plan: { [string]: { Spot } } = {} -- kind -> this round's spots in order; nothing here: as marked
local picks: { [string]: { [number]: number } } = {} -- kind -> place in the plan -> mark number
local left = 0.0
local on = false
local mapOf = "" -- the kind of the row you are on
local mapPick = 0

-- ---- pure ------------------------------------------------------------------------------------------

-- An order of 1..n, at most `limit` long: the picked marks at their places, the rest at random.
function M.order(n: number, limit: number, want: { [number]: number }, rnd: (number, number) -> number): { number }
	local len = math.min(n, limit)
	local out: { [number]: number } = {}
	local used: { [number]: boolean } = {}
	for place = 1, len do
		local i = want[place]
		if i ~= nil and i >= 1 and i <= n and not used[i] then
			out[place], used[i] = i, true
		end
	end
	local rest = {}
	for i = 1, n do
		if not used[i] then
			table.insert(rest, i)
		end
	end
	for place = 1, len do
		if out[place] == nil then
			out[place] = table.remove(rest, rnd(1, #rest)) :: number
		end
	end
	return out
end

-- The next choice of a row: 0 (random), 1 .. n, without those another row has.
function M.next(now: number, dir: number, n: number, taken: { [number]: boolean }): number
	local i = now
	for _ = 1, n + 1 do
		i = (i + dir) % (n + 1)
		if i == 0 or not taken[i] then
			return i
		end
	end
	return 0
end

-- ---- this round's spots ------------------------------------------------------------------------------

local function plain(): boolean -- the self-test and the loot test
	return T == nil or T.Icons.x.forced == true or T.S.lootTest == true
end

function M.list(role: string): { Spot }
	return plan[role] or (if T ~= nil then T.marks[role] else {})
end

local function limit_of(role: string): number
	local key = LIMIT[role]
	return if key ~= nil then T.CFG[key] else math.huge
end

local function make(role: string)
	local src: { Spot } = T.marks[role]
	local out: { Spot } = {}
	local order = M.order(#src, limit_of(role), picks[role] or {}, math.random)
	for place, i in order do
		out[place] = src[i]
	end
	plan[role] = out
	T.dbg(string.format("spawns: %s spots %s%s", role, table.concat(order, " "), if next(picks[role] or {}) ~= nil then " (picked)" else ""))
end

local function seconds(): number
	local set = T.Icons.set
	if plain() then
		return 0
	elseif M.skip and not M.force then
		local o = set.override
		return if o ~= nil and o.pick_time ~= nil then o.pick_time else 0
	end
	return set.get("pick_time")
end

function M.choosing(): boolean
	return on
end
function M.left(): number?
	return if on then left else nil
end
-- True when this round's starting places came from the selector (then the prep has no second pick).
function M.used(): boolean
	return plan.raider ~= nil
end

-- At the start of a round, before anyone is placed. True: wait until M.choosing() is false.
function M.begin(): boolean
	plan, picks, on = {}, {}, false
	if plain() then
		return false
	end
	left = seconds() + 0.0
	on = left > 0.0 and T.me_bot() ~= nil
	for role in LIMIT do
		if #T.marks[role] > limit_of(role) then
			make(role)
		end
	end
	if on then
		for _, role in TEAMS do
			make(role)
		end
		T.dbg(string.format("spawns: selector for %d s", left))
		T.Icons.menu.open()
	end
	return on
end

-- Where you stand in your team's list: police share cars, so theirs is the car's number.
local function my_place(b: any): (string, number)
	local role = T.bot_role(b)
	local n = math.max(#T.marks[role], 1)
	return role, ((if role == "police" then T.car_of(b.idx) else b.idx) - 1) % n + 1
end

local function finish()
	on = false
	for role in picks do
		make(role)
	end
	M.apply()
	T.dbg("spawns: selector closed")
end
M.apply = function() end -- set by the main script: everyone gets their place

function M.tick(dt: number)
	if T == nil then
		return
	end
	if not T.S.active then
		M.skip, on, plan = false, false, {}
		return
	end
	if not on then
		return
	end
	left -= dt
	if left <= 0.0 then
		finish()
	end
end

-- ---- the page ---------------------------------------------------------------------------------------

function M.title(): string
	local b = T.me_bot()
	return if b == nil then "PICK YOUR SPAWN" else "PICK YOUR SPAWN: " .. string.upper(T.bot_role(b))
end

local function pick_row(label: string, role: string, place: number, help: string): Row
	local n = #T.marks[role]
	return {
		label = label,
		help = help,
		value = function(): string
			local i = picks[role] and picks[role][place]
			return if i == nil then "Random" else string.format("Spot %d of %d", i, n)
		end,
		step = function(dir: number)
			local taken = {}
			for p, i in picks[role] or {} do
				if p ~= place then
					taken[i] = true
				end
			end
			picks[role] = picks[role] or {}
			local i = M.next(picks[role][place] or 0, dir, n, taken)
			picks[role][place] = if i == 0 then nil else i
		end,
	}
end

local function note_row(label: string, text: string, help: string): Row
	local function value(): string
		return text
	end
	return { label = label, help = help, value = value }
end

function M.rows(): { Row }
	local out: { Row } = {}
	local b = T.me_bot()
	if b == nil then
		return out
	end
	local role, place = my_place(b)
	if #T.marks[role] > 0 then
		table.insert(out, pick_row("Your spawn", role, place, "Left and right: the marked spots. Random: the round decides."))
	else
		table.insert(out, note_row("Your spawn", "none marked", "Mark spots for this side first (build mode)."))
	end
	if role == "police" then
		for _, kind in { "roadblock", "spikes" } do
			local n = math.min(#T.marks[kind], limit_of(kind))
			for k = 1, n do
				table.insert(out, pick_row(NAME[kind] .. " " .. k, kind, k, "Where it stands this round."))
			end
			if n == 0 then
				local why = if limit_of(kind) == 0 then "off in the menu" else "none marked"
				table.insert(out, note_row(NAME[kind] .. "s", why, "Mark spots for them before the match (build mode)."))
			end
		end
	end
	table.insert(out, { label = "Ready", help = "Start the prep now.", act = function()
		left = 0.0
	end })
	return out
end

-- The menu tells which row you are on: the map shows its kind of spots.
function M.focus(label: string)
	local b = T.me_bot()
	if b == nil then
		return
	end
	local role, place = my_place(b)
	for kind, name in NAME do
		local k = string.match(label, "^" .. name .. " (%d+)$")
		if k ~= nil then
			role, place = kind, tonumber(k) :: number
		end
	end
	mapOf, mapPick = role, picks[role] and picks[role][place] or 0
end

-- Screen callback only: seen from above, north up. The building in pink, the spots with their numbers.
function M.draw_map(ui: any, x: number, y: number, size: number, k: number)
	local spots: { Spot } = T.marks[mapOf] or {}
	local lines = {}
	local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
	local function grow(px: number, py: number)
		x0, y0, x1, y1 = math.min(x0, px), math.min(y0, py), math.max(x1, px), math.max(y1, py)
	end
	for _, e in T.Icons.mark.edges(T.marks.building) do
		if e.kind ~= "solo" then
			table.insert(lines, e)
			grow(e.a.x, e.a.y)
			grow(e.b.x, e.b.y)
		end
	end
	for _, p in spots do
		grow(p.x, p.y)
	end
	ui.draw_rect(x, y, size, size, 0.03, 0.04, 0.05, 0.93, 10 * k)
	if x0 == math.huge then
		return
	end
	local span = math.max(x1 - x0, y1 - y0, 20.0)
	local s = (size - 70 * k) / span
	local cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
	local function at(px: number, py: number): (number, number)
		return x + size / 2 + (px - cx) * s, y + size / 2 - (py - cy) * s
	end
	for _, e in lines do
		local ax, ay = at(e.a.x, e.a.y)
		local bx, by = at(e.b.x, e.b.y)
		ui.draw_line(ax, ay, bx, by, 1.0, 0.35, 0.65, 1, 2.5 * k)
	end
	local order: { number } = {}
	for i in spots do
		if i ~= mapPick then
			table.insert(order, i)
		end
	end
	if spots[mapPick] ~= nil then
		table.insert(order, mapPick) -- yours on top
	end
	for _, i in order do
		local px, py = at(spots[i].x, spots[i].y)
		local mine = i == mapPick
		local r = (if mine then 13 else 10) * k
		ui.draw_rect(px - r, py - r, 2 * r, 2 * r, if mine then 1.0 else 0.16, if mine then 0.82 else 0.2, if mine then 0.16 else 0.24, 1, r)
		local c = if mine then 0.0 else 1.0
		ui.draw_text(px - (if i > 9 then 8 else 4) * k, py - 8 * k, tostring(i), c, c, c, 1)
	end
	ui.draw_text(x + 14 * k, y + 10 * k, "N up", 0.67, 0.69, 0.71, 1)
end

function M.init(t: any)
	T = t
end

-- Pure checks: no game calls.
function M.test(): { { any } }
	local out: { { any } } = {}
	local function first(a: number, _b: number): number
		return a
	end
	local o = M.order(5, math.huge, { [2] = 4 }, first)
	table.insert(out, { #o == 5 and o[2] == 4 and o[1] == 1 and o[3] == 2 and o[5] == 5, "spawns: your pick at your place, all others once" })
	o = M.order(6, 2, {}, function(_a: number, b: number): number
		return b
	end)
	table.insert(out, { #o == 2 and o[1] == 6 and o[2] == 5, "spawns: more marked than allowed" })
	o = M.order(3, 2, { [1] = 3, [2] = 3 }, first)
	table.insert(out, { o[1] == 3 and o[2] == 1, "spawns: one spot is never used twice" })
	table.insert(out, { #M.order(0, 2, {}, first) == 0 and #M.order(3, 0, { [1] = 1 }, first) == 0, "spawns: none marked, none allowed" })
	table.insert(out, { M.next(0, 1, 3, { [1] = true }) == 2 and M.next(3, 1, 3, {}) == 0 and M.next(0, -1, 3, {}) == 3 and M.next(1, 1, 2, { [2] = true }) == 0, "spawns: next spot" })
	return out
end

return M
