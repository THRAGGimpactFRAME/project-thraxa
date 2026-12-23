--!strict
-- Hotkeys of one or two keys, changed in the menu (thraxa_menu.luau). Lives in scripts\lib\.
-- Call K.tick(dt) first in the main tick; then K.tap(id) is true on the tick a hotkey goes down and
-- K.down(id) while it is held. Texts name a hotkey as {start}: K.text() puts the keys in.
-- Only codes named in contractor_keys.luau are ever read (never 186, 218 or 219: see CLAUDE.md).
local K = {}

type Action = { id: string, label: string, def: { number }, help: string }
local CTRL, SHIFT, ALT = 0x11, 0x10, 0x12

-- Ctrl + 1, 4 and 5 are not used: Kerosene's hotkeys run with any modifier held, and this setup has
-- its waypoint teleport on 1, its menu on 4 and noclip on 5 (Kerosene src/input.cpp, settings.ini).
K.ACTIONS = {
	{ id = "menu", label = "Open this menu", def = { CTRL, 0x32 }, help = "Opens and closes the Thraxa menu." },
	{ id = "start", label = "Start a match", def = { CTRL, 0x37 }, help = "Starts a match. In build mode: one step back." },
	{ id = "stop", label = "End the round (hold: match)", def = { CTRL, 0x30 }, help = "A press ends the round, held 2 s it ends the match. In build mode: the next step." },
	{ id = "side", label = "Your side / next teammate", def = { CTRL, 0x33 }, help = "Before a match: your side. In prep: another entry point. After you die: watch the next teammate." },
	{ id = "save", label = "Mark here / barricade", def = { CTRL, 0x39 }, help = "Saves a mark where you stand or aim. In prep, as a guard: places a barricade." },
	{ id = "role", label = "Kind of mark (hold: build mode)", def = { CTRL, 0x38 }, help = "The next kind of mark. Held, it opens build mode." },
	{ id = "undo", label = "Take back a mark (hold: all)", def = { 0xBF }, help = "Takes back the last mark, held 2 s all of that kind." },
	{ id = "flag", label = "Remove a car or goods for good", def = { CTRL, 0x36 }, help = "Sit in a vehicle or stand next to goods: they are removed every round." },
	{ id = "hud", label = "Hide or show the text", def = { 0x2E }, help = "The lines of text at the top left." },
	{ id = "wall", label = "Pink wall on / off", def = { 0xDE }, help = "The wall round the building and the prep zone." },
	{ id = "revive", label = "Revive or arrest (hold)", def = { 0x46 }, help = "Held next to someone who is down. On F the controller's button works too, on another key only that key." },
	{ id = "shot", label = "Mark by shooting (hold)", def = { 0x59 }, help = "Hold it and shoot a wall to mark a building corner." },
} :: { Action }

local NAMES: { [number]: string } = {
	[0x09] = "Tab", [0x0D] = "Enter", [SHIFT] = "Shift", [CTRL] = "Ctrl", [ALT] = "Alt", [0x14] = "Caps Lock", [0x20] = "Space",
	[0x21] = "Page Up", [0x22] = "Page Down", [0x23] = "End", [0x24] = "Home", [0x25] = "Left", [0x26] = "Up", [0x27] = "Right", [0x28] = "Down",
	[0x2E] = "Delete", [0x6A] = "Num *", [0x6B] = "Num +", [0x6D] = "Num -", [0x6E] = "Num .", [0x6F] = "Num /",
	[0xBB] = "=", [0xBC] = ",", [0xBD] = "-", [0xBE] = ".", [0xBF] = "/", [0xC0] = "`", [0xDD] = "]", [0xDE] = "'",
}
for c = 0x30, 0x39 do
	NAMES[c] = string.char(c)
end
for c = 0x41, 0x5A do
	NAMES[c] = string.char(c)
end
for c = 0x60, 0x69 do
	NAMES[c] = "Num " .. (c - 0x60)
