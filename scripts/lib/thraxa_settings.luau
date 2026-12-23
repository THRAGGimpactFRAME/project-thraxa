--!strict
-- Match settings, for the menu on screen (thraxa_menu.luau) and the VISE menu (Insert). Lives in scripts\lib\.
-- Values are kept in vise.storage and take effect at the next match start. M.get(key) gives the value
-- in force (during a match: the one it started with).
-- Menu calls as in VISE's examples (scripts\examples\world_director.luau, vehicle_telemetry.luau):
-- vise.ui.on_menu(fn), vise.ui.window(title, fn, opts), checkbox / slider_int -> (value, changed).
-- The menu callback only changes values here; saving and every native call happen in the tick.
local M = {}

local STORE = "thraxa_settings"
local REL_NEUTRAL = 3
local ROLES = { "raider", "guard", "police" }

M.PRACTICE = { [0] = "Off", [1] = "No enemies", [2] = "Bots don't shoot" }
M.TIMES = { [0] = "As it is", [1] = "Random each round", [2] = "Dawn", [3] = "Noon", [4] = "Evening", [5] = "Night" }
M.WEATHERS = {
	[0] = "As it is",
	[1] = "Random each round",
	[2] = "Extra sunny",
	[3] = "Clear",
	[4] = "Clouds",
	[5] = "Overcast",
	[6] = "Rain",
	[7] = "Thunder",
	[8] = "Fog",
}

-- Bot guns by number (hashes and names from thraxa_gear.luau). 0 = the script's own.
type Gun = { h: number, name: string }
local function gun(h: number, name: string): Gun
	return { h = h, name = name }
end
local K17, ES9, DRX = gun(0x5875B5DC, "Klose K17"), gun(0x362C337E, "Girardi ES9"), gun(0x9FCAD864, "Schlamm DRX")
local DUKE22, MUSTANG = gun(0x63701876, "Duke 1922"), gun(0x63900E61, "Duke Mustang .357")
local VF5, DW9 = gun(0x9B877501, "Vom Feuer VF5"), gun(0x42A2194A, "Schlamm DW-9")
local D556, KZ59, VFG1 = gun(0x298D4E30, "Duke 556"), gun(0x5DD5E66D, "Kozlov KZ-59"), gun(0xB371B958, "Vom Feuer VF-G1")
local MEDIATOR, M850, C12 = gun(0xE685E32F, "H&L Mediator"), gun(0xF238661C, "Moreland 850"), gun(0x8A47693C, "Comshot 12")
local M306, SMS, M350 = gun(0xACBF3E81, "Hillinger M306"), gun(0xC4E9D4ED, "Shrewsbury SMS-01"), gun(0xD1882243, "AdB M350")
local LMG6 = gun(0xF2FB85F4, "Goodwin LMG 6")
local PISTOLS: { Gun } = { K17, ES9, DRX, DUKE22, MUSTANG }
local PRIMARY: { [string]: { Gun } } = { -- the classes each side may carry (thraxa_gear.luau, DESIGN.md)
	police = { VF5, DW9, D556, KZ59, VFG1, MEDIATOR, M850, C12 },
	raider = { VF5, DW9, D556, KZ59, VFG1, MEDIATOR, M850, C12, M306, SMS, M350, LMG6 },
	guard = { VF5, DW9, D556, KZ59, VFG1, MEDIATOR, M850, C12, M350, LMG6 },
}

