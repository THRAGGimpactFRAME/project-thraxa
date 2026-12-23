--!strict
-- The countdown at the top of the screen, and what you pick during the prep: your guns and who carries
-- the team's special items. Lives in scripts\lib\. The rows are drawn by thraxa_menu.luau.
local L = {}

type Row = { label: string, value: (() -> string)?, step: ((number) -> ())?, act: (() -> ())?, help: string? }

local T: any = nil
local FONT = "lib/thraxa_hud.ttf" -- bold italic, made from Figtree (tools/make_font.py); VISE only loads fonts under scripts
local fonts: { [number]: number } = {} -- size -> font
local triedAt = 0 -- the screen height the fonts were made for
local calledAt = -100.0 -- when the police were sent
local wasCalled = false
local own: { round: number, items: { [number]: { before: number, kind: number } } } = { round = -1, items = {} }
local packed = -1 -- the round your own special items were handed out in

local NAME: { [string]: string } = { guard = "Demo pack", police = "Flashbang", raider = "Suppressor" }
local HELP: { [string]: string } = {
	guard = "A molotov, a grenade and a C4. Left and right hand it to someone else on your team.",
	police = "Left and right hand it to another officer.",
	raider = "Only this raider may use a suppressor (Muzzle). Left and right hand it on.",
}

-- ---- countdown ------------------------------------------------------------------------------------