end
for c = 0x70, 0x7B do
	NAMES[c] = "F" .. (c - 0x6F)
end
local SCAN: { number } = {}
for c in NAMES do
	table.insert(SCAN, c)
end
table.sort(SCAN)
local CANCEL = 0x08 -- Backspace: keeps the old hotkey

-- Who else listens to a key, on this PC (they listen with Ctrl, Shift or Alt held too).
local USED: { [number]: string } = {
	[0x31] = "Kerosene: go to the waypoint", [0x34] = "Kerosene: its menu", [0x35] = "Kerosene: noclip",
	[0x4D] = "the game: map", [0x5A] = "the game: phone", [0x42] = "The Contractor", [0x50] = "Custom Radio", [0x55] = "Custom Radio", [0x4F] = "Custom Radio",
	[0x70] = "Kerosene", [0x71] = "Kerosene and The Contractor", [0x72] = "Kerosene", [0x73] = "Kerosene", [0x7A] = "Kerosene", [0x7B] = "Kerosene",
	[0x21] = "Custom Radio", [0x22] = "Custom Radio", [0x23] = "Custom Radio", [0x24] = "Custom Radio and ReShade", [0xBB] = "Custom Radio and Kerosene",
	[0xBD] = "Custom Radio", [0xBC] = "Custom Radio", [0xBE] = "Custom Radio", [0xDD] = "VODKA", [0xC0] = "ViceHook",
	[0x09] = "the game", [0x0D] = "the game", [0x14] = "the game", [0x20] = "the game", [0x25] = "the game", [0x26] = "the game", [0x27] = "the game", [0x28] = "the game",
}
for c in string.gmatch("WASDRFQEXCVIJKLNHG", ".") do
	USED[string.byte(c)] = "the game"
end
for c = 0x74, 0x79 do
	USED[c] = "VODKA"
end
for c = 0x60, 0x68 do
	USED[c] = "Kerosene"
end
-- Alone these would fire all the time.
local NOT_ALONE: { [number]: boolean } = { [CTRL] = true, [SHIFT] = true, [ALT] = true, [0x0D] = true, [0x20] = true, [0x57] = true, [0x41] = true, [0x53] = true, [0x44] = true }

local STORE = "thraxa_keys"
local BY_ID: { [string]: Action } = {}
for _, a in K.ACTIONS do
	BY_ID[a.id] = a
end
local bound: { [string]: { number } } = {}
local now, was, virt = {} :: { [string]: boolean }, {} :: { [string]: boolean }, {} :: { [string]: number }
local eaten: { [number]: boolean } = {} -- keys a two-key hotkey has used, until they are let go
K.locked = false -- the menu is open: only its own hotkey counts
K.note = "" -- what came of the last change
local cap: { id: string, armed: boolean, got: { number }, t: number }? = nil
local script: { { codes: { number }, t: number } } = {} -- pressed by a test
local played: { [number]: boolean }? = nil

function K.raw(code: number): boolean
	if played ~= nil then
		return played[code] == true
	end
	local ok, d = pcall(vise.input.is_down, code)
	return ok and d == true
end

local function valid(list: any): boolean
	if type(list) ~= "table" or #list < 1 or #list > 2 or list[1] == list[2] then
		return false
	end
	for _, c in list do
		if type(c) ~= "number" or NAMES[c] == nil then
			return false
		end
	end
	return #list == 2 or not NOT_ALONE[list[1]]
end

function K.parse(s: any): { number }?
	if type(s) ~= "string" then
		return nil
	end
	local out = {}
	for h in string.gmatch(s, "%x+") do
		table.insert(out, tonumber(h, 16) or 0)
	end
	return if valid(out) then out else nil
end

local function code_text(list: { number }): string
	return if #list == 2 then string.format("%02X+%02X", list[1], list[2]) else string.format("%02X", list[1])
end

