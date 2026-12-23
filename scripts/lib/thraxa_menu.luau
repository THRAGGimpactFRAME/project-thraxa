--!strict
-- The Thraxa menu on the game screen: custom match, hotkeys, loadouts. Lives in scripts\lib\.
-- Opened with its hotkey ({menu}); arrows move, Enter or left / right change, Backspace closes.
-- The rows come from thraxa_settings.luau and thraxa_keys.luau; the VISE menu (Insert) shows the same.
local M = {}

local UP, DOWN, LEFT, RIGHT, ENTER, BACK = 0x26, 0x28, 0x25, 0x27, 0x0D, 0x08
local TABS = { "CUSTOM MATCH", "HOTKEYS", "LOADOUTS", "TEST LIST" }
type Row = { label: string, value: (() -> string)?, step: ((number) -> ())?, act: (() -> ())?, help: string?, red: (() -> boolean)? }

-- The game's own actions on the menu's keys (phone, radar, jump, reload ...), off while it is open.
-- The numbers are those of VISE's ui_kit_game.luau (MIT), without walking, aiming and shooting.
local SHUT = {
	0x4CF871D0, 0x0F39B3D4, 0x972F8D1E, 0xE8342FF2, 0x580C4473, 0xF1301666, 0xAC4BD4F1, 0xD9D0E1C0, 0x8FFC75D6, 0xB2F377E8, 0xE30CD707,
	0xDE794E3E, 0xDB096B85, 0x06052D11, 0x7DCA9C75, 0xB73BCA77, 0xF19BE385, 0x9469BE68, 0xCEE12B50, 0xF6BB7378, 0x424BD2D2, 0x22E0F7E7, 0x9785CE13,
}

-- All of VISE's list (ui_kit_game.luau, MIT), walking and shooting too: off while you type a description.
local ALL = {
	0x4CF871D0, 0x0F39B3D4, 0x972F8D1E, 0xE8342FF2, 0x580C4473, 0xF1301666, 0xAC4BD4F1, 0xD9D0E1C0, 0x8FFC75D6, 0xCEFD9220,
	0x07CE1E61, 0xF84FA74F, 0xB2F377E8, 0xE30CD707, 0xDE794E3E, 0xDB096B85, 0x06052D11, 0x7DCA9C75, 0xB73BCA77, 0xF19BE385,
	0x9469BE68, 0xCEE12B50, 0xD0842EDF, 0xF78D7337, 0x7F8D09B8, 0x9959A6F0, 0xF8982F00, 0xF63A17F9, 0x26A18F47, 0x09A92B8B,
	0xF6BB7378, 0x424BD2D2, 0xFEFAB9B4, 0x63A0D258, 0x65D24C98, 0x22E0F7E7, 0x9785CE13, 0x889A626F, 0x4D8FB4C1, 0xFDA83190,
}

local T: any = nil
local open = false
local tab, at = 1, 1
local look = 0.0
local prep = false -- the prep page: your guns and the team's special items, instead of the tabs
local pick = false -- the spawn selector (thraxa_spawns.luau); a small page like the prep page
local rows: { Row } = {}
local held: { [number]: number } = {} -- key -> seconds until it repeats
local quiet = 0.0 -- after closing: the game must not get the closing press

local function keys(): any
	return T.Icons.keys
end

local function setting_rows(list: { any }): { Row }
	local set, out = T.Icons.set, {} :: { Row }
	for _, r in list do
		table.insert(out, {
			label = r.label,
			help = r.help,
			value = function(): string
				return set.show(r)
			end,
			step = function(dir: number)
				set.step(r, dir)
			end,
		})
	end
	return out
end

