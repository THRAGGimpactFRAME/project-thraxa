--!strict
-- Loadouts and special gear. Lives in scripts\lib\.
--
-- T (given to G.init): N, player_ped() -> handle?, dbg(msg), me_bot() -> bot?, bot_role(bot) -> role,
--   side() -> "raider"|"guard"|"police".
--
-- "Pick your guns before a match" (G.options / G.choose / G.line; off until G.player is on):
--   a) a chosen gun that you carry is put in your hand, and any other firearm is put away again. Nothing
--      is added or removed for this. Guns you own but do not carry are NOT moved onto you.
--   b) (G.lend, off) a chosen gun you do not own at all is given for the match and taken away again.
--      It is the only thing ever removed: the one record seen to appear after our own give, unchanged.
-- Before anything changes, a journal (what you have: gun records with their parts, ammo, hand) goes into
-- vise.storage; it is cleared only when everything is seen to be back, so the next load finishes the job.
-- Ammo is only ever raised back to the noted count, never lowered. In doubt a gun is LEFT, not removed.
-- Inventory walk after Kerosene (ACDevkit, MIT): +0x00 GUID, +0x10 item, +0x30 quantity, +0x38 children.
-- Carried (on your body) against merely owned, and the give landing on the body only where there is room:
-- Kerosene's research (ACDevkit, MIT).

local G = {}

local STORE, JOURNAL, ON = "thraxa_gear", "thraxa_gear_journal", "thraxa_gear_on"
local REMOVE_REASON, ADD_REASON = 0x8F86DE4F, 0x066532DD
local BUDGET = 150 -- inventory records read per tick
local PASSES = 4
local RETRY = 20.0 -- seconds until an unfinished give-back is tried again
local UNARMED = 0x5595784F
-- The player's part is off until tested in the game (the settings menu uses G.use). Bots get their gear either way.
G.player = false
G.lend = false -- also give a chosen gun you do not own (needs the test in tools/out/notes/gear.md first)

type Gun = { h: number, name: string, class: string }
type Stack = { g: string, item: number, n: number }

local HAND: { Gun } = {
	{ h = 0x5875B5DC, name = "Klose K17", class = "pistol" },
	{ h = 0x362C337E, name = "Girardi ES9", class = "pistol" },
	{ h = 0x9FCAD864, name = "Schlamm DRX", class = "pistol" },
	{ h = 0x63701876, name = "Duke 1922", class = "pistol" },
	{ h = 0x63900E61, name = "Duke Mustang .357", class = "revolver" },
}
local PRIMARY: { Gun } = {
	{ h = 0x9B877501, name = "Vom Feuer VF5", class = "smg" },
	{ h = 0x42A2194A, name = "Schlamm DW-9", class = "smg" },
	{ h = 0x298D4E30, name = "Duke 556", class = "ar" },
	{ h = 0x5DD5E66D, name = "Kozlov KZ-59", class = "ar" },
	{ h = 0xB371B958, name = "Vom Feuer VF-G1", class = "ar" },
	{ h = 0xE685E32F, name = "H&L Mediator", class = "tactical" },
	{ h = 0xF238661C, name = "Moreland 850", class = "shotgun" },
	{ h = 0x8A47693C, name = "Comshot 12", class = "shotgun" },
	{ h = 0xACBF3E81, name = "Hillinger M306", class = "marksman" },
	{ h = 0xC4E9D4ED, name = "Shrewsbury SMS-01", class = "sniper" },
	{ h = 0xD1882243, name = "AdB M350", class = "lmg" },
	{ h = 0xF2FB85F4, name = "Goodwin LMG 6", class = "lmg" },
}
local ALLOWED: { [string]: { [string]: boolean } } = {
	police = { ar = true, tactical = true, shotgun = true, smg = true },
	raider = { ar = true, tactical = true, shotgun = true, smg = true, marksman = true, sniper = true, lmg = true },
	guard = { ar = true, tactical = true, shotgun = true, smg = true, lmg = true },
}
local DEFAULT: { [string]: { number } } = { -- { handgun, primary }: today's bot guns
	police = { 0x5875B5DC, 0x298D4E30 },
	raider = { 0x5875B5DC, 0x9B877501 },
	guard = { 0x5875B5DC, 0x9B877501 },
}