function L.time(sec: number): string
	local s = math.max(0, math.ceil(sec - 0.001))
	return string.format("%d:%02d", s // 60, s % 60)
end

-- What the clock says, or nil. Pure: st = { active, setup, police, hit, sent, left, since }
function L.clock(st: any): string?
	if st.pick ~= nil then
		return "PICK YOUR SPAWN  " .. L.time(st.pick)
	elseif not st.active then
		return nil
	elseif st.setup > 0 then
		return "PREP TIME  " .. L.time(st.setup)
	elseif not st.police then
		return nil
	elseif st.sent then
		return if st.since < 5.0 then "POLICE DISPATCHED" else nil
	elseif st.hit then
		return "POLICE IN  " .. L.time(st.left)
	end
	return nil
end

local function words(): string?
	local S = T.S
	return L.clock({
		pick = T.Icons.spawns.left(),
		active = S.active and S.state == "active", setup = S.setupLeft, police = T.Icons.set.police(), hit = S.firstHit,
		sent = S.dispatchStarted, left = T.CFG.POLICE_DELAY - math.max(S.policeTimer, 0.0), since = S.clock - calledAt,
	})
end

-- White, bold, italic, black outline, nothing behind it.
local function outlined(ui: any, cx: number, y: number, text: string, size: number, edge: number)
	local font = fonts[size]
	local pushed = false
	if font ~= nil then
		local ok, got = pcall(ui.push_font, font)
		pushed = ok and got ~= false
	end
	local w = 0.0
	if type(ui.measure_text) == "function" then
		local ok, tw = pcall(ui.measure_text, text)
		w = if ok and type(tw) == "number" then tw else 0.0
	end
	local x = cx - w / 2
	for _, d in { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { -0.7, -0.7 }, { 0.7, -0.7 }, { -0.7, 0.7 }, { 0.7, 0.7 } } do
		ui.draw_text(x + d[1] * edge, y + d[2] * edge, text, 0, 0, 0, 255)
	end
	ui.draw_text(x, y, text, 255, 255, 255, 255)
	if pushed then
		pcall(ui.pop_font)
	end
end

-- Screen callback only.
function L.draw()
	if T == nil then
		return
	end
	local text = words()
	if text == nil then
		return
	end
	local ui: any = vise.ui
	local vw, vh = ui.viewport_size()
	local k = vh / 1080.0
	local big, small = math.floor(44 * k), math.floor(20 * k)
	outlined(ui, vw / 2, 84 * k, text, big, 2.5 * k)
	if T.S.setupLeft > 0 and not T.Icons.menu.is_open() then
		outlined(ui, vw / 2, 134 * k, T.Icons.keys.text("{menu}: your loadout"), small, 1.5 * k)
	end
end

local function make_fonts()
	local ui: any = vise.ui
	local ok, _, vh = pcall(ui.viewport_size)
	if not ok or type(vh) ~= "number" or vh < 64 or vh == triedAt then
		return
	end
	triedAt = vh
	if type(ui.load_font) ~= "function" or type(ui.push_font) ~= "function" then
		return
	end
	for _, at in { 44, 20 } do
		local size = math.floor(at * vh / 1080.0)
		local okf, id = pcall(ui.load_font, FONT, size)
		if okf and type(id) == "number" then
			fonts[size] = id
		end
		T.dbg(string.format("countdown font %d: %s", size, tostring(id)))
	end
end

-- ---- who carries what -----------------------------------------------------------------------------

function L.prep(): boolean
	return T ~= nil and T.S.active and T.S.state == "active" and T.S.setupLeft > 0 and T.me_bot() ~= nil
end

local function team(role: string): { any }
	local out = {}
	for _, b in T.S.bots do
		if T.bot_role(b) == role and not b.dead then
			table.insert(out, b)
		end
	end
	table.sort(out, function(a: any, b: any): boolean
		return a.idx < b.idx
	end)
	return out
end

local function by_idx(role: string, idx: number): any
	for _, b in team(role) do
		if b.idx == idx then
			return b
		end
	end
	return nil
end

local function who(b: any): string
	return if b == nil then "-" elseif b.isPlayer then "You" else string.format("%s %d", string.gsub(T.bot_role(b), "^%l", string.upper), b.idx)
end

local function count(me: string, kind: number): number
	local ok, n = T.N("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", me, kind)
	return if ok and type(n) == "number" and n >= 0 then n else 0
end

-- Lent items still to be given back: item -> how many you had. Stored, so a script restart settles it too.
local OWED = "thraxa_loadout_owed"
local owed: { [number]: number } = {}
local function keep_owed()
	local out: { [string]: number } = {}
	for w, n in owed do
		out[string.format("%08X", w)] = n
	end
	pcall(vise.storage.set, OWED, out)
end

local look: { { w: number, t: number, n: number } } = {} -- a moment later: did it arrive?

-- Your own: what you had of it is noted first, and nothing is ever taken below that.
local function give_me(items: { number })
	local me = T.player_ped()
	if me == nil then
		return
	end
	for _, w in items do
		local ok, kind = T.N("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", me, w)
		if ok and type(kind) == "number" and own.items[w] == nil then
			local before = owed[w] or count(me, kind)
			T.N("VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", me, w, 1)
			own.items[w] = { before = before, kind = kind }
			table.insert(look, { w = w, t = 1.5, n = 0 })
			owed[w] = before
			keep_owed()
		end
	end
end

local function look_tick(dt: number)
	local q, me = look[1], T.player_ped()
	if q == nil or me == nil then
		return
	end
	q.t -= dt
	local o = own.items[q.w]
	if o == nil then
		table.remove(look, 1)
	elseif q.t <= 0.0 then
		local n = count(me, o.kind)
		local _, has = T.N("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", me, q.w, 0, false)
		T.dbg(string.format("loadout: you got %08X (had %d, now %d, carried %s, look %d)", q.w, o.before, n, tostring(has), q.n + 1))
		if n == 0 and q.n < 4 then -- the item came without its one piece
			T.N("WEAPON::SET_PED_AMMO_BY_TYPE", "h,u32,i32,u32->", me, o.kind, 1, 0x8F86DE4F)
			q.n, q.t = q.n + 1, 1.0
		else
			table.remove(look, 1)
		end
	end
end

function L.take_mine()
	local me = T.player_ped()
	if me == nil then
		return
	end
	for w, o in own.items do
		local now = count(me, o.kind)
		T.Icons.x.goods_do(string.format("back %08X %d", w, o.before))
		T.dbg(string.format("loadout: %08X goes back (%d, you had %d)", w, now, o.before))
	end
	own.items = {}
end

-- The next living teammate after `from` who has no pack yet. Pure.
function L.next_holder(crew: { number }, holders: { number }, from: number, dir: number): number?
	local at = table.find(crew, from) or 1
	for k = 1, #crew - 1 do
		local idx = crew[(at - 1 + k * dir) % #crew + 1]
		if table.find(holders, idx) == nil then
			return idx
		end
	end
	return nil
end

function L.pass(role: string, k: number, dir: number)
	local gear = T.Icons.gear
	local holders = gear.holders(role)
	local crew: { number } = {}
	for _, b in team(role) do
		table.insert(crew, b.idx)
	end
	local to = L.next_holder(crew, holders, holders[k], dir)
	if to == nil then
		return
	end
	local a, b = by_idx(role, holders[k]), by_idx(role, to)
	holders[k] = to
	if a ~= nil and a.isPlayer then
		L.take_mine()
	end
	if b ~= nil and b.isPlayer then
		give_me(gear.special(role, to))
	elseif b ~= nil and b.handle ~= nil and T.valid(b.handle) then
		gear.bot_equip(b, b.handle, {})
	end
	if role == "raider" then
		gear.refresh(0.6)
	end
	T.dbg(string.format("loadout: %s %d passed from %s to %s", role, k, who(a), who(b)))
end

-- ---- the rows of the prep page ----------------------------------------------------------------------

local function gun_row(label: string, what: string, role: string): Row
	local function carried(): { any }
		return T.Icons.gear.may_pick(role, what)
	end
	return {
		label = label,
		help = "Guns you own that this side may use. One you do not carry is lent, with standard parts.",
		value = function(): string
			local list = carried()
			for _, g in list do
				if g.selected then
					return if g.on_you then g.name else g.name .. " (coming)"
				end
			end
			return if #list == 0 then "you have none" else "pick one"
		end,
		step = function(dir: number)
			local list, at = carried(), 0
			for i, g in list do
				at = if g.selected then i else at
			end
			if #list > 0 then
				local g = list[if at == 0 then (if dir > 0 then 1 else #list) else (at - 1 + dir) % #list + 1]
				T.Icons.gear.pick(role, if what == "primary" then g.h else nil, if what == "handgun" then g.h else nil)
			end
		end,
	}
end

-- The parts of a gun you carry. The rows are made again when something changed (L.changed).
local function part_rows(out: { Row }, h: number)
	local gear = T.Icons.gear
	for _, p in gear.parts(h) do
		local at = p.now
		table.insert(out, {
			label = "   " .. p.kind,
			help = "Parts you own for this gun. After the match they are as they were before.",
			value = function(): string
				return p.list[at].name
			end,
			step = function(dir: number)
				at = (at - 1 + dir) % #p.list + 1
				gear.pick_part(h, p.kind, p.list[at].item)
			end,
		})
	end
end

-- True when the page must be made again: another gun on you, other parts.
local shown = ""
local function parts_text(): string
	local me = T.me_bot()
	if me == nil then
		return ""
	end
	local out = {}
	local hand, prim = T.Icons.gear.choice(T.bot_role(me))
	for _, h in { prim, hand } do
		for _, p in T.Icons.gear.parts(h) do
			table.insert(out, string.format("%X %s %d", h, p.kind, #p.list))
		end
	end
	return table.concat(out, ",")
end
function L.changed(): boolean
	return parts_text() ~= shown
end

function L.rows(): { Row }
	local me = T.me_bot()
	local role = T.bot_role(me)
	local hand, prim = T.Icons.gear.choice(role)
	shown = parts_text()
	local out: { Row } = { gun_row("Weapon", "primary", role) }
	part_rows(out, prim)
	table.insert(out, gun_row("Pistol", "handgun", role))
	part_rows(out, hand)
	if NAME[role] ~= nil then
		local holders = T.Icons.gear.holders(role)
		for k in holders do
			table.insert(out, {
				label = NAME[role] .. (if #holders > 1 then " " .. k else ""),
				help = HELP[role],
				value = function(): string
					return who(by_idx(role, holders[k]))
				end,
				step = function(dir: number)
					L.pass(role, k, dir)
				end,
			})
		end
	end
	return out
end

function L.title(): string
	local me = T.me_bot()
	return if me == nil then "YOUR LOADOUT" else "YOUR LOADOUT: " .. string.upper(T.bot_role(me))
end

-- ---- every tick -------------------------------------------------------------------------------------

function L.tick(dt: number)
	if T == nil then
		return
	end
	local S = T.S
	make_fonts()
	look_tick(dt)
	local done = T.Icons.x.goods.backDone
	if done ~= nil then
		T.Icons.x.goods.backDone = nil
		if own.items[done] == nil then
			owed[done] = nil
			keep_owed()
			T.dbg(string.format("loadout: %08X is back to what you had", done))
		end
	end
	if S.dispatchStarted and not wasCalled then
		calledAt = S.clock
	end
	wasCalled = S.dispatchStarted
	if next(own.items) ~= nil and (not S.active or S.round ~= own.round) then
		L.take_mine()
	end
	-- Your own special items, at the start of the prep (not in the self-test: it counts what you carry).
	if L.prep() and packed ~= S.round and not T.Icons.x.forced and not S.lootTest then
		packed, own.round = S.round, S.round
		local me = T.me_bot()
		give_me(T.Icons.gear.special(T.bot_role(me), me.idx))
	elseif not S.active then
		packed = -1
	end
end

function L.unload()
	if T ~= nil and next(own.items) ~= nil then
		L.take_mine()
	end
end

function L.init(t: any)
	T = t
	local ok, kept = pcall(vise.storage.get, OWED)
	if ok and type(kept) == "table" then
		for h, n in kept :: any do
			local w = tonumber(h, 16)
			if w ~= nil and type(n) == "number" then
				owed[w] = n
				T.Icons.x.goods_do(string.format("back %08X %d", w, n))
			end
		end
	end
end

-- Pure checks: no game calls.
function L.test(): { { any } }
	local st = { active = true, setup = 24.2, police = true, hit = false, sent = false, left = 60.0, since = 99.0 } :: any
	local out: { { any } } = {}
	table.insert(out, { L.clock(st) == "PREP TIME  0:25", "countdown: prep" })
	st.setup = 0.0
	table.insert(out, { L.clock(st) == nil, "countdown: nothing before the first hit" })
	st.hit, st.left = true, 59.4
	table.insert(out, { L.clock(st) == "POLICE IN  1:00", "countdown: police on the clock" })
	st.sent, st.since = true, 2.0
	table.insert(out, { L.clock(st) == "POLICE DISPATCHED", "countdown: police sent" })
	st.police = false
	table.insert(out, { L.clock(st) == nil, "countdown: no police in a 5v5" })
	st.pick = 12.0
	table.insert(out, { L.clock(st) == "PICK YOUR SPAWN  0:12", "countdown: spawn selector" })
	table.insert(out, { L.next_holder({ 1, 2, 3, 4, 5 }, { 1, 2 }, 1, 1) == 3 and L.next_holder({ 1, 2, 3 }, { 1, 2 }, 1, -1) == 3
		and L.next_holder({ 1, 2 }, { 1, 2 }, 1, 1) == nil, "passing skips those who have one" })
	return out
end

return L