function K.label_of(list: { number }): string
	return if #list == 2 then NAMES[list[1]] .. "+" .. NAMES[list[2]] else NAMES[list[1]]
end

function K.name(id: string): string
	local list = bound[id]
	return if list ~= nil then K.label_of(list) else "?"
end

-- "Press {save}" -> "Press Ctrl+9"
function K.text(s: string): string
	return (string.gsub(s, "{(%a+)}", function(id: string): string
		return if bound[id] ~= nil then K.name(id) else "{" .. id .. "}"
	end))
end

local function same(a: { number }, b: { number }): boolean
	return #a == #b and table.find(b, a[1]) ~= nil and table.find(b, a[#a]) ~= nil
end

-- Another program on one of these keys, or nil.
function K.warning(list: { number }): string?
	for _, c in list do
		if USED[c] ~= nil then
			return NAMES[c] .. " is also used by " .. USED[c]
		end
	end
	return nil
end

function K.warning_of(id: string): string?
	if id == "revive" and same(bound.revive, BY_ID.revive.def) then
		return nil -- meant to be the game's own button
	end
	return K.warning(bound[id])
end

local function save()
	local out: { [string]: string } = {}
	for id, list in bound do
		if not same(list, BY_ID[id].def) then
			out[id] = code_text(list)
		end
	end
	pcall(vise.storage.set, STORE, out)
end

-- Gives an action its hotkey. One that has it already gets the old one of this action. False: refused.
function K.set(id: string, list: { number }): boolean
	if BY_ID[id] == nil then
		return false
	end
	if not valid(list) then
		K.note = "That key can't be a hotkey on its own: hold it and press a second key"
		return false
	end
	local old, swapped = bound[id], ""
	for other, l in bound do
		if other ~= id and same(l, list) then
			bound[other] = old
			swapped = string.format(" (\"%s\" is now %s)", BY_ID[other].label, K.label_of(old))
		end
	end
	bound[id] = list
	save()
	local warn = K.warning_of(id)
	K.note = string.format("%s: %s%s%s", BY_ID[id].label, K.label_of(list), swapped, if warn ~= nil then ". Careful: " .. warn else "")
	return true
end

function K.defaults()
	for _, a in K.ACTIONS do
		bound[a.id] = table.clone(a.def)
	end
	save()
	K.note = "All hotkeys are back to default"
end

function K.capture(id: string)
	if BY_ID[id] ~= nil then
		cap = { id = id, armed = false, got = {}, t = 0.0 }
		K.note = ""
	end
end

function K.capturing(): string?
	return if cap ~= nil then cap.id else nil
end

-- What is held so far while a hotkey is being set.
function K.capture_text(): string
	local c = cap
	if c == nil or #c.got == 0 then
		return "press one or two keys..."
	end
	return if #c.got == 1 then NAMES[c.got[1]] .. " ..." else K.label_of(c.got)
end

function K.cancel()
	cap = nil
end

local function capture_tick(dt: number)
	local c = cap
	if c == nil then
		return
	end
	c.t += dt
	local held = {}
	for _, code in SCAN do
		if K.raw(code) then
			table.insert(held, code)
		end
	end
	local stop = K.raw(CANCEL)
	if not c.armed then -- the press that opened this must be over first
		c.armed = #held == 0 and not stop
		return
	end
	if stop or c.t > 10.0 then
		cap = nil
		K.note = "Nothing changed"
		return
	end
	for _, code in held do
		if #c.got < 2 and table.find(c.got, code) == nil then
			table.insert(c.got, code)
		end
	end
	if #c.got == 2 and (c.got[2] == CTRL or c.got[2] == SHIFT or c.got[2] == ALT) then
		c.got[1], c.got[2] = c.got[2], c.got[1] -- Ctrl first, whichever went down first
	end
	if #c.got > 0 and #held == 0 then
		cap = nil
		K.set(c.id, c.got)
	end
end