G.FLASH, G.FRAG, G.MOLOTOV, G.C4 = 0x82ACE2D4, 0xC24E18BF, 0x517AB3F0, 0x25EAE03C
local THROWN: { [number]: boolean } = { [G.FLASH] = true, [G.FRAG] = true, [G.MOLOTOV] = true, [G.C4] = true }

local IS_GUN: { [number]: string } = {} -- hash -> name
local SLOT: { [number]: { Gun } } = {} -- hash -> the list it is in
local OURS: { [number]: boolean } = {} -- what the inventory walk keeps
for _, list in { HAND, PRIMARY } do
	for _, g in list do
		IS_GUN[g.h], SLOT[g.h], OURS[g.h] = g.name, list, true
	end
end
for h in THROWN do
	OURS[h] = true
end

local T: any = nil
local choice: { [string]: { number } } = {}
local journal: any = nil
local live: { [string]: boolean } = {} -- lent in this session (never stored)
local queue: { string } = {}
local job: any = nil
local grip: any = nil
local armed = false -- the chosen guns are in force
local inMatch = false
local flushing = false
local retry, watch, fails, pause = 0.0, 0.0, 0, 0.0

-- ---- choice --------------------------------------------------------------------------------
local function find(list: { Gun }, what: any): Gun?
	for _, g in list do
		if g.h == what or g.name == what then
			return g
		end
	end
	return nil
end

-- handgun, primary
function G.choice(side: string): (number, number)
	local d = DEFAULT[side] or DEFAULT.raider
	local allowed = ALLOWED[side] or ALLOWED.raider
	local c = choice[side] or d
	local hand, prim = find(HAND, c[1]), find(PRIMARY, c[2])
	return if hand then hand.h else d[1], if prim and allowed[prim.class] then prim.h else d[2]
end

local function carried(me: string, h: number): boolean
	local ok, got = T.N("WEAPON::IS_PED_CARRYING_WEAPON", "h,u32->b", me, h)
	return ok and got == true
end

local function has(me: string, h: number): boolean
	local ok, got = T.N("WEAPON::HAS_PED_GOT_WEAPON", "h,u32,i32,b->b", me, h, 0, false)
	return ok and got == true
end

-- For the settings menu: { handgun = {...}, primary = {...} }, each { h, name, class, on_you, yours, selected }.
function G.options(side: string): any
	local hand, prim = G.choice(side)
	local me = T.player_ped()
	local out = { handgun = {} :: { any }, primary = {} :: { any } }
	for _, set in { { out.handgun, HAND, hand }, { out.primary, PRIMARY, prim } } :: { any } do
		for _, g in set[2] :: { Gun } do
			if set[2] == HAND or (ALLOWED[side] or ALLOWED.raider)[g.class] then
				local on = me ~= nil and carried(me, g.h)
				table.insert(set[1], { h = g.h, name = g.name, class = g.class, on_you = on, yours = on or (me ~= nil and has(me, g.h)), selected = g.h == set[3] })
			end
		end
	end
	return out
end

-- Gun by hash or name; nil keeps the one chosen. Not during a match.
function G.choose(side: string, primary: any, handgun: any): (boolean, string)
	if inMatch then
		return false, "choose before the match"
	end
	if DEFAULT[side] == nil then
		return false, "no such side"
	end
	local hand, prim = G.choice(side)
	if handgun ~= nil then
		local g = find(HAND, handgun)
		if g == nil then
			return false, "no such handgun"
		end
		hand = g.h
	end
	if primary ~= nil then
		local g = find(PRIMARY, primary)
		if g == nil or not ALLOWED[side][g.class] then
			return false, "not a primary for this side"
		end
		prim = g.h
	end
	choice[side] = { hand, prim }
	pcall(vise.storage.set, STORE, choice)
	return true, "chosen"
end

function G.use(on: boolean)
	G.player = on
	if not on then
		armed, grip = false, nil
	end
	pcall(vise.storage.set, ON, on)
end

function G.line(): string?
	if not G.player then
		return nil
	end
	local hand, prim = G.choice(T.side())
	local me = T.player_ped()
	local function text(h: number): string
		local on = me ~= nil and carried(me, h)
		return (IS_GUN[h] or "?") .. if on then "" else " (not on you)"
	end
	return "GUNS: " .. text(prim) .. " + " .. text(hand)
end

