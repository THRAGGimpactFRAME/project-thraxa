--!strict
-- The test list: 28 tests, A to Z, then AA and AB. Each one sets up its own match, puts you at the right spot, says what
-- to do and keeps your mark (Good, Buggy, Needs extra features) with your words. Lives in scripts\lib\.
-- Its rows are drawn by thraxa_menu.luau. Your match settings and marks are never changed.
local L = {}

type Test = {
	id: string, title: string, how: { string }, good: string,
	side: string?, -- the match it needs: "guard", "raider", "police", "loot" (you alone at the goods); nil: none
	set: { [string]: any }?, -- match settings for this test only
	at: string?, -- where you are put: a kind of mark, "inside", "door"
	zone: { string }?, -- test corners, only where you marked none yourself
	act: string?, -- sent once you stand there (a command of thraxa_lab.luau, or "mate")
}
type Row = { label: string, value: (() -> string)?, step: ((number) -> ())?, act: (() -> ())?, help: string? }

local QUIET = { pick_time = 0, practice = 2, prep_time = 5, police_delay = 300, markers = true } :: { [string]: any }
local function calm(more: { [string]: any }): { [string]: any }
	local out = table.clone(QUIET)
	for k, v in more do
		out[k] = v
	end
	return out
end

L.TESTS = {
	{ id = "A", title = "The menu", how = { "Close this with Backspace, open it with {menu}.", "Go through all the pages and change a setting, then put it back." },
		good = "Every key works and the text is easy to read." },
	{ id = "B", title = "Change a hotkey", how = { "Menu > Hotkeys: pick one, press Enter, hold one or two new keys.", "Try it, then choose \"All hotkeys back to default\"." },
		good = "The new hotkey works and nothing else reacts to it." },
	{ id = "C", title = "Start your own match", how = { "Menu > Custom match: pick a side, turn Police off, then", "START THE MATCH. Turn Police on again afterwards." },
		good = "You are on the side you picked and there are no police." },
	{ id = "D", title = "Prep countdown", side = "guard", set = calm({ prep_time = 40 }), how = { "Look at the top middle of the screen until the prep is over." },
		good = "White, bold, slanted, outlined text counts down to 0:00." },
	{ id = "E", title = "Loadout during prep", side = "raider", set = calm({ prep_time = 180 }), how = { "Press {menu}: pick a weapon and a pistol, change their parts.", "Hand the suppressor to a teammate and take it back.", "Hold {stop} to end the match, then look at your own guns." },
		good = "One raider has a suppressor. Afterwards your guns are as before." },
	{ id = "F", title = "Barricades", side = "guard", set = calm({ prep_time = 180 }), how = { "Press {save} in front of doors, three times.", "Walk against each one. {menu}: hand your demo pack to a teammate." },
		good = "Three barricades stand where you wanted and block the way." },
	{ id = "G", title = "Guards: prep zone", side = "guard", set = calm({ prep_time = 120 }), zone = { "prepzone 35" }, how = { "Leave the building and walk on until you reach the pink wall.", "Try to go through it." },
		good = "You move freely up to the wall and are put back behind it." },
	{ id = "H", title = "Guards: after the prep", side = "guard", set = calm({ prep_time = 25 }), zone = { "prepzone 35" }, how = { "Go outside, wait until the prep is over,", "then try to leave the building again." },
		good = "You are put inside when it ends, and can't walk out." },
	{ id = "I", title = "Raiders: no entry in prep", side = "raider", set = calm({ prep_time = 60 }), at = "raider", how = { "Try to get in before the countdown ends, then once more after it." },
		good = "Closed during the prep, open afterwards." },
	{ id = "J", title = "Raiders: locked in", side = "raider", set = calm({}), at = "inside", how = { "Try to leave the building through a door and a window." },
		good = "You can't get out while a guard is alive." },
	{ id = "K", title = "Flat block on the roof", side = "raider", set = calm({}), at = "inside", zone = { "floor1 5" }, how = { "The roof is closed in this test. Go up to it", "and look for the pink surface." },
		good = "\"Closed area\" shows and you are moved off the roof." },
	{ id = "L", title = "Loot: first bag", side = "loot", how = { "Hold F at the drugs and watch the money at the pickup.", "Fill one bag." },
		good = "The bag counts up and is full at $20,000." },
	{ id = "M", title = "Loot: second bag", side = "loot", how = { "Fill the first bag, then keep looting until nothing goes in." },
		good = "A second bag appears in your left hand; both end at $40,000." },
	{ id = "N", title = "Markers", side = "raider", set = calm({ markers = false }), at = "raider", how = { "Look at the building from outside, then at the small map." },
		good = "Loot and teammates show through walls. Guards are not on the map." },
	{ id = "O", title = "Escape on foot", side = "raider", set = calm({}), at = "raider", zone = { "escape 60" }, act = "guards-dead", how = { "The guards count as dead. Walk away from the building,", "through the green wall." },
		good = "Past the green line you have escaped." },
	{ id = "P", title = "Escape by helicopter", side = "raider", set = calm({}), at = "inside", act = "guards-dead", how = { "The guards count as dead. Go up to the roof", "and get to the helicopter." },
		good = "The helicopter is there and reaching it is an escape." },
	{ id = "Q", title = "Getaway car", side = "raider", set = calm({}), at = "car", act = "guards-dead", how = { "Get in a raider car, drive a round, get out with F or Triangle." },
		good = "The car stands level, drives well and lets you out." },
	{ id = "R", title = "A real fight", side = "raider", set = calm({ practice = 0, prep_time = 10, police_delay = 60 }), at = "raider", how = { "Bots shoot here. Turn God Mode off in Kerosene if you want", "to be hurt. Fight the guards." },
		good = "Hits count and nothing strange happens." },
	{ id = "S", title = "Revive a teammate", side = "raider", set = calm({}), at = "raider", act = "mate", how = { "A teammate next to you is knocked down.", "Hold {revive} next to them for 5 seconds." },
		good = "Yellow marker, a bar fills, and they stand up." },
	{ id = "T", title = "You are knocked down", side = "raider", set = calm({ knockdown_me = true }), at = "raider", act = "hp 20", how = { "You are hurt on purpose (God Mode must be off).", "Wait for a teammate to help you." },
		good = "You lie down, can't shoot, and are helped up." },
	{ id = "U", title = "Police countdown", side = "raider", set = calm({ police_delay = 30 }), at = "raider", act = "hit", how = { "The first hit has just been counted.", "Watch the top middle, then look for police cars." },
		good = "POLICE IN counts down, POLICE DISPATCHED shows, cars come." },
	{ id = "V", title = "Play the police", side = "police-now", set = calm({}), how = { "Drive your police car to the building with the siren on." },
		good = "The car works, blue dots show the police, you can walk in." },
	{ id = "W", title = "Arrest someone", side = "police-now", set = calm({}), at = "inside", act = "beside", how = { "Someone next to you is knocked down.", "Hold {revive} for 3 seconds." },
		good = "They are out and the police get $5,000." },
	{ id = "X", title = "Doors", side = "raider", set = calm({}), at = "door", how = { "Try the doors on every floor, also those that used to be shut." },
		good = "Every door opens or can be passed." },
	{ id = "Y", title = "Mark your own zones", how = { "Hold {role} for build mode. {stop} next step, {start} back.", "{save} marks, {undo} takes back. Try building lines (A-B, C-D),", "a flat block, the police zone and the escape line." },
		good = "Lines don't join up, but police zone and escape line do." },
	{ id = "Z", title = "Round report", side = "raider", set = calm({ rounds = 2 }), at = "raider", how = { "Press {stop} once to end the round and read the report.", "Wait for round 2." },
		good = "The report makes sense and you swap sides." },
	{ id = "AA", title = "Spawn selector", side = "raider", set = calm({ pick_time = 40, prep_time = 60 }), how = { "A page opens before the prep: pick a spot, then Ready.", "Do this test again and let the time run out: a random spot." },
		good = "You start on the spot you picked and the clock counts down." },
	{ id = "AB", title = "Police pick road blocks", side = "police", set = calm({ pick_time = 40, prep_time = 5, police_delay = 5 }), how = { "First mark 3 road blocks and 3 spike traps (build mode).", "Start this test again, pick the spots, press Ready.", "Go and look which ones are there." },
		good = "Only the spots you picked have police cars and spikes." },
} :: { Test }