local function build()
	local x, set, k = T.Icons.x, T.Icons.set, keys()
	rows = {}
	if pick then
		rows = T.Icons.spawns.rows()
	elseif prep then
		rows = T.Icons.loadout.rows()
		if T.Icons.tour.cur ~= nil then
			table.insert(rows, { label = "Test list", help = "Mark this test, or go to the next one.", act = function()
				prep, tab, at = false, 4, 1
				M.rebuild()
			end })
		end
		table.insert(rows, { label = "Match menu", help = "Settings, hotkeys and ending the match.", act = function()
			prep, tab, at = false, 1, 1
			M.rebuild()
		end })
	elseif tab == 1 then
		table.insert(rows, {
			label = "Your side",
			help = "Guards and raiders swap sides after every round. Counts from the next match.",
			value = function(): string
				return string.upper(x.my_side())
			end,
			step = function(dir: number)
				x.side_next(dir)
			end,
		})
		for _, r in setting_rows(set.ROWS) do
			table.insert(rows, r)
		end
		if T.S.active then
			table.insert(rows, { label = "End this round", help = "The next round starts after the report.", act = function()
				M.close()
				k.press("stop")
			end })
			table.insert(rows, { label = "End the match", help = "Bots, cars and loot are removed.", act = function()
				M.close()
				k.press("stop", 2.3)
			end })
		else
			table.insert(rows, { label = "START THE MATCH", help = "Go to the building first: a match starts there.", act = function()
				M.close()
				k.press("start")
			end })
		end
		table.insert(rows, { label = "All settings back to default", act = function()
			set.reset()
		end })
	elseif tab == 2 then
		for _, a in k.ACTIONS do
			table.insert(rows, {
				label = a.label,
				help = a.help .. " Enter: set a new one, one key or two held together.",
				value = function(): string
					return if k.capturing() == a.id then k.capture_text() else k.name(a.id)
				end,
				act = function()
					k.capture(a.id)
				end,
				red = function(): boolean
					return k.warning_of(a.id) ~= nil
				end,
			})
		end
		table.insert(rows, { label = "All hotkeys back to default", act = function()
			k.defaults()
		end })
	elseif tab == 4 then
		rows = T.Icons.tour.rows(M.rebuild, M.close)
	else
		rows = setting_rows(set.GUN_ROWS)
	end
	at = math.clamp(at, 1, #rows)
end

function M.rebuild(row: number?)
	at = row or at
	build()
end

function M.is_open(): boolean
	return open
end

function M.open()
	open, tab, at = true, 1, 1
	pick = T.Icons.spawns.choosing()
	prep = pick or T.Icons.loadout.prep()
	T.Icons.tour.opened()
	if T.Icons.tour.cur ~= nil then
		tab = 4
	end
	keys().note = ""
	keys().locked = true
	build()
end

function M.close()
	if open then
		open, quiet = false, 0.4
		keys().locked = false
		keys().cancel()
	end
end

-- True on the press and, for the arrows, again while held.
local function hit(code: number, dt: number): boolean
	if not keys().raw(code) then
		held[code] = nil
		return false
	end
	local left = held[code]
	if left == nil then
		held[code] = 0.4
		return true
	end
	left -= dt
	held[code] = left
	if left <= 0.0 and code ~= ENTER and code ~= BACK then
		held[code] = 0.09
		return true
	end
	return false
end

function M.tick(dt: number)
	if T == nil then
		return
	end
	if keys().tap("menu") and not T.Icons.tests.running() then
		if open then
			M.close()
		else
			M.open()
		end
	end
	local typing = open and T.Icons.tour.typing
	if typing then
		for _, c in ALL do
			T.N("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false)
		end
	end
	if open or quiet > 0.0 then
		for _, c in SHUT do
			T.N("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false)
		end
	end
	if not open then
		quiet = math.max(quiet - dt, 0.0)
		return
	end
	if prep and not (if pick then T.Icons.spawns.choosing() else T.Icons.loadout.prep()) then -- the prep or the selector is over
		M.close()
		return
	end
	look += dt
	if pick and rows[at] ~= nil then
		T.Icons.spawns.focus(rows[at].label)
	end
	if prep and not pick and look > 0.3 then
		look = 0.0
		if T.Icons.loadout.changed() then -- another gun is on you: its parts get their rows
			local label, near = if rows[at] ~= nil then rows[at].label else "", 1
			build()
			for i, r in rows do
				near = if r.label == label and math.abs(i - at) < math.abs(near - at) or rows[near].label ~= label and r.label == label then i else near
			end
			at = near
		end
	end
	if typing then
		T.Icons.tour.shift(keys().raw(0x10))
		for _, c in T.Icons.tour.TYPE do
			if hit(c, dt) then
				T.Icons.tour.type_key(c)
			end
		end
		return
	end
	if keys().capturing() ~= nil then
		for _, c in { UP, DOWN, LEFT, RIGHT, ENTER, BACK } do -- what is held now is no press afterwards
			held[c] = 9.0
		end
		return
	end
	local up, down, left, right = hit(UP, dt), hit(DOWN, dt), hit(LEFT, dt), hit(RIGHT, dt)
	local enter, back = hit(ENTER, dt), hit(BACK, dt)
	if back then
		M.close()
		return
	end
	-- Above the first row are the tabs (at = 0).
	if up then
		at = if at <= (if prep then 1 else 0) then #rows else at - 1
	elseif down then
		at = if at >= #rows then (if prep then 1 else 0) else at + 1
	end
	if at == 0 then
		if left or right or enter then
			tab = (tab - 1 + (if left then -1 else 1)) % #TABS + 1
			at = 1
			keys().note = ""
			build()
			at = 0
		end
		return
	end
	local r = rows[at]
	if r.step ~= nil and (left or right or enter) then
		r.step(if left then -1 else 1)
	elseif r.act ~= nil and enter then
		r.act()
	end
end

-- For tests: the menu in words.
function M.words(): string
	if not open then
		return "closed"
	end
	local r = rows[at]
	return string.format("%s > %s%s | %s", if pick then "PICK" elseif prep then "PREP" else TABS[tab], if r == nil then "(tabs)" else r.label, if r ~= nil and r.value ~= nil then ": " .. r.value() else "", keys().note)
end

-- VISE takes colours from 0 to 1.
local function write(ui: any, x: number, y: number, text: string, r: number, g: number, b: number, a: number)
	ui.draw_text(x, y, text, r / 255, g / 255, b / 255, a / 255)
end

-- Screen callback only. True while the menu is on screen.
function M.draw(): boolean
	if T == nil or not open then
		return false
	end
	local ui: any = vise.ui
	local _, vh = ui.viewport_size()
	local k = vh / 1080.0
	local x, y, w, line = 335 * k, (if prep then 150 else 100) * k, 700 * k, 27 * k
	local h = (#rows * 27 + (if prep then 138 else 170)) * k
	ui.draw_rect(x, y, w, h, 0.03, 0.04, 0.05, 0.93, 10 * k)
	ui.draw_rect(x, y, w, 6 * k, 1.0, 0.35, 0.65, 1, 3 * k)
	write(ui, x + 20 * k, y + 20 * k, if pick then T.Icons.spawns.title() elseif prep then T.Icons.loadout.title() else "PROJECT THRAXA", 255, 255, 255, 255)
	for i, name in if prep then {} else TABS do
		local tx = x + (20 + (i - 1) * 168) * k
		if i == tab then
			ui.draw_rect(tx, y + 48 * k, 160 * k, 28 * k, 1.0, 0.35, 0.65, if at == 0 then 0.95 else 0.4, 5 * k)
		end
		write(ui, tx + 12 * k, y + 54 * k, name, 255, 255, 255, if i == tab then 255 else 160)
	end
	local top = y + (if prep then 56 else 88) * k
	for i, r in rows do
		local ry = top + (i - 1) * line
		if i == at then
			ui.draw_rect(x + 12 * k, ry, w - 24 * k, 26 * k, 1, 1, 1, 0.14, 4 * k)
		end
		write(ui, x + 24 * k, ry + 5 * k, r.label, 255, 255, 255, 255)
		if r.value ~= nil then
			local bad = r.red ~= nil and r.red()
			local text = r.value()
			write(ui, x + 390 * k, ry + 5 * k, if i == at and r.step ~= nil then "<  " .. text .. "  >" else text, 255, if bad then 150 else 205, if bad then 60 else 230, 255)
		end
	end
	local foot = top + #rows * line + 12 * k
	local r = rows[at]
	local words = if at == 0 then "Left and right change the page." elseif keys().note ~= "" then keys().note else (r.help or "")
	write(ui, x + 24 * k, foot, words, 255, 225, 120, 255)
	write(ui, x + 24 * k, foot + 28 * k, if keys().capturing() ~= nil then "Hold one or two keys, then let go  |  Backspace: keep the old one"
		else "Arrows: move and change  |  Enter: change  |  Backspace: close" .. (if pick then "" elseif prep then "  |  Prep ends in " .. T.Icons.loadout.time(T.S.setupLeft) elseif tab == 2 or tab == 4 then "" else "  |  changes count from the next match"), 170, 175, 180, 255)
	if pick then
		T.Icons.spawns.draw_map(ui, x + w + 14 * k, y, 420 * k, k)
	end
	return true
end

function M.init(t: any)
	T = t
end

return M