-- ---- who gets the special gear -------------------------------------------------------------
-- The player first if their side has it, then the lowest numbers of that side.
local function chosen(role: string, idx: number, count: number): boolean
	local me = T.me_bot()
	if me ~= nil and T.bot_role(me) == role then
		if idx == me.idx then
			return true
		end
		count -= 1
		return idx <= count + (if me.idx <= count then 1 else 0)
	end
	return idx <= count
end

function G.special(role: string, idx: number): { number }
	if role == "guard" and chosen(role, idx, 2) then
		return { G.MOLOTOV, G.FRAG, G.C4 }
	elseif role == "police" and chosen(role, idx, 1) then
		return { G.FLASH }
	end
	return {}
end

-- Exactly one raider. NOTHING fits a suppressor yet: see the findings file.
function G.suppressed(role: string, idx: number): boolean
	return role == "raider" and chosen(role, idx, 1)
end

-- After equip_bot has given the guns. Ammo stays endless for all a bot carries: with it on per gun
-- only (2026-12-22) the guard stood there with empty guns.
function G.bot_equip(b: any, h: string, _guns: { number })
	local extra = G.special(T.bot_role(b), b.idx)
	if #extra == 0 then
		return
	end
	for _, w in extra do
		T.N("VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", h, w, 1)
	end
end

-- ---- the journal: decisions only, no natives (G.test runs them on a made-up inventory) ---------
-- s (what is there now): { who, hand, records = { {g, item, n, parts} }, carried = {[h]}, has = {[h]}, ammo = {[type]=n} }
-- io: save(journal?) -> stored?, give(h), remove(guid), ammo_now(type) -> n?, set_ammo(type, n), log(text)
-- The journal is stored as JSON: string keys only.
local J = {}

local function owns(s: any, h: number): boolean
	if s.carried[h] or s.has[h] then
		return true
	end
	for _, r in s.records do
		if r.item == h then
			return true
		end
	end
	return false
end

function J.note(s: any): any
	local j: any = { v = 1, who = s.who, hand = s.hand, ammo = {}, owned = {}, carried = {}, before = {}, lent = {} }
	for t, n in s.ammo do
		j.ammo[tostring(t)] = n
	end
	for _, r in s.records do
		j.before[r.g] = { item = r.item, n = r.n, parts = r.parts }
	end
	for h in IS_GUN do
		if owns(s, h) then
			j.owned[tostring(h)] = true
		end
		if s.carried[h] then
			j.carried[tostring(h)] = true
		end
	end
	return j
end

-- Records of this gun that were not there at the note.
local function fresh(j: any, s: any, h: number): { any }
	local out: { any } = {}
	for _, r in s.records do
		if r.item == h and j.before[r.g] == nil then
			table.insert(out, r)
		end
	end
	return out
end

function J.lend(j: any, s: any, h: number, io: any): boolean
	local k = tostring(h)
	if IS_GUN[h] == nil or j.who ~= s.who or j.lent[k] ~= nil or j.owned[k] or owns(s, h) then
		return false
	end
	local n = 0
	for _, g in SLOT[h] do
		if s.carried[g.h] then
			n += 1
		end
	end
	if n >= 2 then -- no free place on the body
		return false
	end
	j.lent[k] = { guid = "", parts = "" }
	if not io.save(j) then -- not written down: not given
		j.lent[k] = nil
		return false
	end
	io.give(h)
	return true
end

-- Writes down which record our give made. Only in the session that gave it.
function J.adopt(j: any, s: any, mine: { [string]: boolean }, io: any)
	if j.who ~= s.who then
		return
	end
	for k, l in j.lent do
		if l.guid == "" and mine[k] then
			local new = fresh(j, s, tonumber(k) :: number)
			if #new == 1 then
				l.guid, l.parts = new[1].g, new[1].parts
				io.save(j)
			end
		end
	end
end

