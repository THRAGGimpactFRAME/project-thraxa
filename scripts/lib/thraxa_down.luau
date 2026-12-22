--!strict
-- Knock-downs and revives. Lives in scripts\lib\.
-- A bot whose health falls under about a third goes down the game's own way (its "dying" state, the
-- yellow hit marker) instead of dying. Down, they bleed: BLEED seconds, then they die, and at once
-- when nobody of their team is left standing. More hits kill them sooner. Hold F (Triangle / Y on a
-- controller) next to a teammate for HOLD seconds and they are back up.
-- The game: health under ~50 of 150 with "can be incapacitated" on = down; health raised = up again.
local D = {}
D.HOLD = 5.0 -- seconds the button is held
D.BLEED = 45.0 -- seconds down before they die
D.REACH = 3.0 -- metres (a falling body slides about 2 m); 0.6 more once the button is held
D.LEVEL = 48 -- health while down
D.UP = 90 -- health after a revive (of 150)
D.CONTROL = 0xF2BB78BB -- the game's control behind F / Triangle
D.show = nil :: any -- what the screen shows now
D.fake = false -- self-test: the button is held
D.log = { down = 0, up = 0, bled = 0, finished = 0 }
D.hold = 0.0 -- how long the button has been held on `D.who`
D.who = nil :: string?
local NONE = string.rep("\0", 16)
local known: { [string]: boolean } = {} -- bots that may go down
local down: { [string]: any } = {} -- [bot] = { t0, hp }
local last, pollT = 0.0, 0.0
local released = true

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

local function poll(T: any)
	local now = T.S.clock
	local standing: { [string]: number } = {}
	for _, b in T.S.bots do
		local h = b.handle
		if h ~= nil and not b.dead and not b.escaped and down[h] == nil and T.valid(h) then
			standing[b.team] = (standing[b.team] or 0) + 1
		end
	end
	for _, b in T.S.bots do
		local h = b.handle
		if h == nil or b.isPlayer or not T.valid(h) then
			b.down = nil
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

local function pressed(T: any): boolean
	return D.fake or vise.input.is_down("F") or T.ask("PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, D.CONTROL) == true
end

local function draw(b: any, part: number, left: number)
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
	ui.draw_text(x + 14 * k, y + 8 * k, string.format("Hold F: revive teammate %s  (%d s left)", name(b), math.max(math.ceil(left), 0)), 255, 255, 255, 255)
end

function D.tick(T: any) -- every frame of a running round
	local now = T.S.clock
	local dt = math.clamp(now - last, 0.0, 0.2)
	last = now
	pollT += dt
	if pollT >= 0.2 then
		pollT = 0.0
		poll(T)
	end
	D.show = nil
	local b, me = T.me_bot(), T.player_ped()
	local near, nearD = nil, D.REACH + (if D.hold > 0 then 0.6 else 0.0)
	if b ~= nil and me ~= nil and not b.dead and not b.escaped and not T.ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, true) then
		local x, y, z = T.coords(me)
		if x ~= nil then
			for _, o in T.S.bots do
				local h = o.handle
				if o.down and h ~= nil and o.team == b.team and down[h] ~= nil and not down[h].bled and T.valid(h) then
					local ox, oy, oz = T.coords(h)
					if ox ~= nil and math.abs(z - oz) <= 1.8 and T.dist2d(x, y, ox, oy) <= nearD then
						near, nearD = o, T.dist2d(x, y, ox, oy)
					end
				end
			end
		end
	end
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
	local d = down[near.handle]
	if D.hold >= D.HOLD then
		D.hold, released = 0.0, false
		D.up(T, near)
		return
	end
	D.show = { b = near, part = D.hold / D.HOLD, left = D.BLEED - (now - d.t0), at = now }
end
function D.draw() -- from the screen callback only: drawing anywhere else is an error
	local s = D.show
	if s ~= nil then
		draw(s.b, s.part, s.left)
	end
end
return D