L.MARKS = { "Good", "Buggy", "Needs extra features" }
local STORE = "thraxa_testlist"
local MAX_NOTE = 220

local T: any = nil
L.cur = nil :: number? -- the test you are at
L.typing = false
local marked: { [string]: { m: number, t: string } } = {}
local step: { t: number, phase: string, wait: number, car: boolean? }? = nil
local zones: { string } = {} -- test corners put down for this test
local list = false -- the menu shows the whole list although a test is open
local shift = false

local function save()
	pcall(vise.storage.set, STORE, marked)
end

local function test(): Test?
	return if L.cur ~= nil then L.TESTS[L.cur] else nil
end

function L.count(): (number, number)
	local n = 0
	for _, t in L.TESTS do
		if marked[t.id] ~= nil and marked[t.id].m > 0 then
			n += 1
		end
	end
	return n, #L.TESTS
end

local function clean_up()
	for _, role in zones do
		T.Icons.lab.event("zone " .. role .. " off", T)
	end
	table.clear(zones)
	T.Icons.set.override = nil
	T.Icons.x.rush = false
	step = nil
end

function L.stop()
	if T == nil or L.cur == nil then
		return
	end
	L.cur, L.typing = nil, false
	clean_up()
	if T.S.active then
		T.stop_match(true)
	end
