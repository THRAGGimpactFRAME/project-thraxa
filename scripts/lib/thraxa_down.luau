--!strict
-- Knock-downs and revives. Lives in scripts\lib\.
-- A bot whose health falls under about a third goes down the game's own way (its "dying" state, the
-- yellow hit marker) instead of dying. Down, they bleed: BLEED seconds, then they die, and at once
-- when nobody of their team is left standing. More hits kill them sooner. Hold F (Triangle / Y on a
-- controller) next to a teammate for HOLD seconds and they are back up.
-- The game: health under ~50 of 150 with "can be incapacitated" on = down; health raised = up again.
-- Teammate bots with no enemy in sight go and revive (one per patient; you too, thraxa_me.luau).
-- An officer arrests a downed guard or raider instead: hold F 3 s (you as police), or a police bot.
-- F next to both: reviving a teammate wins over arresting, and both win over looting (D.busy).
local D = {}
D.HOLD = 5.0 -- seconds the button is held
D.BLEED = 45.0 -- seconds down before they die
D.REACH = 3.0 -- metres (a falling body slides about 2 m); 0.6 more once the button is held
D.LEVEL = 48 -- health while down
D.BOTS_HELP = true -- bots revive teammates and police bots arrest
D.HELP_RANGE = 25.0 -- a bot this near goes to help
D.ARREST_RANGE = 20.0 -- a police bot this near goes to arrest
D.BOT_REACH = 2.2 -- a bot this near the patient is at work
D.SIGHT = 40.0 -- an enemy this near and in view calls the errand off
D.ARREST_HOLD = 3.0 -- seconds to arrest
D.ARREST_SCORE = 5000 -- police money per arrest (a suggestion: one package)
D.UP = 90 -- health after a revive (of 150)
D.CONTROL = 0xF2BB78BB -- the game's control behind F / Triangle
D.show = nil :: any -- what the screen shows now
D.fake = false -- self-test: the button is held
D.log = { down = 0, up = 0, bled = 0, finished = 0, arrested = 0, sent = 0, calledOff = 0 }
D.hold = 0.0 -- how long the button has been held on `D.who`
D.who = nil :: string?
local NONE = string.rep("\0", 16)
local known: { [string]: boolean } = {} -- bots that may go down
local down: { [string]: any } = {} -- [bot] = { t0, hp }
local last, pollT = 0.0, 0.0
local released = true
local errands: { [string]: any } = {} -- [helper handle] = { b, who, kind, t, best, bestT, t0, hp, orderT, there }
local avoid: { [string]: number } = {} -- [helper .. patient] = not again before this time
local shared: any = nil -- the T of the last tick (for drawing)

function D.is(h: string): boolean
	return down[h] ~= nil
end
function D.info(h: string): any
	return down[h]
end
function D.reset(T: any)
	for h in down do
		T.Icons.x.handsOff[h] = nil
	end
	for h in errands do
		T.Icons.x.handsOff[h] = nil
	end
	for _, b in T.S.bots do
		b.down, b.arrested = nil, nil
	end
	errands, avoid = {}, {}
	known, down = {}, {}
	D.hold, D.who, D.fake, D.show, released = 0.0, nil, false, nil, true
end

