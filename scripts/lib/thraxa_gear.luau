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
G.quiet = function(): boolean -- true in the self-test: your guns are left alone (set by the main script)
	return false
end
G.lend = true -- a chosen gun you own but do not carry: a clean copy for the match, taken back after it
local PARTS: any = require("thraxa_parts") -- KIND: slot -> "Muzzle"..., NAME: part -> its name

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
local AMMO_BOX = 0x4F31C2D3 -- the inventory branch that holds the bullets, by kind (seen in game 2026-12-23)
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
local soon: number? = nil -- seconds until your guns are looked at again
local picks: { [number]: { [string]: number } } = {} -- gun -> kind -> the part you picked (0 = none), this match
local seen: { any } = {} -- the gun records of the last look
local onYou: { [number]: boolean } = {} -- guns on your body, looked at twice a second during a match
local bodyAt = 0.0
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
G.perk = { guard = 2, police = 1 } :: { [string]: number } -- how many of a team have theirs (menu: loadouts)
local function chosen(role: string, idx: number, count: number): boolean
	if count <= 0 then
		return false
	end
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

-- Who has a pack this round: by the rule above, then as passed on during the prep.
local held: { [string]: { number } } = {}
function G.holders(role: string): { number }
	local list = held[role]
	if list == nil then
		list = {}
		for idx = 1, 5 do
			if chosen(role, idx, if role == "raider" then 1 else G.perk[role] or 0) then
				table.insert(list, idx)
			end
		end
		held[role] = list
	end
	return list
end

function G.special(role: string, idx: number): { number }
	if table.find(G.holders(role), idx) == nil then
		return {}
	elseif role == "guard" then
		return { G.MOLOTOV, G.FRAG, G.C4 }
	elseif role == "police" then
		return { G.FLASH }
	end
	return {}
end

-- Exactly one raider may use a suppressor: you first, handed on during the prep (thraxa_loadout.luau).
function G.suppressed(role: string, idx: number): boolean
	return role == "raider" and table.find(G.holders(role), idx) ~= nil
end