end

-- Where a test puts you.
local function spot(where: string): any
	local m = T.marks
	if where == "inside" then
		return m.guard[1] or m.loot[1]
	elseif where == "door" then
		local d = T.Icons.x.DOORS[2]
		return { x = d.x + 1.2, y = d.y, z = d.z + 0.2 }
	elseif where == "car" and m.car[1] ~= nil then
		return { x = m.car[1].x + 3.0, y = m.car[1].y, z = m.car[1].z }
	end
	return if m[where] ~= nil then m[where][1] else nil
end

local function put(where: string)
	local p, me = spot(where), T.player_ped()
	if p ~= nil and me ~= nil then
		T.set_ped_pos(me, p.x, p.y, p.z + 0.1)
	end
end

function L.go(i: number)
	L.stop()
	L.cur, list = i, false
	step = { t = 0.0, phase = "near", wait = 0.0 }
	T.dbg("test list: " .. L.TESTS[i].id .. " " .. L.TESTS[i].title)
end

-- One teammate next to you goes down (test S).
local function mate_down()
	local me, mine = T.player_ped(), T.me_bot()
	if me == nil or mine == nil then
		return
	end
	local x, y, z = T.coords(me)
	for _, b in T.S.bots do
		if not b.isPlayer and not b.dead and b.team == mine.team and b.handle ~= nil and T.valid(b.handle) and x ~= nil then
			T.set_ped_pos(b.handle, x + 1.5, y, z)
			T.N("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", b.handle, 45, string.rep("\0", 16), false, false)
			return
		end
	end
end

