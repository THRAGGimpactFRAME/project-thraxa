--!strict
-- Loadouts and special gear. Lives in scripts\lib\.
--
-- T (given to G.init): N, player_ped() -> handle?, dbg(msg), me_bot() -> bot?, bot_role(bot) -> role,
--   side() -> "raider"|"guard"|"police", safes() -> { {x,y,z} } (optional; none yet).
--
-- The player's own things: what is in the inventory is counted before anything is given (and kept
-- in vise.storage, so a reload or crash does not forget it). After the match the inventory is read
-- again: what is above that count is removed, what is below it is given back, the reserve ammo and
-- the weapon in the hand are set back. Nothing the player owned is taken away to start with.
-- Inventory walk after Kerosene (ACDevkit, MIT): +0x00 GUID, +0x10 item, +0x30 quantity, +0x38 children.

local G = {}

G.KEY = 0x00 -- none yet (the number keys are taken; pick a free one before G.player goes on): tap = next primary, hold = next handgun (before a match only)
local HOLD = 0.7
local STORE, OWED = "thraxa_gear", "thraxa_gear_owed"
local REMOVE_REASON, ADD_REASON = 0x8F86DE4F, 0x066532DD
local BUDGET = 150 -- inventory records read per tick
local PASSES = 3
-- The player's part is off: guns the player owns do not come into the hand on command (2026-12-22),
-- and giving them again would change the player's own collection. Bots get their gear either way.
G.player = false
G.test = false -- set by the self-test: gear for the player even in a scripted match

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

-- Every item this module may give: nothing else in the inventory is ever touched.
local OURS: { [number]: boolean } = {}
for _, list in { HAND, PRIMARY } do
	for _, g in list do
		OURS[g.h] = true
	end
end
for h in THROWN do
	OURS[h] = true
end

local T: any = nil
local choice: { [string]: { number } } = {}
local rec: any = nil -- { have = {[item]=n}, ammo = {[type]=n}, guids = {[hex]=true}, hand = item }
local queue: { string } = {}
local job: any = nil
local held, heldDone = 0.0, false
local flushing = false

-- ---- choice --------------------------------------------------------------------------------
local function find(list: { Gun }, h: number): Gun?
	for _, g in list do
		if g.h == h then
			return g
		end
	end
	return nil
end

function G.choice(side: string): (number, number)
	local c = choice[side] or DEFAULT[side] or DEFAULT.raider
	local hand, prim = find(HAND, c[1]), find(PRIMARY, c[2])
	local d = DEFAULT[side] or DEFAULT.raider
	return if hand then hand.h else d[1], if prim and ALLOWED[side][prim.class] then prim.h else d[2]
end