-- "done": all back, journal cleared. "again": something is on its way, look again. "wait": cannot tell now.
function J.restore(j: any, s: any, mine: { [string]: boolean }, io: any): string
	if j.who ~= s.who or (next(j.before) ~= nil and #s.records == 0) then
		return "wait" -- the other character, or the inventory is not there yet
	end
	J.adopt(j, s, mine, io)
	local again = false
	local settled: { string } = {}
	for k, l in j.lent do
		local h = tonumber(k) :: number
		if j.owned[k] then
			table.insert(settled, k)
		elseif l.guid ~= "" then
			local rec: any = nil
			for _, r in s.records do
				if r.g == l.guid and r.item == h then
					rec = r
				end
			end
			if rec ~= nil and j.before[rec.g] == nil and rec.parts == l.parts then
				io.remove(rec.g)
				again = true
			else
				if rec ~= nil then
					io.log(string.format("the lent %08X was changed: left with you", h))
				end
				table.insert(settled, k)
			end
		else
			if #fresh(j, s, h) > 0 then
				io.log(string.format("cannot tell which %08X is the lent one: left with you", h))
				table.insert(settled, k)
			elseif mine[k] then
				again = true -- the give has not arrived yet
			else
				table.insert(settled, k)
			end
		end
	end
	for _, k in settled do
		j.lent[k] = nil
	end
	for t, n in j.ammo do
		local id = tonumber(t) :: number
		local now = io.ammo_now(id)
		if now ~= nil and now < n then
			io.set_ammo(id, n)
		end
	end
	if again then
		io.save(j)
		return "again"
	end
	io.save(nil)
	return "done"
end

-- ---- the player's inventory -----------------------------------------------------------------
local function hex(s: string): string
	return (string.gsub(s, ".", function(c: string)
		return string.format("%02X", string.byte(c))
	end))
end

local function unhex(s: string): string
	return (string.gsub(s, "%x%x", function(c: string)
		return string.char(tonumber(c, 16) :: number)
	end))
end

local function record(inv: number, guid: string): buffer?
	local g, r = buffer.create(32), buffer.create(128)
	buffer.writestring(g, 0, guid)
	local ok, got = T.N("INVENTORY::INVENTORY_GET_INVENTORY_ITEM", "i32,buf,buf,b->b", inv, g, r, false)
	return if ok and got == true then r else nil
end

local function new_walk(): any
	local me = T.player_ped()
	if me == nil then
		return nil
	end
	local ok, inv = T.N("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", me)
	if not ok or type(inv) ~= "number" or inv == 0 or inv == -1 then
		return nil
	end
	local g = buffer.create(32)
	local okw, gotw = T.N("INVENTORY::INVENTORY_GET_GUID_FROM_ITEMID", "i32,buf,u32,u32,buf->b", inv, buffer.create(32), 0x350BCC77, 0x3DABBFA7, g)
	if not okw or gotw ~= true then
		return nil
	end
	local root = buffer.readstring(g, 0, 16)
	for _ = 1, 16 do
		local r = record(inv, root)
		local up = if r ~= nil then buffer.readstring(r, 0x14, 16) else string.rep("\0", 16)
		if up == string.rep("\0", 16) then
			break
		end
		root = up
	end
	local r = record(inv, root)
	if r == nil then
		return nil
	end
	return { inv = inv, seen = 0, found = {} :: { Stack }, stack = { { g = root, kids = buffer.readu32(r, 0x38), i = 0 } } }
end

-- true when the whole inventory has been read, nil when it is too large to trust.
local function walk(w: any, budget: number): boolean?
	while budget > 0 and #w.stack > 0 do
		local top = w.stack[#w.stack]
		if top.i >= top.kids then
			table.remove(w.stack)
			continue
		end
		budget -= 1
		w.seen += 1
		if w.seen > 40000 then
			return nil
		end
		local g, r = buffer.create(32), buffer.create(128)
		buffer.writestring(g, 0, top.g)
		local ok, got = T.N("INVENTORY::_INVENTORY_GET_INVENTORY_ITEM_CHILD", "i32,buf,i32,buf->b", w.inv, g, top.i, r)
		top.i += 1
		if ok and got == true then
			local item, kids = buffer.readu32(r, 0x10), buffer.readu32(r, 0x38)
			local guid = buffer.readstring(r, 0, 16)
			local owner = top.owner -- the gun this record is a part of
			if owner ~= nil then
				table.insert(owner.partList, string.format("%08X", item))
			end
			if OURS[item] then
				local rec = { g = hex(guid), item = item, n = buffer.readu32(r, 0x30), parts = "", partList = {} :: { string } }
				table.insert(w.found, rec)
				if IS_GUN[item] then
					owner = rec
				end
			end
			if kids > 0 and kids < 20000 and #w.stack < 9 and item ~= 0x350BCC77 then -- not the wardrobe
				table.insert(w.stack, { g = guid, kids = kids, i = 0, owner = owner })
			elseif kids > 0 and owner ~= nil then
				table.insert(owner.partList, "MORE")
			end
		end
	end
	if #w.stack == 0 then
		for _, rec in w.found do
			table.sort(rec.partList)
			rec.parts = table.concat(rec.partList, ",")
		end
		return true
	end
	return false
end

local function in_hand(): number
	local me, b = T.player_ped(), buffer.create(16)
	if me ~= nil then
		T.N("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", me, b, 0, false)
	end
	return buffer.readu32(b, 0)
end

local function ammo_of(me: string, t: number): number?
	local ok, n = T.N("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", me, t)
	return if ok and type(n) == "number" and n >= 0 then n else nil
end

local function snapshot(w: any): any
	local me = T.player_ped()
	if me == nil then
		return nil
	end
	local okm, model = T.N("ENTITY::GET_ENTITY_MODEL", "h->u64", me)
	if not okm then
		return nil
	end
	local s: any = { who = tostring(model), hand = in_hand(), records = w.found, carried = {}, has = {}, ammo = {} }
	for h in IS_GUN do
		s.carried[h] = carried(me, h) or nil
		s.has[h] = has(me, h) or nil
		local ok, t = T.N("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", me, h)
		if ok and type(t) == "number" and t ~= 0 then
			s.ammo[t] = ammo_of(me, t)
		end
	end
	return s
end

local function store(j: any): boolean
	local ok, kept = pcall(vise.storage.set, JOURNAL, j or false)
	local done = ok and kept ~= false
	if done then
		journal = j
		if j == nil then
			table.clear(live)
		end
	end
	return done
end

local IO = {
	save = store,
	give = function(h: number)
		local me = T.player_ped()
		if me ~= nil then
			T.dbg(string.format("gear: lending %s", IS_GUN[h]))
			T.N("VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", me, h, 1)
		end
	end,
	remove = function(guid: string)
		local me = T.player_ped()
		if me ~= nil then
			local b = buffer.create(32)
			buffer.writestring(b, 0, unhex(guid))
			T.dbg("gear: taking the lent gun back, record " .. guid)
			T.N("WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID", "h,buf,u32->i32", me, b, REMOVE_REASON)
		end
	end,
	ammo_now = function(t: number): number?
		local me = T.player_ped()
		return if me ~= nil then ammo_of(me, t) else nil
	end,
	set_ammo = function(t: number, n: number)
		local me = T.player_ped()
		if me ~= nil then
			T.N("WEAPON::SET_PED_AMMO_BY_TYPE", "h,u32,i32,u32->", me, t, n, ADD_REASON)
		end
	end,
	log = function(text: string)
		T.dbg("gear: " .. text)
	end,
}

local function hold(h: number)
	local me = T.player_ped()
	if me ~= nil then
		T.N("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,i32,i32,i32,i32,i32->", me, h, 1, 0, 0, 0, 0)
	end
end

-- One second after the order: is it in the hand? If not, the same gun by its own number (GUID).
local function grip_tick(dt: number)
	if grip == nil then
		return
	end
	grip.t += dt
	if grip.t < 1.5 then
		return
	end
	local me, now = T.player_ped(), in_hand()
	T.dbg(string.format("gear: wanted %08X, in hand %08X (try %d)", grip.item, now, grip.n))
	if me == nil or now == grip.item or grip.n >= 3 then
		grip = nil
		return
	end
	grip.t = 0.0
	grip.n += 1
	for _, s in grip.found do
		if s.item == grip.item then
			local b = buffer.create(32)
			buffer.writestring(b, 0, unhex(s.g))
			T.N("WEAPON::SET_CURRENT_PED_WEAPON_BY_GUID", "h,buf,b,i32,b,b,i32->", me, b, true, 0, false, false, 0)
			return
		end
	end
end

-- While the match runs: a firearm that is not one of the two chosen is swapped for a chosen one you carry.
-- Fists, melee and throwables stay usable.
local function watch_tick(dt: number)
	if not (armed and G.player and inMatch) or grip ~= nil then
		return
	end
	pause -= dt
	watch += dt
	if watch < 0.5 or pause > 0.0 then
		return
	end
	watch = 0.0
	local me, b = T.player_ped(), T.me_bot()
	if me == nil or b == nil then
		return
	end
	local ok, gun = T.N("WEAPON::IS_PED_ARMED", "h,i32->b", me, 4)
	local now = in_hand()
	local hand, prim = G.choice(T.bot_role(b))
	local onHand, onPrim = carried(me, hand), carried(me, prim)
	if not (ok and gun == true) or now == 0 or now == UNARMED or (now == hand and onHand) or (now == prim and onPrim) then
		fails = 0
		return
	end
	local want = if SLOT[now] == HAND and onHand then hand elseif onPrim then prim elseif onHand then hand else 0
	if want == 0 then
		return -- neither is on you: your own guns stay usable
	end
	hold(want)
	fails += 1
	if fails >= 4 then
		T.dbg(string.format("gear: the game keeps %08X in hand; trying again in 10 s", now))
		fails, pause = 0, 10.0
	end
end

-- Only reads and logs: everything you have of the listed items, with parts, ammo and hand.
local function look(s: any)
	for _, r in s.records do
		T.dbg(string.format("gear look: %s %08X x%d record %s carried %s parts [%s]", IS_GUN[r.item] or "throwable", r.item, r.n, r.g, tostring(s.carried[r.item] == true), r.parts))
	end
	local at = {}
	for t, n in s.ammo do
		table.insert(at, string.format("%08X %d", t, n))
	end
	local on = {}
	for h in s.carried do
		table.insert(on, IS_GUN[h])
	end
	T.dbg(string.format("gear look: in hand %08X | on you: %s | ammo %s | %d records | journal %s", s.hand, table.concat(on, ", "), table.concat(at, ", "), #s.records, if journal then "waiting" else "none"))
end

-- One job at a time: "look", "note", "equip" (each round), "restore". Returns when idle or waiting.
local function step(budget: number)
	if job == nil then
		local what = table.remove(queue, 1)
		if what == nil then
			return
		end
		if what == "note" and journal ~= nil then -- not yet given back: the older note stays the true one
			return
		end
		if (what == "equip" or what == "restore") and journal == nil then
			return
		end
		job = { what = what, pass = 1, wait = 0, walk = nil }
	end
	if job.wait > 0 then
		job.wait -= 1
		return
	end
	if job.walk == nil then
		job.walk = new_walk()
	end
	local done: boolean? = nil
	local s: any = nil
	if job.walk ~= nil then
		done = walk(job.walk, budget)
		if done == false then
			return
		end
		if done then
			s = snapshot(job.walk)
		end
	end
	if s == nil then
		T.dbg("gear " .. job.what .. ": the inventory could not be read, nothing given or removed")
		if job.what == "note" then
			table.clear(queue) -- without a note nothing may be given
		elseif job.what == "restore" then
			retry = RETRY
		end
		job = nil
		return
	end
	if job.what == "look" then
		look(s)
	elseif job.what == "note" then
		if store(J.note(s)) then
			look(s)
		else
			T.dbg("gear: the note could not be stored, nothing will be given")
			table.clear(queue)
		end
	elseif job.what == "equip" then
		J.adopt(journal, s, live, IO)
		if job.pass == 1 and G.lend then
			local me = T.me_bot()
			local lent = false
			if me ~= nil then
				local hand, prim = G.choice(T.bot_role(me))
				for _, h in { hand, prim } do
					if J.lend(journal, s, h, IO) then
						live[tostring(h)], lent = true, true
						break -- one at a time: the next look shows the room that is left
					end
				end
			end
			if lent then
				job.pass, job.wait, job.walk = 2, 90, nil -- the give is asynchronous
				return
			end
		end
		if job.pass > 1 then
			for k in journal.carried do
				if not s.carried[tonumber(k) :: number] then
					G.lend = false
					T.dbg("gear: WARNING a gun left your body after the give (" .. k .. "): no more lending")
				end
			end
			if job.pass < PASSES then
				job.pass += 1
				job.wait, job.walk = 30, nil
				local me = T.me_bot()
				if G.lend and me ~= nil then
					local hand, prim = G.choice(T.bot_role(me))
					for _, h in { hand, prim } do
						if J.lend(journal, s, h, IO) then
							live[tostring(h)] = true
							job.wait = 90
							break
						end
					end
				end
				return
			end
		end
		for k, l in journal.lent do
			if l.guid == "" then
				live[k] = nil -- it did not arrive in time: a later new gun is not taken for it
			end
		end
		local me = T.me_bot()
		if me ~= nil then
			local hand, prim = G.choice(T.bot_role(me))
			local want = if s.carried[prim] then prim elseif s.carried[hand] then hand else 0
			armed, fails, pause = true, 0, 0.0
			if want ~= 0 then
				hold(want)
				grip = { item = want, t = 0.0, n = 1, found = s.records }
			end
		end
	else
		local back = journal.hand
		local result = J.restore(journal, s, live, IO)
		if result == "again" and job.pass < PASSES and not flushing then
			job.pass += 1
			job.wait, job.walk = 90, nil -- the remove is asynchronous: look again
			return
		end
		T.dbg("gear restore: " .. result)
		if result == "done" then
			if back ~= 0 then
				hold(back)
			end
		else
			retry = RETRY -- the journal stays
		end
	end
	job = nil
end

-- ---- hooks ---------------------------------------------------------------------------------
function G.look()
	table.insert(queue, "look")
end

function G.match_start()
	inMatch = true
	table.insert(queue, "note")
end

function G.round_start()
	if G.player then
		armed, grip = false, nil
		table.insert(queue, "equip")
	end
end

function G.match_end()
	inMatch, armed, grip = false, false, nil
	if job ~= nil and job.what ~= "restore" then
		job = nil
	end
	table.clear(queue)
	table.insert(queue, "restore")
end

-- On unload no more ticks come: read and put back now. A removal cannot be checked here, so the
-- journal stays in storage and the next load looks once more.
function G.flush()
	flushing = true
	for _ = 1, 4 do
		if job == nil and #queue == 0 then
			break
		end
		if job ~= nil then
			job.wait = 0
		end
		step(100000)
	end
	flushing = false
end

function G.tick(dt: number, active: boolean)
	inMatch = active
	if not active and journal ~= nil and job == nil and #queue == 0 then
		retry -= dt
		if retry <= 0.0 then
			retry = RETRY
			table.insert(queue, "restore")
		end
	end
	step(BUDGET)
	grip_tick(dt)
	watch_tick(dt)
end

function G.init(t: any)
	T = t
	local ok, kept = pcall(vise.storage.get, STORE)
	if ok and type(kept) == "table" then
		for side, c in kept :: any do
			if DEFAULT[side] and type(c) == "table" then
				choice[side] = c
			end
		end
	end
	local ok2, on = pcall(vise.storage.get, ON)
	G.player = ok2 and on == true
	local ok3, owed = pcall(vise.storage.get, JOURNAL)
	if ok3 and type(owed) == "table" and (owed :: any).v == 1 then
		local j = owed :: any
		j.ammo, j.owned, j.carried = j.ammo or {}, j.owned or {}, j.carried or {}
		j.before, j.lent = j.before or {}, j.lent or {}
		journal = j
		table.insert(queue, "restore")
	end
end

-- ---- checks: the journal on a made-up inventory, broken off at every step. Touches nothing of the game. --
function G.test(): { { any } }
	local out: { { any } } = {}
	local A, B, X = HAND[1].h, PRIMARY[1].h, PRIMARY[3].h -- two you own, one you do not
	local AMMO = 7

	local function copy(v: any): any
		if type(v) ~= "table" then
			return v
		end
		local c = {}
		for k, x in v do
			c[k] = copy(x)
		end
		return c
	end
	local function world(): any
		return { who = "jason", n = 0, ammo = 100, records = {
			{ g = "A1", item = A, n = 1, parts = "SIGHT" }, { g = "B1", item = B, n = 1, parts = "DRUM" } } }
	end
	local function snap(w: any): any
		local s: any = { who = w.who, hand = A, records = copy(w.records), carried = {}, has = {}, ammo = { [AMMO] = w.ammo } }
		for _, r in w.records do
			s.carried[r.item], s.has[r.item] = true, true
		end
		return s
	end
	-- crash: stop at the crashAt-th effect, after it happened (done = true) or instead of it
	local function make(w: any, disk: any, crashAt: number, done: boolean): any
		local count = 0
		local function effect(f: () -> ())
			count += 1
			if count == crashAt then
				if done then
					f()
				end
				error("stop")
			end
			f()
		end
		return {
			save = function(j: any): boolean
				if disk.broken then
					return false
				end
				effect(function()
					disk.j = copy(j)
				end)
				return true
			end,
			give = function(h: number)
				effect(function()
					w.n += 1
					table.insert(w.records, { g = "G" .. w.n, item = h, n = 1, parts = "STOCK" })
				end)
			end,
			remove = function(g: string)
				effect(function()
					for i, r in w.records do
						if r.g == g then
							table.remove(w.records, i)
							break
						end
					end
				end)
			end,
			ammo_now = function(_t: number): number?
				return w.ammo
			end,
			set_ammo = function(_t: number, n: number)
				effect(function()
					w.ammo = n
				end)
			end,
			log = function(_text: string) end,
		}
	end
	local function match(w: any, io: any, mine: any)
		local j = J.note(snap(w))
		if not io.save(j) then
			return
		end
		mine[tostring(X)] = true
		J.lend(j, snap(w), X, io)
		J.lend(j, snap(w), A, io) -- owned: must do nothing
		J.adopt(j, snap(w), mine, io)
		w.ammo -= 30
		for _ = 1, 4 do
			if J.restore(j, snap(w), mine, io) ~= "again" then
				break
			end
		end
	end
	local function reload(w: any, disk: any): string
		local result = "done"
		for _ = 1, 4 do
			local j = copy(disk.j)
			if j == nil then
				break
			end
			result = J.restore(j, snap(w), {}, make(w, disk, 0, false))
			if result ~= "again" then
				break
			end
		end
		return result
	end
	local function count(w: any, item: number): number
		local n = 0
		for _, r in w.records do
			if r.item == item then
				n += 1
			end
		end
		return n
	end
	local function intact(w: any): boolean
		local a, b = false, false
		for _, r in w.records do
			a = a or (r.g == "A1" and r.parts == "SIGHT")
			b = b or (r.g == "B1" and r.parts == "DRUM")
		end
		return a and b
	end
	local function check(ok: boolean, text: string)
		table.insert(out, { ok, "gear journal: " .. text })
	end

	do
		local w, disk = world(), {} :: any
		match(w, make(w, disk, 0, false), {})
		check(intact(w) and #w.records == 2 and w.ammo == 100 and disk.j == nil, "a whole match leaves what you had")
	end
	local lost, left, steps = 0, 0, 0
	for _, done in { false, true } do
		for at = 1, 30 do
			local w, disk = world(), {} :: any
			local ran = pcall(match, w, make(w, disk, at, done), {})
			if ran then
				break
			end
			steps += 1
			reload(w, disk)
			if not intact(w) or w.ammo ~= 100 or disk.j ~= nil then
				lost += 1
			end
			if count(w, X) > 1 or #w.records > 3 then
				left += 1
			end
		end
	end
	check(steps >= 8 and lost == 0, string.format("stopped at every step (%d): nothing of yours lost (%d wrong)", steps, lost))
	check(left == 0, "stopped at every step: at most the one lent gun left over")

	-- the game stops right after the gun is lent and written down (3rd to 4th effect), then:
	local function stopped(at: number): (any, any)
		local w, disk = world(), {} :: any
		pcall(match, w, make(w, disk, at, true), {})
		return w, disk
	end
	do
		local w, disk = stopped(4)
		reload(w, disk)
		check(intact(w) and count(w, X) == 0 and disk.j == nil, "after a restart the written-down lent gun is taken back")
		w, disk = stopped(4)
		for _, r in w.records do
			r.g = r.g .. "new"
		end
		reload(w, disk)
		check(#w.records == 3 and disk.j == nil, "new record numbers after a restart: nothing removed")
		w, disk = stopped(4)
		w.records[3].parts = "STOCK,SCOPE"
		reload(w, disk)
		check(count(w, X) == 1 and disk.j == nil, "a lent gun you changed stays with you")
		w, disk = stopped(4)
		table.remove(w.records) -- the save did not keep the lent gun; you got your own one later
		table.insert(w.records, { g = "BOUGHT", item = X, n = 1, parts = "STOCK" })
		reload(w, disk)
		check(count(w, X) == 1 and disk.j == nil, "your own later copy is not removed")
		w, disk = stopped(2) -- written down, never given; then you got one
		table.insert(w.records, { g = "BOUGHT", item = X, n = 1, parts = "STOCK" })
		reload(w, disk)
		check(count(w, X) == 1, "a gun never given is never taken")
		w, disk = stopped(4)
		w.who = "lucia"
		check(reload(w, disk) == "wait" and disk.j ~= nil and #w.records == 3, "the other character: nothing done, journal kept")
		w.who, w.records = "jason", {}
		check(reload(w, disk) == "wait" and disk.j ~= nil, "inventory not there yet: journal kept")
	end
	do
		local w, disk = world(), { broken = true } :: any
		match(w, make(w, disk, 0, false), {})
		check(#w.records == 2, "storage fails: nothing is given")
	end
	return out
end

return G