local function health(T: any, h: string): number
	local ok, v = T.N("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
	return if ok and type(v) == "number" then v else 0
end
local function set_health(T: any, h: string, v: number)
	T.N("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", h, v, NONE, false, false)
end
local function name(b: any): string
	return b.team .. b.idx
end

-- Hit by a bot (the mod rolls those itself): true when this hit put them down instead of killing.
function D.hit(T: any, o: string, damage: number): boolean
	if not known[o] or down[o] ~= nil then
		return false
	end
	local hp = health(T, o)
	if hp <= 0 or hp - damage >= D.LEVEL + 2 then
		return false
	end
	local ok, done = T.N("PED::_FORCE_AI_INCAPACITATION", "h->b", o)
	return ok and done == true
end

function D.up(T: any, b: any)
	local h = b.handle
	T.N("PED::REVIVE_INJURED_PED", "h->", h)
	set_health(T, h, D.UP)
	down[h], b.down, b.target, b.armT = nil, nil, nil, nil
	T.Icons.x.handsOff[h] = nil
	D.log.up += 1
	T.dbg(string.format("%s %s is back up", T.bot_role(b), name(b)))
end

-- ---- Pure rules -------------------------------------------------------------------------------
-- What F does with these in reach: a teammate to revive before an enemy to arrest, then the nearest.
function D.choose(list: { any }): any
	local best: any = nil
	for _, c in list do
		if best == nil or (c.kind == "revive" and best.kind ~= "revive") or (c.kind == best.kind and c.dist < best.dist) then
			best = c
		end
	end
	return best
end

-- Who goes to whom. patients { id, team, role, x, y, z, left }, helpers { id, team, role, x, y, z }.
-- busy[helper id], claimed[patient id .. kind], avoid[helper id .. patient id] = time; clear(id) is
-- asked only for a bot in range (no enemy in sight). Returns { { helper, patient, kind } }.
function D.assign(patients: { any }, helpers: { any }, busy: { [string]: any }, claimed: { [string]: boolean }, waits: { [string]: number }, now: number, clear: (string) -> boolean): { any }
	local out: { any } = {}
	local used: { [string]: boolean } = {}
	local list = table.clone(patients)
	table.sort(list, function(a: any, b: any): boolean
		return a.left < b.left
	end)
	for _, kind in { "revive", "arrest" } do
		local range = if kind == "revive" then D.HELP_RANGE else D.ARREST_RANGE
		for _, p in list do
			if claimed[p.id .. kind] or (kind == "arrest" and p.role ~= "guard" and p.role ~= "raider") then
				continue
			end
			local near: { any } = {}
			for _, h in helpers do
				local fits = if kind == "revive" then h.team == p.team else h.role == "police"
				if fits and h.id ~= p.id and not busy[h.id] and not used[h.id] and (waits[h.id .. p.id] or 0) <= now and math.abs(h.z - p.z) <= 3.0 then
					local d = math.sqrt((h.x - p.x) ^ 2 + (h.y - p.y) ^ 2)
					if d <= range then
						table.insert(near, { id = h.id, d = d })
					end
				end
			end
			table.sort(near, function(a: any, b: any): boolean
				return a.d < b.d
			end)
			for _, c in near do
				if clear(c.id) then
					used[c.id] = true
					table.insert(out, { helper = c.id, patient = p.id, kind = kind })
					break
				end
			end
		end
	end
	return out
end

-- One errand, one look. s: patient (still down), helper (still fit), enemy (in sight), hit, dist, dz,
-- now. e: kind, t (seconds held), best, bestT, t0. "walk" | "hold" | "done" | "off:<why>"
function D.errand_step(e: any, s: any, dt: number): string
	if not s.patient then
		return "off:nobody to help"
	elseif not s.helper then
		return "off:helper gone"
	elseif s.hit then
		return "off:hit"
	elseif s.enemy then
		return "off:enemy in sight"
	end
	if s.dist <= D.BOT_REACH and s.dz <= 1.8 then
		e.t += dt
		e.bestT = s.now
		return if e.t >= (if e.kind == "arrest" then D.ARREST_HOLD else D.HOLD) then "done" else "hold"
	end
	e.t = 0.0
	if s.dist < e.best - 1.0 then
		e.best, e.bestT = s.dist, s.now
	elseif s.now - e.bestT > 10.0 or s.now - e.t0 > 30.0 then
		return "off:no way there"
	end
	return "walk"
end

-- ---- Arrests ----------------------------------------------------------------------------------
-- Out for the round. With T.drop_bags they stay lying there; without it the mode's death path does
-- the rest (their bags drop as when they die).
function D.arrest(T: any, b: any, by: string)
	local h = b.handle
	D.log.arrested += 1
	b.arrested = true
	T.S.banked.P += D.ARREST_SCORE
	T.S.roundTag = string.format("%s %s arrested by %s: police +$%d", T.bot_role(b), name(b), by, D.ARREST_SCORE)
	T.dbg(T.S.roundTag)
	local drop: any = T.drop_bags
	if type(drop) == "function" then
		local x, y, z = T.coords(h)
		pcall(drop, b, x, y, z)
		b.dead, b.down = true, nil
		T.Icons.x.duels[h] = nil
		T.Icons.x.handsOff[h] = true
	else
		T.N("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", h, 500, 0, NONE, false, 0x5875B5DC)
	end
end

-- ---- Bots helping -----------------------------------------------------------------------------
local function bot_of(T: any, h: string): any
	for _, b in T.S.bots do
		if b.handle == h then
			return b
		end
	end
	return nil
end
local function fit(T: any, b: any): boolean -- a bot on its feet that may be sent
	local h = b.handle
	return h ~= nil and not b.isPlayer and not b.dead and not b.escaped and down[h] == nil and T.valid(h)
		and not T.ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", h, false)
end
local function enemy_seen(T: any, b: any): boolean
	local h = b.handle
	local role = T.bot_role(b)
	local x, y = T.coords(h)
	if x == nil then
		return true
	end
	for _, o in T.S.bots do
		local oh = o.handle
		if oh ~= nil and T.bot_role(o) ~= role and not o.dead and not o.down and not o.escaped and T.valid(oh) then
			local a, c = T.coords(oh)
			if a ~= nil and T.dist2d(x, y, a, c) <= D.SIGHT and T.ask("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,i32->b", h, oh, 17) then
				return true
			end
		end
	end
	return false
end

function D.rescuer_of(patient: string): any
	for _, e in errands do
		if e.who == patient and e.kind == "revive" then
			return e.b
		end
	end
	return nil
end

local function patients(T: any): { any }
	local out: { any } = {}
	local now = T.S.clock
	for _, b in T.S.bots do
		local h = b.handle
		if h == nil or b.dead or b.escaped or not T.valid(h) then
			continue
		end
		local left: number? = nil
		if b.isPlayer then
			local me: any = T.Icons.me
			if me ~= nil and me.is_down() then
				left = me.left()
			end
		elseif down[h] ~= nil and not down[h].bled then
			left = D.BLEED - (now - down[h].t0)
		end
		if left ~= nil then
			local x, y, z = T.coords(h)
			if x ~= nil then
				table.insert(out, { id = h, b = b, team = b.team, role = T.bot_role(b), x = x, y = y, z = z, left = left })
			end
		end
	end
	return out
end

local function release(T: any, h: string)
	errands[h] = nil
	if down[h] == nil then -- (someone who went down on the way stays held)
		T.Icons.x.handsOff[h] = nil
	end
end

local function order(T: any, h: string, e: any, x: number, y: number, z: number)
	e.orderT = T.S.clock
	T.N("TASK::TASK_GO_TO_COORD_ANY_MEANS", "h,v3,f32,h,b,u32,f32->", h, x, y, z - 1.0, 2.0, NONE, false, 0, -1.0)
	T.N("PED::SET_PED_KEEP_TASK", "h,b->", h, true)
end

-- While a bot is on an errand it is in X.handsOff (tick_ai gives it nothing) and has no duel or
-- hunt; letting go of it gives it back to the next AI pass.
local function help(T: any, dt: number)
	local now = T.S.clock
	local list = if D.BOTS_HELP then patients(T) else {}
	local byId: { [string]: any } = {}
	for _, p in list do
		byId[p.id] = p
	end
	local claimed: { [string]: boolean } = {}
	for h, e in errands do
		local p = byId[e.who]
		local ok = bot_of(T, h) == e.b and fit(T, e.b)
		local x, y, z = nil, 0.0, 0.0
		if ok then
			x, y, z = T.coords(h)
		end
		local hp = if ok then health(T, h) else 0
		local far, dz = 999.0, 999.0
		if p ~= nil and x ~= nil then
			far, dz = T.dist2d(x, y, p.x, p.y), math.abs(z - p.z)
		end
		local verdict = D.errand_step(e, {
			patient = p ~= nil,
			helper = ok and x ~= nil,
			enemy = ok and enemy_seen(T, e.b),
			hit = ok and hp < e.hp - 1,
			dist = far,
			dz = dz,
			now = now,
		}, dt)
		e.hp = hp
		if verdict == "walk" then
			e.there = false
			claimed[e.who .. e.kind] = true
			if now - e.orderT >= 3.0 then
				order(T, h, e, p.x, p.y, p.z)
			end
		elseif verdict == "hold" then
			claimed[e.who .. e.kind] = true
			if not e.there then
				e.there = true
				T.N("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", h, false, false)
			end
		elseif verdict == "done" then
			release(T, h)
			byId[e.who] = nil -- nobody else finishes the same patient in this look
			local me: any = T.Icons.me
			if p.b.isPlayer then
				if e.kind == "arrest" then
					if me.arrest() then
						D.log.arrested += 1
						T.S.banked.P += D.ARREST_SCORE
					end
				else
					me.revive()
				end
			elseif e.kind == "arrest" then
				D.arrest(T, p.b, "officer " .. tostring(e.b.idx))
			else
				D.up(T, p.b)
			end
		else
			D.log.calledOff += 1
			avoid[h .. e.who] = now + 8.0
			release(T, h)
			if ok then
				T.N("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", h, false, false)
			end
			T.dbg(string.format("%s %s stops helping: %s", T.bot_role(e.b), name(e.b), string.sub(verdict, 5)))
		end
	end
	local open: { any } = {}
	for _, p in list do
		if byId[p.id] ~= nil then
			table.insert(open, p)
		end
	end
	if #open == 0 then
		return
	end
	local helpers: { any } = {}
	local who: { [string]: any } = {}
	for _, b in T.S.bots do
		local h = b.handle
		if h ~= nil and errands[h] == nil and not T.Icons.x.handsOff[h] and fit(T, b) then
			local x, y, z = T.coords(h)
			if x ~= nil then
				who[h] = b
				table.insert(helpers, { id = h, team = b.team, role = T.bot_role(b), x = x, y = y, z = z })
			end
		end
	end
	local seen: { [string]: boolean } = {}
	local found = D.assign(open, helpers, errands, claimed, avoid, now, function(id: string): boolean
		if seen[id] == nil then
			seen[id] = not enemy_seen(T, who[id])
		end
		return seen[id]
	end)
	for _, a in found do
		local h, b, p = a.helper, who[a.helper], byId[a.patient]
		local e = { b = b, who = a.patient, kind = a.kind, t = 0.0, best = 999.0, bestT = now, t0 = now, hp = health(T, h), orderT = 0.0, there = false }
		errands[h] = e
		D.log.sent += 1
		T.Icons.x.handsOff[h] = true
		T.Icons.x.duels[h] = nil
		T.Icons.x.hunts[h] = nil
		b.target = nil
		order(T, h, e, p.x, p.y, p.z)
		T.dbg(string.format("%s %s goes to %s %s %s", T.bot_role(b), name(b), a.kind, p.role, name(p.b)))
	end
end

local function poll(T: any)
	local now = T.S.clock
	local standing: { [string]: number } = {}
	for _, b in T.S.bots do
		local h = b.handle
		if h ~= nil and not b.dead and not b.escaped and not b.down and down[h] == nil and T.valid(h) then
			standing[b.team] = (standing[b.team] or 0) + 1
		end
	end
	for _, b in T.S.bots do
		local h = b.handle
		if b.isPlayer then
			continue -- your own knock-down is thraxa_me.luau's
		end
		if h == nil or not T.valid(h) then
			b.down = nil
			continue
		end
		if b.arrested and b.dead then -- stays lying where they were arrested
			local d = down[h]
			if d ~= nil then
				local hp = health(T, h)
				if hp > 0 and hp < d.hp - 4 then
					d.hp = hp -- lying flat: that level (raising it would get them up)
				elseif hp > 0 and hp ~= d.hp then
					set_health(T, h, d.hp)
				end
			end
			continue
		end
		if b.dead or b.escaped then
			if down[h] ~= nil then
				if not down[h].bled then
					D.log.finished += 1
				end
				down[h] = nil
				T.Icons.x.handsOff[h] = nil
			end
			b.down = nil
			continue
		end
		if not known[h] then
			known[h] = true
			T.N("PED::SET_PED_CAN_BE_INCAPACITATED", "h,b->", h, true)
		end
		local d = down[h]
		if d == nil then
			if T.ask("PED::_IS_PED_DYING", "h->b", h) and not T.ask("ENTITY::IS_ENTITY_DEAD", "h->b", h) and not T.ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", h, false) then
				down[h] = { t0 = now, hp = math.min(health(T, h), D.LEVEL), bled = false }
				b.down, b.target = true, nil
				T.Icons.x.duels[h] = nil
				T.Icons.x.handsOff[h] = true
				D.log.down += 1
				T.dbg(string.format("%s %s is down (health %d)", T.bot_role(b), name(b), down[h].hp))
			end
		elseif not d.bled then
			local hp = health(T, h)
			if now - d.t0 >= D.BLEED or (standing[b.team] or 0) == 0 then
				d.bled = true
				D.log.bled += 1
				T.dbg(string.format("%s %s bled out after %.0f s", T.bot_role(b), name(b), now - d.t0))
				T.N("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", h, 500, 0, NONE, false, 0x5875B5DC)
			elseif hp > 0 and hp < d.hp - 4 then
				d.hp = hp -- hit while down
			elseif hp > 0 and hp ~= d.hp then
				set_health(T, h, d.hp) -- the game's own bleeding is faster than ours
			end
		end
	end
end

local keyName = "F" -- the hotkey, as the prompt shows it
local function pressed(T: any): boolean
	local keys = T.Icons.keys
	keyName = keys.name("revive")
	if D.fake or keys.down("revive") then
		return true
	end
	return keyName == "F" and T.ask("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, D.CONTROL) == true
end

local function draw(b: any, part: number, left: number, kind: string)
	local ui: any = vise.ui
	local ok, w: any, h: any = pcall(ui.viewport_size)
	if not ok or type(w) ~= "number" or type(h) ~= "number" or h < 100 then
		w, h = 1920, 1080
	end
	local k = h / 1080
	local bw, x, y = 320 * k, w / 2 - 160 * k, h * 0.74
	ui.draw_rect(x, y, bw, 52 * k, 0.03, 0.04, 0.05, 0.9, 8 * k)
	ui.draw_rect(x + 12 * k, y + 34 * k, bw - 24 * k, 8 * k, 1, 1, 1, 0.18, 2 * k)
	if part > 0 then
		ui.draw_rect(x + 12 * k, y + 34 * k, (bw - 24 * k) * part, 8 * k, 1.0, 0.8, 0.1, 1, 2 * k)
	end
	local what = "Hold " .. keyName .. (if kind == "arrest" then ": arrest" else ": revive teammate")
	ui.draw_text(x + 14 * k, y + 8 * k, string.format("%s %s  (%d s left)", what, name(b), math.max(math.ceil(left), 0)), 255, 255, 255, 255)
end

function D.tick(T: any) -- every frame of a running round
	shared = T
	local now = T.S.clock
	local dt = math.clamp(now - last, 0.0, 0.2)
	last = now
	pollT += dt
	if pollT >= 0.2 then
		local step = pollT
		pollT = 0.0
		poll(T)
		help(T, step)
	end
	D.show = nil
	local b, me = T.me_bot(), T.player_ped()
	local cands: { any } = {}
	if b ~= nil and me ~= nil and b.handle == me and not b.dead and not b.escaped and not b.down and not T.ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, true) then
		local x, y, z = T.coords(me)
		if x ~= nil then
			local police = T.bot_role(b) == "police"
			for _, o in T.S.bots do
				local h = o.handle
				if o.down and not o.isPlayer and not o.dead and h ~= nil and down[h] ~= nil and not down[h].bled and T.valid(h) then
					local kind = if o.team == b.team then "revive" elseif police and T.bot_role(o) ~= "police" then "arrest" else nil
					if kind ~= nil then
						local ox, oy, oz = T.coords(h)
						if ox ~= nil and math.abs(z - oz) <= 1.8 then
							local far = T.dist2d(x, y, ox, oy)
							if far <= D.REACH + (if D.hold > 0 and D.who == h then 0.6 else 0.0) then
								table.insert(cands, { b = o, kind = kind, dist = far })
							end
						end
					end
				end
			end
		end
	end
	local pick = D.choose(cands)
	local near: any = if pick ~= nil then pick.b else nil
	local on = near ~= nil and pressed(T)
	if near == nil or not on or D.who ~= near.handle then
		D.hold = 0.0
		D.who = if near ~= nil then near.handle else nil
	end
	if not on then
		released = true
	end
	if near == nil then
		return
	end
	if on and released then
		D.hold += dt
	end
	local need = if pick.kind == "arrest" then D.ARREST_HOLD else D.HOLD
	local d = down[near.handle]
	if D.hold >= need then
		D.hold, released = 0.0, false
		if pick.kind == "arrest" then
			D.arrest(T, near, "you")
		else
			D.up(T, near)
		end
		return
	end
	D.show = { b = near, part = D.hold / need, left = D.BLEED - (now - d.t0), kind = pick.kind }
end
-- True while F belongs to a downed ped next to you: nothing is to be looted then.
function D.busy(): boolean
	return D.show ~= nil
end
function D.draw() -- from the screen callback only: drawing anywhere else is an error
	local s = D.show
	if s ~= nil and shared ~= nil and shared.S.active and shared.S.state == "active" then
		draw(s.b, s.part, s.left, s.kind)
	end
end

function D.test(): { any }
	local out: { any } = {}
	local function check(ok: boolean, text: string)
		table.insert(out, { ok = ok, text = text })
	end
	local pick = D.choose({ { kind = "arrest", dist = 0.5 }, { kind = "revive", dist = 2.5 } })
	check(pick.kind == "revive", "F: a teammate to revive beats a nearer enemy to arrest")
	check(D.choose({}) == nil, "F: nothing in reach")
	local function at(id: string, team: string, role: string, x: number, left: number?): any
		return { id = id, team = team, role = role, x = x, y = 0.0, z = 0.0, left = left or 45.0 }
	end
	local function yes(_id: string): boolean
		return true
	end
	local hurt = { at("p1", "A", "guard", 0, 40), at("p2", "A", "guard", 30, 10) }
	local mates = { at("h1", "A", "guard", 10), at("h2", "A", "guard", 20), at("x", "B", "raider", 1) }
	local r = D.assign(hurt, mates, {}, {}, {}, 0, yes)
	check(#r == 2 and r[1].patient == "p2" and r[1].helper == "h2" and r[2].helper == "h1", "the one with least time first, one teammate each, never an enemy")
	r = D.assign(hurt, mates, {}, { p1revive = true, p2revive = true }, {}, 0, yes)
	check(#r == 0, "one rescuer per patient")
	r = D.assign({ hurt[1] }, mates, {}, {}, { h1p1 = 8.0 }, 0, yes)
	check(#r == 1 and r[1].helper == "h2", "a helper just called off waits")
	r = D.assign({ hurt[1] }, mates, {}, {}, {}, 0, function(id: string): boolean
		return id ~= "h1"
	end)
	check(#r == 1 and r[1].helper == "h2", "a helper with an enemy in sight stays")
	r = D.assign({ at("p3", "B", "raider", 0) }, { at("c", "P", "police", 5) }, {}, {}, {}, 0, yes)
	check(#r == 1 and r[1].kind == "arrest", "an officer goes to arrest a raider")
	r = D.assign({ at("p4", "P", "police", 0) }, { at("c", "P", "police", 5) }, {}, {}, {}, 0, yes)
	check(#r == 1 and r[1].kind == "revive", "an officer revives an officer")
	local function errand(kind: string): any
		return { kind = kind, t = 0.0, best = 999.0, bestT = 0.0, t0 = 0.0 }
	end
	local function look(e: any, change: { [string]: any }): string
		local s: any = { patient = true, helper = true, enemy = false, hit = false, dist = 1.0, dz = 0.0, now = 1.0 }
		for k, v in change do
			s[k] = v
		end
		return D.errand_step(e, s, 1.0)
	end
	local e = errand("revive")
	for _ = 1, math.ceil(D.HOLD) - 1 do
		look(e, {})
	end
	check(look(e, {}) == "done", "5 s next to the patient: done")
	check(look(errand("revive"), { enemy = true }) == "off:enemy in sight", "enemy seen: called off")
	check(look(errand("revive"), { hit = true }) == "off:hit", "rescuer hit: called off")
	check(look(errand("revive"), { patient = false }) == "off:nobody to help", "patient up or gone: called off")
	e = errand("arrest")
	look(e, {})
	check(look(e, { dist = 9.0 }) == "walk" and e.t == 0.0, "pushed away: the hold starts over")
	e = errand("revive")
	look(e, { dist = 9.0 })
	check(look(e, { dist = 9.0, now = 12.0 }) == "off:no way there", "no nearer for 10 s: given up")
	return out
end
return D