local function cycle(side: string, slot: number)
	local hand, prim = G.choice(side)
	local list: { Gun } = {}
	for _, g in if slot == 1 then HAND else PRIMARY do
		if slot == 1 or ALLOWED[side][g.class] then
			table.insert(list, g)
		end
	end
	local at = 0
	for i, g in list do
		if g.h == (if slot == 1 then hand else prim) then
			at = i
		end
	end
	local c = { hand, prim }
	c[slot] = list[at % #list + 1].h
	choice[side] = c
	pcall(vise.storage.set, STORE, choice)
end

function G.line(): string?
	if not G.player then
		return nil
	end
	local side = T.side()
	local hand, prim = G.choice(side)
	local a, b = find(HAND, hand), find(PRIMARY, prim)
	return string.format("GUNS: %s + %s (8: next primary, hold 8: next handgun)", if a then a.name else "?", if b then b.name else "?")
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

-- ---- the player's inventory -----------------------------------------------------------------
local function hex(s: string): string
	return (string.gsub(s, ".", function(c: string)
		return string.format("%02X", string.byte(c))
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
			if OURS[item] then
				table.insert(w.found, { g = guid, item = item, n = if THROWN[item] then buffer.readu32(r, 0x30) else 1 })
			end
			if kids > 0 and kids < 20000 and #w.stack < 9 and item ~= 0x350BCC77 then -- not the wardrobe
				table.insert(w.stack, { g = guid, kids = kids, i = 0 })
			end
		end
	end
	return #w.stack == 0
end

local function counts(found: { Stack }): { [number]: number }
	local out: { [number]: number } = {}
	for _, s in found do
		out[s.item] = (out[s.item] or 0) + s.n
	end
	return out
end

local function ammo_types(me: string): { number }
	local out: { number } = {}
	for _, list in { HAND, PRIMARY } do
		for _, g in list do
			local ok, t = T.N("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", me, g.h)
			if ok and type(t) == "number" and t ~= 0 and table.find(out, t) == nil then
				table.insert(out, t)
			end
		end
	end
	return out
end

-- storage keys must be strings
local function save_rec()
	if rec == nil then
		pcall(vise.storage.set, OWED, false)
		return
	end
	local have, ammo = {}, {}
	for k, v in rec.have do
		have[tostring(k)] = v
	end
	for k, v in rec.ammo do
		ammo[tostring(k)] = v
	end
	pcall(vise.storage.set, OWED, { have = have, ammo = ammo, guids = rec.guids, hand = rec.hand })
end

local function note(w: any)
	local me = T.player_ped()
	if me == nil then
		return
	end
	local guids, ammo = {}, {}
	for _, s in w.found do
		guids[hex(s.g)] = true
	end
	for _, t in ammo_types(me) do
		local ok, n = T.N("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", me, t)
		if ok and type(n) == "number" then
			ammo[t] = n
		end
	end
	local b = buffer.create(8)
	local ok, got = T.N("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", me, b, 0, false)
	rec = { have = counts(w.found), ammo = ammo, guids = guids, hand = if ok and got == true then buffer.readu32(b, 0) else 0 }
	save_rec()
	local text = {}
	for k, v in rec.have do
		table.insert(text, string.format("%08X x%d", k, v))
	end
	local at = {}
	for t, n in ammo do
		table.insert(at, string.format("%08X %d", t, n))
	end
	T.dbg(string.format("gear note: %d records read; yours: %s | ammo %s | in hand %08X", w.seen, table.concat(text, ", "), table.concat(at, ", "), rec.hand))
end
-- Only reads and logs (tests): what the player carries of the listed items.
local function look(w: any)
	local text = {}
	for k, v in counts(w.found) do
		table.insert(text, string.format("%08X x%d", k, v))
	end
	local me, b = T.player_ped(), buffer.create(16)
	if me ~= nil then
		T.N("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", me, b, 0, false)
	end
	T.dbg(string.format("gear look: in hand %08X | %d records, %s", buffer.readu32(b, 0), w.seen, table.concat(text, ", ")))
end

-- What the player should carry now: what they had, plus this round's gear.
local function target(): { [number]: number }
	local out = table.clone(rec.have)
	local me = T.me_bot()
	if me == nil then
		return out
	end
	local role = T.bot_role(me)
	local hand, prim = G.choice(role)
	for _, w in { hand, prim } do
		out[w] = math.max(out[w] or 0, 1)
	end
	local extra = G.special(role, me.idx)
	local f: any = T.safes
	local safes: { any } = if f ~= nil then (f :: () -> { any })() else {}
	if role == "raider" and #safes > 0 then
		table.insert(extra, G.C4) -- only when there is a safe to use it on
	end
	for _, w in extra do
		out[w] = (rec.have[w] or 0) + 1
	end
	return out
end

local function give(me: string, item: number, n: number)
	for _ = 1, math.min(n, 20) do
		T.N("VISE::_GIVE_ITEM_TO_PED", "h,u32,i32->i32", me, item, 1)
	end
end

local function remove(me: string, stacks: { Stack }, item: number, n: number)
	-- stacks that appeared after the note first: those are certainly ours
	for _, newOnly in { true, false } do
		for _, s in stacks do
			if n <= 0 then
				return
			end
			if s.item == item and s.n > 0 and (rec.guids[hex(s.g)] == nil) == newOnly then
				local g = buffer.create(32)
				buffer.writestring(g, 0, s.g)
				while n > 0 and s.n > 0 do
					T.N("WEAPON::_REMOVE_WEAPON_FROM_PED_BY_GUID", "h,buf,u32->i32", me, g, REMOVE_REASON)
					s.n -= 1
					n -= 1
				end
			end
		end
	end
end

-- Returns true when the inventory already matches.
local function reconcile(w: any, want: { [number]: number }): boolean
	local me = T.player_ped()
	if me == nil then
		return false
	end
	local now, same = counts(w.found), true
	for item in OURS do
		local d = (now[item] or 0) - (want[item] or 0)
		if d > 0 then
			same = false
			remove(me, w.found, item, d)
		elseif d < 0 then
			same = false
			give(me, item, -d)
		end
	end
	return same
end

local function restore_hands()
	local me = T.player_ped()
	if me == nil then
		return
	end
	for t, n in rec.ammo do
		local ok, now = T.N("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", me, t)
		if ok and type(now) == "number" and now ~= n then
			T.N("WEAPON::SET_PED_AMMO_BY_TYPE", "h,u32,i32,u32->", me, t, n, ADD_REASON)
		end
	end
	if rec.hand ~= 0 then
		T.N("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,i32,i32,i32,i32,i32->", me, rec.hand, 1, 0, 0, 0, 0)
	end
end

local function in_hand(): number
	local me, b = T.player_ped(), buffer.create(16)
	if me ~= nil then
		T.N("WEAPON::GET_CURRENT_PED_WEAPON", "h,buf,i32,b->b", me, b, 0, false)
	end
	return buffer.readu32(b, 0)
end
-- One second after the order: is it in the hand? If not, the same gun by its own number (GUID).
local grip: any = nil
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
			buffer.writestring(b, 0, s.g)
			T.N("WEAPON::SET_CURRENT_PED_WEAPON_BY_GUID", "h,buf,b,i32,b,b,i32->", me, b, true, 0, false, false, 0)
			return
		end
	end
end
local function hold_primary(found: { Stack })
	local me, b = T.player_ped(), T.me_bot()
	if me ~= nil and b ~= nil then
		local _, prim = G.choice(T.bot_role(b))
		T.N("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,i32,i32,i32,i32,i32->", me, prim, 1, 0, 0, 0, 0)
		grip = { item = prim, t = 0.0, n = 1, found = found }
	end
end

-- One job at a time: "note", "equip" (each round), "restore". Returns when idle or waiting.
local function step(budget: number)
	if job == nil then
		local what = table.remove(queue, 1)
		if what == nil then
			return
		end
		if what == "note" and rec ~= nil then -- not yet given back: the older count stays the true one
			return
		end
		if (what == "equip" or what == "restore") and rec == nil then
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
		if job.walk == nil then
			T.dbg("gear " .. job.what .. ": no inventory to read, nothing given or removed")
			if job.what == "note" then
				table.clear(queue) -- without a note nothing may be given
			end
			job = nil
			return
		end
	end
	local done = walk(job.walk, budget)
	if done == false then
		return
	end
	if done == nil then
		T.dbg("gear: inventory too large, nothing given or removed")
		table.clear(queue)
		job = nil
		return
	end
	if job.what == "look" then
		look(job.walk)
		job = nil
		return
	end
	if job.what == "note" then
		note(job.walk)
		job = nil
		return
	end
	local same = reconcile(job.walk, if job.what == "equip" then target() else rec.have)
	if not same and job.pass < PASSES and not flushing then -- the give is asynchronous: look again
		job.pass += 1
		job.wait = 90
		job.walk = nil
		return
	end
	T.dbg(string.format("gear %s: %s", job.what, if same then "as wanted" else "still differs"))
	if job.what == "equip" then
		hold_primary(job.walk.found)
	else
		restore_hands()
		if same then
			rec = nil -- if it still differs the record stays for the next try
			save_rec()
		end
	end
	job = nil
end

-- ---- hooks ---------------------------------------------------------------------------------
function G.look()
	table.insert(queue, "look")
end

function G.match_start()
	table.insert(queue, "note")
end

function G.round_start()
	if G.player then
		table.insert(queue, "equip")
	end
end

function G.match_end()
	if job ~= nil and job.what ~= "restore" then
		job = nil
	end
	table.clear(queue)
	table.insert(queue, "restore")
end

-- On unload no more ticks come: read and put back now. The last gives cannot be checked, so the
-- record stays in storage and the next load looks once more.
function G.flush()
	flushing = true
	for _ = 1, 8 do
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
	if not active and G.player then
		if vise.input.is_down(G.KEY) then
			held += dt
			if held >= HOLD and not heldDone then
				heldDone = true
				cycle(T.side(), 1)
			end
		else
			if held > 0.0 and not heldDone then
				cycle(T.side(), 2)
			end
			held, heldDone = 0.0, false
		end
	end
	step(BUDGET)
	grip_tick(dt)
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
	local ok2, owed = pcall(vise.storage.get, OWED)
	if ok2 and type(owed) == "table" then
		local o = owed :: any
		local have, ammo = {}, {}
		for k, v in o.have or {} do
			have[tonumber(k) :: number] = v
		end
		for k, v in o.ammo or {} do
			ammo[tonumber(k) :: number] = v
		end
		rec = { have = have, ammo = ammo, guids = o.guids or {}, hand = o.hand or 0 }
		table.insert(queue, "restore")
	end
end

return G