local function go_tick(dt: number)
	local s, t = step, test()
	if s == nil or t == nil then
		return
	end
	s.t += dt
	s.wait -= dt
	if s.wait > 0.0 then
		return
	end
	local S = T.S
	if s.phase == "near" then -- a match only starts at the building
		if t.side == nil then
			step = nil
			return
		end
		local me = T.player_ped()
		local x, y = nil :: number?, nil :: number?
		if me ~= nil then
			x, y = T.coords(me)
		end
		if x ~= nil and y ~= nil and T.dist2d(x, y, T.CFG.MOTEL.x, T.CFG.MOTEL.y) > 250.0 then
			put("raider")
			s.wait = 3.0
			if s.t > 30.0 then
				step = nil
			end
			return
		end
		s.phase = "start"
	elseif s.phase == "start" then
		for _, z in t.zone or {} do
			local role = string.match(z, "^%S+") or ""
			if T.marks[role] ~= nil and #T.marks[role] == 0 then
				T.Icons.lab.event("zone " .. z, T)
				table.insert(zones, role)
			end
		end
		T.Icons.set.override = t.set
		T.Icons.side_event(t.side)
		s.phase, s.wait = "ready", 1.0
	elseif s.phase == "ready" then
		if S.state == "active" and (S.setupLeft <= 0.0 or (t.set ~= nil and t.set.prep_time > 10)) and (t.side ~= "police-now" or S.dispatchStarted) then
			if t.side == "police-now" and s.phase == "ready" and s.car ~= true then -- first into the car, then to the spot
				s.car, s.wait = true, 4.0
				return
			end
			if t.at ~= nil then
				put(t.at)
			end
			s.phase, s.wait = "act", 2.0
		elseif s.t > 90.0 or not S.active then
			T.dbg("test list: the match for " .. t.id .. " did not start: " .. tostring(S.roundTag))
			step = nil
		end
	elseif s.phase == "act" then
		if t.act == "mate" then
			mate_down()
		elseif t.act ~= nil then
			T.Icons.lab.event(t.act, T)
		end
		T.dbg("test list: " .. t.id .. " is ready")
		step = nil
	end
end

function L.mark(m: number)
	local t = test()
	if t ~= nil then
		local old = marked[t.id]
		marked[t.id] = { m = m, t = if old ~= nil then old.t else "" }
		save()
		T.dbg(string.format("test list: %s marked %s", t.id, L.MARKS[m]))
	end
end

function L.forget(id: string)
	marked[id] = nil
	save()
end