-- key, default, lowest, highest (numbers), or a boolean default
local NUMBERS: { [string]: { number } } = {
	round_time = { 10, 3, 30 }, -- minutes
	police_delay = { 60, 0, 300 }, -- seconds after the first hit
	pick_time = { 15, 0, 60 }, -- the spawn selector before each prep (thraxa_spawns.luau); 0: off
	max_roadblock = { 2, 0, 4 }, -- how many of the marked spots are used each round
	max_spikes = { 2, 0, 4 },
	max_car = { 3, 0, 5 },
	max_loot = { 1, 1, 5 },
	prep_time = { 30, 5, 300 }, -- seconds before the raiders may go in
	perk_guard = { 2, 0, 5 }, -- guards with a demo pack
	perk_police = { 1, 0, 5 }, -- officers with a flashbang
	police_cut = { 25, 0, 100 }, -- % of the goods left in the building that the police confiscate when they win
	rounds = { 6, 1, 12 },
	pot = { 100, 20, 100 }, -- $1000; 100 is all five bags
	practice = { 0, 0, 2 },
	time = { 0, 0, 5 },
	weather = { 0, 0, 8 },
}
local BOOLS: { [string]: boolean } = {
	police = true, -- false: guards against raiders only, 5v5
	markers = true, -- enemies marked through walls (the script's testing view)
	heli = true, -- the raiders' helicopter on the roof
	loot_alarm = true,
	barricades = true,
	knockdown_me = true,
	my_guns = true, -- the guns below for you too (thraxa_gear.luau: one you do not carry is lent; all is put back)
	spectate = true,
}
for _, role in ROLES do
	NUMBERS["gun_" .. role] = { 0, 0, #PRIMARY[role] }
	NUMBERS["pistol_" .. role] = { 0, 0, #PISTOLS }
end

local T: any = nil
local stored: { [string]: any } = {}
local live: { [string]: any }? = nil -- what the running match started with
local base: any = nil -- the script's own numbers, given back after a match
local dirty = false
local calmT = 0.0
local registered = false

function M.default(key: string): any
	local n = NUMBERS[key]
	if n ~= nil then
		return n[1]
	end
	return BOOLS[key]
end

-- A value that is safe to use: the right type and within the limits, else the default.
function M.clean(key: string, v: any): any
	local n = NUMBERS[key]
	if n ~= nil then
		if type(v) ~= "number" or v ~= v then
			return n[1]
		end
		return math.clamp(math.floor(v + 0.5), n[2], n[3])
	end
	if BOOLS[key] == nil then
		return nil
	end
	if type(v) == "boolean" then
		return v
	end
	return BOOLS[key]
end

function M.get(key: string): any
	local from = live or stored
	local v = from[key]
	if v == nil then
		return M.default(key)
	end
	return v
end

-- What the next match will have.
function M.want(key: string): any
	local v = stored[key]
	return if v == nil then M.default(key) else v
end

-- Police in the match that runs (or, before one, in the next).
function M.police(): boolean
	return M.get("police") ~= false
end

function M.set(key: string, v: any) -- takes effect at the next match start
	local c = M.clean(key, v)
	if c ~= nil and stored[key] ~= c then
		stored[key] = c
		dirty = true
	end
end

local function defaults(): { [string]: any }
	local out: { [string]: any } = {}
	for k in NUMBERS do
		out[k] = M.default(k)
	end
	for k in BOOLS do
		out[k] = M.default(k)
	end
	return out
end

local function restore()
	if live == nil or base == nil then
		return
	end
	local CFG = T.CFG
	CFG.ROUND_TIME, CFG.POLICE_DELAY, CFG.ROUNDS, CFG.POT = base.roundTime, base.delay, base.rounds, base.pot
	CFG.CONFISCATE_PCT, CFG.SETUP_TIME = base.cut, base.prep
	CFG.ROADBLOCKS, CFG.SPIKE_TRAPS, CFG.RAIDER_CARS, CFG.LOOT_SPOTS, CFG.HELI_ON = base.blocks, base.spikes, base.cars, base.loot, base.heli
	if T.Icons.gear ~= nil then
		T.Icons.gear.perk = { guard = M.default("perk_guard"), police = M.default("perk_police") }
	end
	for role, guns in base.guns do
		CFG.GUNS[role] = table.clone(guns)
	end
	T.Icons.x.TEST_VIEW = base.view
	local prep: any = T.Icons.x.prep
	if prep ~= nil and base.prepMax ~= nil then
		prep.ALARM, prep.MAX = base.alarm, base.prepMax
		base.prepMax = nil
	end
	live = nil
end

local function team_of_player(): string?
	for _, b in T.S.bots do
		if b.isPlayer then
			return b.team
		end
	end
	return nil
end

M.override = nil :: { [string]: any }?

-- Call in start_match, after build_roster() and before start_round().
function M.match_start()
	restore()
	local CFG = T.CFG
	-- the tests and the loot practice expect the script's own numbers
	local quiet = T.Icons.x.forced == true or T.S.lootTest == true
	local v = if quiet then defaults() else table.clone(stored)
	for k, d in defaults() do
		if v[k] == nil then
			v[k] = d
		end
	end
	if quiet then
		v.markers = base.view
	else
		for k, o in M.override or {} do -- a test of the test list
			v[k] = M.clean(k, o)
		end
	end
	live = v
	if not quiet then
		CFG.ROUND_TIME = v.round_time * 60.0
		CFG.POLICE_DELAY = v.police_delay + 0.0
		CFG.CONFISCATE_PCT = v.police_cut / 100
		CFG.SETUP_TIME = v.prep_time + 0.0
		CFG.ROADBLOCKS, CFG.SPIKE_TRAPS, CFG.RAIDER_CARS, CFG.LOOT_SPOTS, CFG.HELI_ON = v.max_roadblock, v.max_spikes, v.max_car, v.max_loot, v.heli
		if T.Icons.gear ~= nil then
			T.Icons.gear.perk = { guard = v.perk_guard, police = v.perk_police }
		end
		CFG.ROUNDS = v.rounds
		CFG.POT = v.pot * 1000
		for _, role in ROLES do
			local own = base.guns[role]
			if own ~= nil then
				local prim, hand = PRIMARY[role][v["gun_" .. role]], PISTOLS[v["pistol_" .. role]]
				CFG.GUNS[role] = { if prim then prim.h else own[1], if hand then hand.h else own[2] }
			end
		end
		T.Icons.x.TEST_VIEW = v.markers
		local prep: any = T.Icons.x.prep -- thraxa_prep.luau: loot alarm and barricades
		if prep ~= nil then
			base.alarm, base.prepMax = prep.ALARM, prep.MAX
			prep.ALARM = v.loot_alarm and v.police
			if not v.barricades then
				prep.MAX = 0
			end
		end
	end
	if not v.police then
		for i = #T.S.bots, 1, -1 do
			if T.S.bots[i].team == "P" then
				table.remove(T.S.bots, i)
			end
		end
	end
	if v.practice == 1 then
		local mine = team_of_player()
		if mine ~= nil then
			local kept = {}
			for _, b in T.S.bots do
				if b.team == mine then
					table.insert(kept, b)
				end
			end
			T.S.bots = kept
		end
	end
end

local function has_role(role: string): boolean
	for _, b in T.S.bots do
		if T.bot_role(b) == role then
			return true
		end
	end
	return false
end

-- True: the round must not end just because no raider is left (practice as guard or police, where
-- there never was one). status_tick asks this.
function M.keep_round(): boolean
	return T ~= nil and live ~= nil and M.get("practice") == 1 and not has_role("raider")
end

-- True: bots pick no target (X.nearest_enemy asks this).
function M.passive(): boolean
	return live ~= nil and M.get("practice") == 2
end

local function make_neutral()
	local S = T.S
	local groups = { S.relG, S.relR, S.relP }
	if S.origGroup ~= 0 then
		table.insert(groups, S.origGroup)
	end
	for _, a in groups do
		for _, b in groups do
			if a ~= b and a ~= 0 and b ~= 0 then
				T.N("PED::SET_RELATIONSHIP_BETWEEN_GROUPS", "i32,u32,u32->", REL_NEUTRAL, a, b)
			end
		end
	end
end

-- What other modules keep themselves: your own knock-down and your guns.
function M.hand_on()
	local I = T.Icons
	if I.me ~= nil then
		pcall(I.me.set_on, M.get("knockdown_me"))
	end
	if I.gear ~= nil and I.gear.choose ~= nil then
		for _, role in ROLES do
			local prim, hand = PRIMARY[role][M.get("gun_" .. role)], PISTOLS[M.get("pistol_" .. role)]
			if prim ~= nil or hand ~= nil then
				pcall(I.gear.choose, role, if prim then prim.h else nil, if hand then hand.h else nil)
			end
		end
		pcall(I.gear.use, M.get("my_guns"))
	end
end

function M.tick(dt: number)
	if T == nil then
		return
	end
	if dirty and not T.S.active then
		M.hand_on()
	end
	if dirty then
		dirty = false
		pcall(vise.storage.set, STORE, stored)
	end
	local S = T.S
	if live == nil then
		return
	end
	if not S.active then
		restore()
		return
	end
	-- no guards in the roster: the building opens at once (status_tick does that once one was "seen")
	if M.get("practice") == 1 and (S.state == "spawning" or S.state == "active") and not has_role("guard") then
		S.guardsSeen = true
	end
	calmT += dt
	if calmT >= 1.0 then
		calmT = 0.0
		if M.passive() then
			make_neutral()
		end
	end
end

function M.draw() end

-- ---- the menu ---------------------------------------------------------------------------------
type Item = { key: string, label: string, help: string?, names: ((number) -> string)?, unit: string?, by: number?, on: string?, off: string? }
M.ROWS = {
	{ key = "police", label = "Police", on = "ON  (5v5v5)", off = "OFF  (5v5 only)", help = "Off: only guards against raiders. No police, no road blocks, nothing is seized." },
	{ key = "rounds", label = "Rounds", help = "The teams swap sides after each one." },
	{ key = "round_time", label = "Round time", unit = "min" },
	{ key = "pick_time", label = "Spawn selector", unit = "s", by = 5, help = "Before each prep: pick your spot, else it is random. 0: off, by number." },
	{ key = "prep_time", label = "Prep time", unit = "s", by = 5, help = "Guards fortify the building, raiders wait outside." },
	{ key = "police_delay", label = "Police come after", unit = "s", by = 10, help = "Counted from the first hit or the loot alarm." },
	{ key = "police_cut", label = "Police cut of confiscated goods", unit = "%", by = 5, help = "Their share of what is left in the building when they win or raiders got away. Guards keep the rest." },
	{ key = "pot", label = "Goods in the building", unit = "000 $", by = 20 },
	{ key = "max_loot", label = "Loot spots per round", help = "Picked at random from those you marked. The goods are shared out." },
	{ key = "max_car", label = "Getaway cars per round", help = "At most this many of the marked car spots, picked at random." },
	{ key = "heli", label = "Getaway helicopter" },
	{ key = "max_roadblock", label = "Road blocks per round", help = "At most this many of the marked ones. Police pick which." },
	{ key = "max_spikes", label = "Spike traps per round", help = "At most this many of the marked ones. Police pick which." },
	{ key = "loot_alarm", label = "Loot alarm calls the police", help = "The first package taken starts the police clock too." },
	{ key = "barricades", label = "Barricades" },
	{ key = "knockdown_me", label = "You can be knocked down", help = "Off: a deadly hit kills you at once." },
	{ key = "spectate", label = "Watch a teammate after you die" },
	{ key = "markers", label = "Enemies marked through walls", help = "For testing alone. Turn it off for a fair match." },
	{ key = "practice", label = "Practice", names = function(v: number): string
		return M.PRACTICE[v]
	end },
	{ key = "time", label = "Time of day", names = function(v: number): string
		return M.TIMES[v]
	end },
	{ key = "weather", label = "Weather", names = function(v: number): string
		return M.WEATHERS[v]
	end },
} :: { Item }
M.GUN_ROWS = { { key = "my_guns", label = "Use these guns yourself", help = "Guns you own but do not carry are lent. After the match all is as it was." } } :: { Item }
for _, role in ROLES do
	local cap = string.upper(string.sub(role, 1, 1)) .. string.sub(role, 2)
	table.insert(M.GUN_ROWS, { key = "gun_" .. role, label = cap .. " gun", names = function(v: number): string
		return if v == 0 then "default" else PRIMARY[role][v].name
	end })
	table.insert(M.GUN_ROWS, { key = "pistol_" .. role, label = cap .. " pistol", names = function(v: number): string
		return if v == 0 then "default" else PISTOLS[v].name
	end })
	if role == "guard" then
		table.insert(M.GUN_ROWS, { key = "perk_guard", label = "Guards with a demo pack", help = "Team perk: a molotov, a grenade and a C4 each. Passed on during the prep." })
	elseif role == "police" then
		table.insert(M.GUN_ROWS, { key = "perk_police", label = "Officers with a flashbang", help = "Team perk: one flashbang each. Passed on during the prep." })
	end
end

function M.show(r: Item): string
	local v = M.want(r.key)
	if (r.key == "police_delay" or r.key == "police_cut" or r.key == "perk_police" or r.key == "max_roadblock" or r.key == "max_spikes" or r.key == "loot_alarm") and not M.want("police") then
		return "-  (no police)"
	end
	if type(v) == "boolean" then
		return if v then r.on or "ON" else r.off or "OFF"
	end
	if r.names ~= nil then
		return r.names(v)
	end
	return if r.key == "pot" then string.format("$%d,000", v) elseif r.unit ~= nil then string.format(if r.unit == "%" then "%d%s" else "%d %s", v, r.unit) else tostring(v)
end

-- One step to the left (-1) or right (1). Lists go round, numbers stop at their ends.
function M.step(r: Item, dir: number)
	local v, n = M.want(r.key), NUMBERS[r.key]
	if n == nil then
		M.set(r.key, not v)
	elseif r.names ~= nil then
		M.set(r.key, (v - n[2] + dir) % (n[3] - n[2] + 1) + n[2])
	else
		M.set(r.key, v + dir * (r.by or 1))
	end
end

function M.reset()
	for k, d in defaults() do
		M.set(k, d)
	end
end

local function item(ui: any, r: Item)
	local n = NUMBERS[r.key]
	if n == nil then
		local v, changed = ui.checkbox(r.label .. (if r.off ~= nil then "  -  " .. M.show(r) else "") .. "##" .. r.key, M.want(r.key))
		if changed then
			M.set(r.key, v)
		end
	elseif r.names ~= nil then
		if ui.button(r.label .. ": " .. M.show(r) .. "##" .. r.key) then
			M.step(r, 1)
		end
	else
		local v, changed = ui.slider_int(r.label .. (if r.key == "pot" then " ($1000)" elseif r.unit ~= nil then " (" .. r.unit .. ")" else ""), M.want(r.key), n[2], n[3])
		if changed then
			M.set(r.key, v)
		end
	end
end

local function body()
	local ui: any = vise.ui
	ui.text(T.Icons.keys.text("The same menu without the mouse: {menu}"))
	ui.text("Changes count from the next match start.")
	ui.separator()
	for _, r in M.ROWS do
		item(ui, r)
	end
	ui.separator()
	ui.text("Guns per side (click for the next one)")
	for _, r in M.GUN_ROWS do
		item(ui, r)
	end
	ui.separator()
	if ui.button("All back to default") then
		M.reset()
	end
end

local function keys_body()
	local ui: any = vise.ui
	local K = T.Icons.keys
	ui.text("Click one, then press one key or hold two. Backspace: keep it.")
	for _, a in K.ACTIONS do
		if ui.button(a.label .. ":  " .. (if K.capturing() == a.id then K.capture_text() else K.name(a.id)) .. "##key_" .. a.id) then
			K.capture(a.id)
		end
	end
	ui.text(K.note)
	if ui.button("All hotkeys back to default") then
		K.defaults()
	end
end

function M.init(t: any)
	T = t
	local CFG = T.CFG
	local guns = {}
	for role, list in CFG.GUNS do
		guns[role] = table.clone(list)
	end
	base = { roundTime = CFG.ROUND_TIME, delay = CFG.POLICE_DELAY, cut = CFG.CONFISCATE_PCT, blocks = CFG.ROADBLOCKS, spikes = CFG.SPIKE_TRAPS, cars = CFG.RAIDER_CARS, loot = CFG.LOOT_SPOTS, heli = CFG.HELI_ON, prep = CFG.SETUP_TIME, rounds = CFG.ROUNDS, pot = CFG.POT, guns = guns, view = T.Icons.x.TEST_VIEW }
	NUMBERS.round_time[1] = math.floor(CFG.ROUND_TIME / 60)
	NUMBERS.police_delay[1] = math.floor(CFG.POLICE_DELAY)
	NUMBERS.prep_time[1] = math.floor(CFG.SETUP_TIME)
	NUMBERS.police_cut[1] = math.floor(CFG.CONFISCATE_PCT * 100 + 0.5)
	NUMBERS.rounds[1] = CFG.ROUNDS
	NUMBERS.pot[1] = CFG.POT // 1000
	BOOLS.markers = T.Icons.x.TEST_VIEW == true
	local ok, kept = pcall(vise.storage.get, STORE)
	if ok and type(kept) == "table" then
		for k, v in kept :: any do
			local c = if type(k) == "string" then M.clean(k, v) else nil
			if c ~= nil then
				stored[k] = c
			end
		end
	end
	local ui: any = vise.ui
	if not registered then
		registered = pcall(ui.on_menu, function()
			ui.window("PROJECT THRAXA - match settings", body, { x = 360, y = 180, w = 430, h = 660 })
			ui.window("PROJECT THRAXA - hotkeys", keys_body, { x = 800, y = 180, w = 430, h = 460 })
		end)
	end
end

function M.unload()
	if T == nil then
		return
	end
	if dirty then
		dirty = false
		pcall(vise.storage.set, STORE, stored)
	end
	restore()
end

function M.test(): { { ok: boolean, text: string } }
	local out = {}
	local function eq(got: any, want: any, text: string)
		table.insert(out, { ok = got == want, text = string.format("%s (got %s, want %s)", text, tostring(got), tostring(want)) })
	end
	eq(M.clean("rounds", 99), 12, "rounds capped")
	eq(M.clean("rounds", -3), 1, "rounds floor")
	eq(M.clean("pot", "x"), M.default("pot"), "bad type gives the default")
	eq(M.clean("markers", 1), M.default("markers"), "bad boolean gives the default")
	eq(M.clean("nothing", 5), nil, "unknown key refused")
	eq(M.default("police"), true, "police are on by default")
	eq(M.clean("police_cut", 140), 100, "police cut capped at 100%")
	eq(M.clean("police_cut", -5), 0, "police cut not below 0%")
	for _, list in { M.ROWS, M.GUN_ROWS } do
		for _, r in list do
			eq(M.default(r.key) ~= nil and type(M.show(r)), "string", "the menu can show " .. r.key)
		end
	end
	return out
end

return M