-- After equip_bot has given the guns. Ammo stays endless for all a bot carries: with it on per gun
-- only (2026-12-22) the guard stood there with empty guns.
function G.bot_equip(b: any, h: string, _guns: { number })
	local extra = G.special(T.bot_role(b), b.idx)
	if #extra == 0 then
		return
	end
	T.dbg(string.format("perk: %s %d has %d special item(s)", T.bot_role(b), b.idx, #extra))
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
	local j: any = { v = 1, who = s.who, hand = s.hand, ammo = {}, owned = {}, carried = {}, before = {}, lent = {}, fits = {} }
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
	if IS_GUN[h] == nil or j.who ~= s.who or j.lent[k] ~= nil or s.carried[h] or not j.owned[k] then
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

-- A lent gun that is no longer chosen goes back at once. True: something was asked for.
function J.trim(j: any, s: any, keep: { number }, io: any): boolean
	local asked = false
	for k, l in j.lent do
		if l.guid == "" or table.find(keep, tonumber(k) :: number) ~= nil or j.before[l.guid] ~= nil then
			continue
		end
		local there = false
		for _, r in s.records do
			there = there or r.g == l.guid
		end
		if there then
			io.remove(l.guid)
			asked = true
		else
			j.lent[k] = nil
			io.save(j)
		end
	end
	return asked
end

local function silent(p: any): boolean
	return string.find(PARTS.NAME[p.item] or "", "Suppressor", 1, true) ~= nil
end

-- The parts of one gun that must change. pick: kind -> part (0 = none, nil = as you had it); ban: no suppressor.
function J.changes(j: any, r: any, pick: { [string]: number }, ban: boolean): { any }
	local slots: { [number]: { any } } = {}
	for _, p in r.kit do
		if PARTS.KIND[p.slot] ~= nil then
			slots[p.slot] = slots[p.slot] or {}
			table.insert(slots[p.slot], p)
		end
	end
	local out: { any } = {}
	for slot, list in slots do
		local kind = PARTS.KIND[slot]
		local want: { [string]: boolean } = {}
		for _, p in list do
			want[p.g] = if j.fits[p.g] ~= nil then j.fits[p.g].was else p.on
		end
		local sel = pick[kind]
		local new: any = nil
		for _, p in list do
			new = if p.item == sel then p else new
		end
		if new ~= nil or sel == 0 then
			table.clear(want)
			if new ~= nil then
				want[new.g] = true
			end
		end
		if ban then
			for _, p in list do
				if want[p.g] and silent(p) then
					local other: any = nil
					if kind == "Barrel" then -- a gun needs a barrel
						for _, q in list do
							other = other or (if silent(q) then nil else q)
						end
					end
					if kind ~= "Barrel" or other ~= nil then
						want[p.g] = nil
					end
					if other ~= nil then
						want[other.g] = true
					end
				end
			end
		end
		for _, p in list do
			if (want[p.g] == true) ~= p.on then
				table.insert(out, { p = p, on = want[p.g] == true })
			end
		end
	end
	table.sort(out, function(a: any, b: any): boolean -- the new part goes on before the old one comes off
		return a.on and not b.on
	end)
	return out
end

-- Notes how each part was, then changes it. Not written down: not changed.
function J.fit(j: any, r: any, list: { any }, io: any): boolean
	if #list == 0 then
		return false
	end
	local added: { string } = {}
	for _, c in list do
		if j.before[r.g] ~= nil and j.fits[c.p.g] == nil then
			j.fits[c.p.g] = { was = c.p.on, slot = c.p.slot }
			table.insert(added, c.p.g)
		end
	end
	if #added > 0 and not io.save(j) then
		for _, k in added do
			j.fits[k] = nil
		end
		return false
	end
	for _, c in list do
		io.fit(c.p.g, c.p.slot, c.on)
	end
	return true
end

-- Every part as it was. True: something was asked for, look again.
function J.unfit(j: any, s: any, io: any): boolean
	local at: { [string]: any } = {}
	for _, r in s.records do
		for _, p in r.kit or {} do
			at[p.g] = p
		end
	end
	local asked = false
	for _, on in { true, false } do
		for k, f in j.fits do
			local p = at[k]
			if f.was == on and p ~= nil and p.on ~= on then
				io.fit(k, f.slot, on)
				asked = true
			end
		end
	end
	if not asked then
		for k in j.fits do
			if at[k] == nil then
				io.log("a part that was changed is no longer yours: " .. k)
			end
		end
		j.fits = {}
	end
	return asked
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
	local again = J.unfit(j, s, io)
	local settled: { string } = {}
	for k, l in j.lent do
		local h = tonumber(k) :: number
		if l.guid ~= "" then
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
	return { inv = inv, seen = 0, found = {} :: { Stack }, ammo = {} :: { any }, stack = { { g = root, kids = buffer.readu32(r, 0x38), i = 0 } } }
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
				table.insert(owner.kit, { g = hex(guid), item = item, slot = buffer.readu32(r, 0x24), on = buffer.readu8(r, 0x28) ~= 0, under = top.item or 0 })
			end
			if top.item == AMMO_BOX then
				table.insert(w.ammo, { g = hex(guid), item = item, n = buffer.readu32(r, 0x30), under = top.item or 0, kids = kids })
			end
			if OURS[item] then
				local rec = { g = hex(guid), item = item, n = buffer.readu32(r, 0x30), parts = "", partList = {} :: { string }, kit = {} :: { any }, slot = buffer.readu32(r, 0x24), on = buffer.readu8(r, 0x28) ~= 0, under = top.item or 0 }
				table.insert(w.found, rec)
				if IS_GUN[item] then
					owner = rec
				end
			end
			if kids > 0 and kids < 20000 and #w.stack < 9 and item ~= 0x350BCC77 then -- not the wardrobe
				table.insert(w.stack, { g = guid, kids = kids, i = 0, owner = owner, item = item })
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
	local s: any = { who = tostring(model), hand = in_hand(), records = w.found, carried = {}, has = {}, ammo = {}, box = w.ammo }
	for h in IS_GUN do
		s.carried[h] = carried(me, h) or nil
		s.has[h] = has(me, h) or nil
		local ok, t = T.N("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", me, h)
		if ok and type(t) == "number" and t ~= 0 then
			s.ammo[t] = ammo_of(me, t)
		end
	end
	for _, a in w.ammo do -- also for guns you do not carry
		if s.ammo[a.item] == nil then
			s.ammo[a.item] = ammo_of(me, a.item)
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

-- Fits (on) or takes off one part a gun already owns. After Kerosene (MIT, weaponmods.cpp): reason = the
-- part's slot when it goes on, 0 when it comes off; the part stays the gun's either way.
local function fit(guid: string, slot: number, on: boolean): number
	local ok, inv = T.N("INVENTORY::_INVENTORY_GET_INVENTORY_ID_FROM_PED", "h->i32", T.player_ped())
	if not ok or type(inv) ~= "number" or inv == 0 or inv == -1 or #guid ~= 32 then
		return -1
	end
	local b = buffer.create(32)
	buffer.writestring(b, 0, unhex(guid))
	local ok2, r = T.N("INVENTORY::_INVENTORY_EQUIP_ITEM_WITH_GUID", "i32,buf,b,u32->i32", inv, b, on, if on then slot else 0)
	return if ok2 and type(r) == "number" then r else -2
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
	fit = function(guid: string, slot: number, on: boolean)
		T.dbg(string.format("gear: part %s %s", string.sub(guid, -8), if on then "on" else "off"))
		fit(guid, slot, on)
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

-- During the prep: another gun you carry, for this match (what you chose in the menu stays stored).
function G.pick(side: string, primary: number?, handgun: number?)
	local hand, prim = G.choice(side)
	choice[side] = { handgun or hand, primary or prim }
	hold(primary or handgun or prim)
	G.refresh(1.2)
end

-- Your guns are looked at again after a moment (each new wish starts the wait again).
function G.refresh(wait: number)
	if G.player and inMatch and not G.quiet() then
		soon = wait
	end
end

-- Guns for the prep page: those you carry, and those you own (a copy is lent). Also asked while drawing,
-- where the game does not answer: what you carry comes from the last tick (onYou).
function G.may_pick(side: string, what: string): { any }
	local out = {}
	local hand, prim = G.choice(side)
	for _, g in if what == "handgun" then HAND else PRIMARY do
		local on = onYou[g.h] == true
		if (what == "handgun" or (ALLOWED[side] or ALLOWED.raider)[g.class])
			and (on or (G.player and G.lend and journal ~= nil and journal.owned[tostring(g.h)] == true)) then
			table.insert(out, { h = g.h, name = g.name, on_you = on, selected = g.h == hand or g.h == prim })
		end
	end
	return out
end

-- The record on your body: the lent one, else every one of that gun (the game does not say which).
local function worn(r: any): boolean
	local l = if journal ~= nil then journal.lent[tostring(r.item)] else nil
	return IS_GUN[r.item] ~= nil and onYou[r.item] == true and (l == nil or l.guid == r.g)
end

local SHOWN = { "Muzzle", "Sight", "Magazine", "Foregrip", "Light / laser" }
local EMPTY: { [string]: boolean } = { Muzzle = true, Sight = true, Foregrip = true, ["Light / laser"] = true }

-- The parts of a gun you carry that you can change: { kind, list = { {item, name} }, now = index }.
function G.parts(h: number): { any }
	local out: { any } = {}
	local me, b = T.player_ped(), T.me_bot()
	if not armed or me == nil or b == nil or not onYou[h] then
		return out
	end
	local role = T.bot_role(b)
	local ban = role == "raider" and not G.suppressed(role, b.idx)
	for _, kind in SHOWN do
		local list: { any } = if EMPTY[kind] then { { item = 0, name = "None" } } else {}
		local now, known = 1, {}
		for _, r in seen do
			if r.item ~= h or not worn(r) then
				continue
			end
			for _, p in r.kit do
				if PARTS.KIND[p.slot] == kind and not (ban and silent(p)) then
					if known[p.item] == nil then
						table.insert(list, { item = p.item, name = PARTS.NAME[p.item] or "?" })
						known[p.item] = #list
					end
					now = if p.on then known[p.item] else now
				end
			end
		end
		local sel = picks[h] and picks[h][kind]
		if sel ~= nil then
			now = if sel == 0 then 1 else known[sel] or now
		end
		if #list > 1 then
			table.insert(out, { kind = kind, list = list, now = now })
		end
	end
	return out
end

function G.pick_part(h: number, kind: string, item: number)
	picks[h] = picks[h] or {}
	picks[h][kind] = item
	G.refresh(0.6)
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

-- Written slowly: VISE drops log lines that come too fast.
local slow: { string } = {}
-- Only reads: every gun record with its place and each part (slot, fitted).
local function look_parts(s: any)
	for _, r in s.records do
		if IS_GUN[r.item] then
			table.insert(slow, string.format("GUN %s %08X %s under %08X slot %08X on %s, %d parts", IS_GUN[r.item], r.item, r.g, r.under, r.slot, tostring(r.on), #r.kit))
			for _, p in r.kit do
				table.insert(slow, string.format("PART %s %08X slot %08X on %s under %08X", string.sub(r.g, -8), p.item, p.slot, tostring(p.on), p.under))
			end
		end
	end
	for _, a in s.box do
		table.insert(slow, string.format("AMMO %08X x%d %s under %08X kids %d", a.item, a.n, a.g, a.under, a.kids))
	end
	table.insert(slow, "GUNS LISTED")
end

-- Development: "try part GUN8 ITEM on|off", "try draw GUN8", "try gun GUN8 on|off" (GUN8: the last 8 of its number)
function G.try(what: string, s: any)
	local kind, tail, a, c = string.match(what, "^try (%a+) (%x+) ?(%w*) ?(%w*)$")
	if kind == "give" then -- one more of a listed gun
		local h = tonumber(tail or "", 16)
		if h ~= nil and IS_GUN[h] ~= nil then
			IO.give(h)
		end
		return
	end
	for _, r: any in s.records do
		if tail ~= nil and string.sub(r.g, -8) == tail then
			if kind == "part" then
				for _, p in r.kit do
					if string.format("%08X", p.item) == a then
						T.dbg(string.format("TRY part %s on %s: fitted %s, answer %d", a or "", tail, tostring(p.on), fit(p.g, p.slot, c == "on")))
						return
					end
				end
			elseif kind == "gun" then
				T.dbg(string.format("TRY gun %s %s: answer %d", tail or "", a or "", fit(r.g, tonumber(c or "", 16) or r.slot, a == "on")))
				return
			elseif kind == "drop" then -- takes one record away for good: only for a copy a test made
				IO.remove(r.g)
				return
			elseif kind == "draw" then
				local b = buffer.create(32)
				buffer.writestring(b, 0, unhex(r.g))
				local ok, res = T.N("WEAPON::SET_CURRENT_PED_WEAPON_BY_GUID", "h,buf,b,i32,b,b,i32->", T.player_ped(), b, true, 0, false, false, 0)
				T.dbg(string.format("TRY draw %s: %s %s", tail or "", tostring(ok), tostring(res)))
				return
			end
		end
	end
	T.dbg("TRY: nothing fits " .. what)
end

function G.try_later(what: string)
	table.insert(queue, what)
end

-- What is in the hand and on the body, for the log.
function G.body()
	local me, on = T.player_ped(), {}
	for h, name in IS_GUN do
		if me ~= nil and carried(me, h) then
			table.insert(on, name)
		end
	end
	local ammo = {}
	for h, name in IS_GUN do
		local ok, t = T.N("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", me, h)
		if ok and type(t) == "number" then
			ammo[string.format("%08X", t)] = ammo_of(me, t)
		end
	end
	local list = {}
	for t, n in ammo do
		table.insert(list, t .. " " .. tostring(n))
	end
	table.sort(list)
	T.dbg(string.format("BODY: in hand %08X | on you: %s | ammo %s", in_hand(), table.concat(on, ", "), table.concat(list, ", ")))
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
	if job.what == "parts" then
		look_parts(s)
	elseif string.sub(job.what, 1, 4) == "try " then
		G.try(job.what, s)
	elseif job.what == "look" then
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
		seen, onYou = s.records, s.carried
		local me = T.me_bot()
		if me == nil then
			job = nil
			return
		end
		local role = T.bot_role(me)
		local hand, prim = G.choice(role)
		if job.pass > 1 then
			for k in journal.carried do
				if G.lend and not s.carried[tonumber(k) :: number] then
					G.lend = false
					T.dbg("gear: WARNING a gun left your body after the give (" .. k .. "): no more lending")
				end
			end
		end
		-- One thing at a time, then a new look: back, give, parts.
		local wait = 0
		if J.trim(journal, s, { hand, prim }, IO) then
			wait = 60
		end
		if wait == 0 and G.lend then
			for _, h in { prim, hand } do
				if wait == 0 and J.lend(journal, s, h, IO) then
					live[tostring(h)], wait = true, 90 -- the give is asynchronous
				end
			end
			for _, l in journal.lent do
				wait = if l.guid == "" then 90 else wait
			end
		end
		if wait == 0 then
			local ban = role == "raider" and not G.suppressed(role, me.idx)
			for _, r in s.records do
				if worn(r) then
					if J.fit(journal, r, J.changes(journal, r, picks[r.item] or {}, ban), IO) then
						wait = 10
					end
				end
			end
			if wait > 0 then
				hold(UNARMED) -- drawn again below: the game then builds it with its new parts
			end
		end
		if wait > 0 and job.pass < PASSES * 2 then
			job.pass += 1
			job.wait, job.walk = wait, nil
			return
		end
		for k, l in journal.lent do
			if l.guid == "" then
				live[k] = nil -- it did not arrive in time: a later new gun is not taken for it
			end
		end
		local want = if s.carried[prim] then prim elseif s.carried[hand] then hand else 0
		armed, fails, pause = true, 0, 0.0
		if want ~= 0 then
			hold(want)
			grip = { item = want, t = 0.0, n = 1, found = s.records }
		end
		T.dbg(string.format("gear: ready after %d look(s), suppressor %s", job.pass, tostring(G.suppressed(role, me.idx))))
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
function G.look_parts()
	table.insert(queue, "parts")
end

function G.look()
	table.insert(queue, "look")
end

function G.match_start()
	inMatch = true
	table.clear(picks)
	table.insert(queue, "note")
end

function G.round_start()
	table.clear(held)
	if G.player and not G.quiet() then
		armed, grip = false, nil
		table.insert(queue, "equip")
	end
end

function G.match_end()
	inMatch, armed, grip, soon = false, false, nil, nil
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
	for _ = 1, math.min(#slow, 8) do
		T.dbg(table.remove(slow, 1))
	end
	bodyAt += dt
	local me = T.player_ped()
	if active and bodyAt >= 0.5 and me ~= nil then
		bodyAt, onYou = 0.0, {}
		for h in IS_GUN do
			onYou[h] = carried(me, h) or nil
		end
	end
	if soon ~= nil then
		soon -= dt
		if soon <= 0.0 and job == nil then
			soon = nil
			table.insert(queue, "equip")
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
		j.before, j.lent, j.fits = j.before or {}, j.lent or {}, j.fits or {}
		journal = j
		table.insert(queue, "restore")
	end
end

-- ---- checks: the journal on a made-up inventory, broken off at every step. Touches nothing of the game. --
function G.test(): { { any } }
	local out: { { any } } = {}
	local A, B, X = HAND[1].h, PRIMARY[1].h, PRIMARY[3].h -- two you carry, one you own but do not carry
	local MUZZLE, SUP, BRAKE = 0xCD6D48B3, 0xBD2C032C, 0x2CAB0800 -- a pistol's muzzle slot, its suppressor, another part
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
			{ g = "A1", item = A, n = 1, parts = "SIGHT" }, { g = "B1", item = B, n = 1, parts = "DRUM", kit = {
				{ g = "P1", item = SUP, slot = MUZZLE, on = true }, { g = "P2", item = BRAKE, slot = MUZZLE, on = false } } } } }
	end
	local function snap(w: any): any
		local s: any = { who = w.who, hand = A, records = copy(w.records), carried = {}, has = {}, ammo = { [AMMO] = w.ammo } }
		for _, r in w.records do
			s.carried[r.item], s.has[r.item] = true, true
		end
		s.has[X] = true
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
			fit = function(p: string, _slot: number, on: boolean)
				effect(function()
					for _, r in w.records do
						for _, q in r.kit or {} do
							q.on = if q.g == p then on else q.on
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
		J.lend(j, snap(w), A, io) -- carried: must do nothing
		J.adopt(j, snap(w), mine, io)
		for _, r in snap(w).records do
			if r.item == B then
				J.fit(j, r, J.changes(j, r, { Muzzle = BRAKE }, false), io)
			end
		end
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
			b = b or (r.g == "B1" and r.parts == "DRUM" and r.kit[1].on and not r.kit[2].on)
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
		check(#w.records == 2 and intact(w), "storage fails: nothing is given or changed")
	end
	do
		local w = world()
		local j = J.note(snap(w))
		local io = make(w, {} :: any, 0, false)
		local function go(pick: any, ban: boolean): string
			J.fit(j, snap(w).records[2], J.changes(j, snap(w).records[2], pick, ban), io)
			local k = w.records[2].kit
			return (if k[1].on then "S" else "-") .. (if k[2].on then "B" else "-")
		end
		check(go({}, false) == "S-", "no wish: the parts stay as they are")
		check(go({}, true) == "--", "not the suppressor's holder: it comes off")
		check(go({ Muzzle = SUP }, true) == "--", "not the holder: it cannot be picked either")
		check(go({ Muzzle = BRAKE }, true) == "-B", "another part goes on")
		check(go({}, false) == "S-", "handed the suppressor: yours is back on")
		check(go({ Muzzle = 0 }, false) == "--", "none")
		j = J.note(snap(world()))
		w = world()
		io = make(w, {} :: any, 0, false)
		go({ Muzzle = BRAKE }, false)
		check(J.unfit(j, snap(w), io) and not J.unfit(j, snap(w), io) and next(j.fits) == nil and intact(w), "every part goes back")
		local dw = { g = "D", item = 0x42A2194A, kit = { { g = "D1", item = 0x644E96CB, slot = 0x55F8E085, on = false }, { g = "D2", item = 0, slot = 0x55F8E085, on = true } } }
		for h, name in PARTS.NAME do
			dw.kit[2].item = if name == '9" Integral Suppressor' then h else dw.kit[2].item
		end
		local ch = J.changes(j, dw, {}, true)
		check(#ch == 2 and ch[1].on and ch[1].p.g == "D1", "a silent barrel is swapped for another, never left out")
	end
	return out
end

return G