-- ---- typing a description ---------------------------------------------------------------------------
-- Letters, space and Backspace. Number keys are left out: other mods listen to them.
function L.type_key(code: number)
	local t = test()
	if t == nil then
		return
	end
	local e = marked[t.id] or { m = 0, t = "" }
	marked[t.id] = e
	if code == 0x0D then
		L.typing = false
		save()
		T.dbg(string.format("test list: %s described (%d letters)", t.id, #e.t))
	elseif code == 0x08 then
		e.t = string.sub(e.t, 1, -2)
	elseif #e.t < MAX_NOTE then
		if code == 0x20 then
			e.t ..= " "
		elseif code >= 0x41 and code <= 0x5A then
			local up = shift or e.t == "" or string.match(e.t, "[%.%?] $") ~= nil
			e.t ..= string.char(if up then code else code + 32)
		end
	end
end

L.TYPE = { 0x0D, 0x08, 0x20 } :: { number }
for c = 0x41, 0x5A do
	table.insert(L.TYPE, c)
end

function L.shift(on: boolean)
	shift = on
end

-- ---- the rows ---------------------------------------------------------------------------------------
local function state_of(t: Test): string
	local e = marked[t.id]
	local s = if e == nil or e.m == 0 then "-" else L.MARKS[e.m]
	return if e ~= nil and e.t ~= "" then s .. " +text" else s
end

function L.shows_list(): boolean
	return list or L.cur == nil
end

function L.rows(rebuild: (number?) -> (), close: () -> ()): { Row }
	local out: { Row } = {}
	local t = test()
	if t == nil or list then
		for i, q in L.TESTS do
			table.insert(out, {
				label = q.id .. "   " .. q.title, help = "Enter: go there.",
				value = function(): string
					return state_of(q)
				end,
				act = function()
					close()
					L.go(i)
				end,
			})
		end
		return out
	end
	for m, name in L.MARKS do
		table.insert(out, { label = name, help = if m == 1 then "It works as it should." else "Then choose Description and say what is missing or wrong.",
			value = function(): string
				local e = marked[t.id]
				return if e ~= nil and e.m == m then "X" else ""
			end,
			act = function()
				L.mark(m)
			end })
	end
	table.insert(out, { label = "Description", help = "Type with your keyboard, Enter when done. No number keys: other mods use them.",
		value = function(): string
			local e = marked[t.id]
			local s = if e ~= nil then e.t else ""
			return if L.typing then "..." .. string.sub(s, -34) .. "_" elseif s == "" then "(none)" elseif #s > 34 then string.sub(s, 1, 34) .. "..." else s
		end,
		act = function()
			L.typing = true
		end })
	if L.cur ~= nil and L.cur < #L.TESTS then
		table.insert(out, { label = "Next test: " .. L.TESTS[L.cur + 1].title, act = function()
			local to = (L.cur or 0) + 1
			close()
			L.go(to)
		end })
	end
	table.insert(out, { label = "Do this test again", act = function()
		local to = L.cur or 1
		close()
		L.go(to)
	end })
	table.insert(out, { label = "The whole list", act = function()
		list = true
		rebuild(L.cur)
	end })
	table.insert(out, { label = "Stop testing", help = "Ends the test match. Your marks are kept.", act = function()
		close()
		L.stop()
	end })
	return out
end

function L.opened()
	if L.typing then
		save()
	end
	list, L.typing = false, false
end

-- VISE takes colours from 0 to 1.
local function write(ui: any, x: number, y: number, text: string, r: number, g: number, b: number, a: number)
	ui.draw_text(x, y, text, r / 255, g / 255, b / 255, a / 255)
end

-- ---- the panel at the right (screen callback only) -----------------------------------------------------
function L.draw()
	local t = test()
	if T == nil or t == nil then
		return
	end
	local ui: any = vise.ui
	local vw, vh = ui.viewport_size()
	local k = vh / 1080.0
	local w, line = 480 * k, 24 * k
	local x, y = vw - w - 24 * k, 100 * k
	local n, all = L.count()
	local lines: { { any } } = { { string.format("TEST %s OF Z:  %s", t.id, string.upper(t.title)), 255, 255, 255 }, { "", 0, 0, 0 } }
	if step ~= nil then
		table.insert(lines, { "Setting it up ...", 255, 225, 120 })
	end
	for _, s in t.how do
		table.insert(lines, { T.Icons.keys.text(s), 255, 255, 255 })
	end
	table.insert(lines, { "", 0, 0, 0 })
	table.insert(lines, { "Good if:", 140, 230, 150 })
	table.insert(lines, { t.good, 140, 230, 150 })
	table.insert(lines, { "", 0, 0, 0 })
	table.insert(lines, { T.Icons.keys.text("{menu}: mark it, or next test") .. string.format("     %d of %d marked", n, all), 255, 205, 230 })
	ui.draw_rect(x, y, w, #lines * line + 24 * k, 0.03, 0.04, 0.05, 0.85, 8 * k)
	for i, l in lines do
		write(ui, x + 16 * k, y + 12 * k + (i - 1) * line, l[1], l[2], l[3], l[4], 255)
	end
end

function L.tick(dt: number)
	if T ~= nil and L.cur ~= nil then
		go_tick(dt)
	end
end

function L.unload()
	if T ~= nil then
		clean_up()
	end
end

function L.init(t: any)
	T = t
	local ok, kept = pcall(vise.storage.get, STORE)
	if ok and type(kept) == "table" then
		for id, e in kept :: any do
			if type(e) == "table" and type(e.m) == "number" and type(e.t) == "string" then
				marked[id] = { m = math.clamp(math.floor(e.m), 0, 3), t = e.t }
			end
		end
	end
end

-- Pure checks.
function L.test(): { { any } }
	local out, seen, long = {} :: { { any } }, "", 0
	for _, t in L.TESTS do
		seen ..= t.id
		for _, s in t.how do
			long = math.max(long, #s)
		end
		long = math.max(long, #t.good)
	end
	table.insert(out, { seen == "ABCDEFGHIJKLMNOPQRSTUVWXYZAAAB", "test list: A to Z, AA, AB, each once" })
	table.insert(out, { long <= 68, "test list: every line fits (" .. long .. ")" })
	return out
end

return L