-- Pressed by the menu or a test, not by hand.
function K.press(id: string, seconds: number?)
	virt[id] = seconds or 0.05
end

-- Test: plays real key codes through the same path as the keyboard, one group after another.
function K.play(groups: { { number } }, seconds: number?)
	for _, codes in groups do
		table.insert(script, { codes = codes, t = seconds or 0.15 })
		table.insert(script, { codes = {} :: { number }, t = 0.15 })
	end
end

function K.playing(): boolean
	return #script > 0
end

local function play_tick(dt: number)
	local s = script[1]
	if s == nil then
		played = nil
		return
	end
	local on: { [number]: boolean } = {}
	for _, c in s.codes do
		on[c] = true
	end
	played = on
	s.t -= dt
	if s.t <= 0.0 then
		table.remove(script, 1)
	end
end

function K.tick(dt: number)
	play_tick(dt)
	local busy = cap ~= nil
	capture_tick(dt)
	local held: { [number]: boolean } = {}
	for _, list in bound do
		for _, c in list do
			if held[c] == nil then
				held[c] = K.raw(c)
			end
		end
	end
	for c in eaten do
		if not held[c] then
			eaten[c] = nil
		end
	end
	for _, list in bound do
		if #list == 2 and held[list[1]] and held[list[2]] then
			eaten[list[1]], eaten[list[2]] = true, true
		end
	end
	for id, list in bound do
		was[id] = now[id]
		local on = if #list == 2 then held[list[1]] and held[list[2]] else held[list[1]] and not eaten[list[1]]
		if busy or (K.locked and id ~= "menu") then
			on = false
		end
		local v = virt[id]
		if v ~= nil then
			on = true
			virt[id] = if v > dt then v - dt else nil
		end
		now[id] = on == true
	end
end

function K.down(id: string): boolean
	return now[id] == true
end

function K.tap(id: string): boolean
	return now[id] == true and was[id] ~= true
end

for _, a in K.ACTIONS do
	bound[a.id] = table.clone(a.def)
end
do
	local ok, kept = pcall(vise.storage.get, STORE)
	if ok and type(kept) == "table" then
		for id, s in kept :: any do
			local list = K.parse(s)
			if BY_ID[id] ~= nil and list ~= nil then
				bound[id] = list
			end
		end
	end
end

function K.test(): { { ok: boolean, text: string } }
	local out = {}
	local function is(ok: boolean, text: string)
		table.insert(out, { ok = ok, text = "keys: " .. text })
	end
	is(K.parse("zz") == nil and K.parse("BA") == nil and K.parse("DA") == nil and K.parse("DB") == nil, "keys that must never be read are refused")
	is(K.parse("11") == nil and K.parse("57") == nil and K.parse("11+11") == nil, "Ctrl or W alone and one key twice are refused")
	local two = K.parse("11+39")
	is(two ~= nil and K.label_of(two) == "Ctrl+9", "two keys are read back")
	is(same({ 0x11, 0x39 }, { 0x39, 0x11 }) and not same({ 0x39 }, { 0x11, 0x39 }), "the order of two keys does not matter")
	is(K.warning({ CTRL, 0x31 }) ~= nil and K.warning({ CTRL, 0x37 }) == nil, "Ctrl+1 warns about Kerosene, Ctrl+7 does not")
	local bad = ""
	for i, a in K.ACTIONS do
		if not valid(a.def) or (a.id ~= "revive" and K.warning(a.def) ~= nil) then
			bad ..= " " .. a.id
		end
		for j = i + 1, #K.ACTIONS do
			if same(a.def, K.ACTIONS[j].def) then
				bad ..= " " .. a.id .. "=" .. K.ACTIONS[j].id
			end
		end
	end
	is(bad == "", "defaults: all different and free" .. bad)
	is(K.text("a {save} b {nothing}") == "a " .. K.name("save") .. " b {nothing}", "texts name the keys")
	return out
end

return K
