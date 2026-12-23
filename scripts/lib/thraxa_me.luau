--!strict
-- You can be knocked down too. Lives in scripts\lib\.
-- During a live round your health is watched every frame. At the down line you do not die: you are
-- put prone (the game's own stance, crawl or lie still), you cannot shoot or loot, and a teammate has
-- 45 s to get you up (thraxa_down.luau sends them). Then you are out: the game's own death, as before.
--
-- Two ways of staying above death:
--   plain     the line is DOWN_PART of your full health; a single hit bigger than that still kills.
--   cushion   (NEEDS_OK) your full health is raised by CUSHION for the round and the line sits above
--             the cushion, so big hits, falls and explosions end in a knock-down, not in death.
-- Whatever was changed is given back at round end, match end, death, unload and on any error here;
-- it is also written to vise.storage, so a reload or a crash is put right at the next start.
--
-- T: the table X.init gets (N, ask, valid, coords, S, dbg, me_bot, player_ped, bot_role, Icons).
local M = {}
M.ON = true -- the switch (M.set_on keeps it)
M.NEEDS_OK = false -- the cushion: ENTITY::SET_ENTITY_MAX_HEALTH, not yet used by any script of ours
M.CUSHION = 500
M.DOWN_PART = 0.45 -- plain: down at this part of full health
M.CUSHION_PART = 0.34 -- cushion: down when this part of your own health is left
M.FINISH_PART = 0.4 -- damage taken while down that ends it
M.UP_PART = 0.6 -- health after a revive
M.BOTS_FINISH = false -- enemy bots go on shooting you while you are down (bots leave downed bots alone)
M.WET = 4.0 -- seconds down in water before you drown

local NONE = string.rep("\0", 16)
local CARBINE = 0x5875B5DC -- the weapon hash our damage calls already pass
local PRONE, STANDING = 2, 0
local NO_CRIT = 209 -- ped config flag "no critical hits" (lib\vise_helpers.luau)
-- attack, aim, reload (lib\contractor_prone.luau), pick up (F)
local SHUT = { 0x07CE1E61, 0xF84FA74F, 0xE30CD707, 0xF2BB78BB }
local STORE, ON_KEY = "thraxa_me", "thraxa_me_on"

local T: any = nil
local st: any = nil -- what is changed now: { ped, max0, cushion, crit, down, last, hurtT }
local dying: any = nil -- the game is being asked to kill you: { ped, round, t0, nextT }
local standing: any = nil -- getting up: { ped, till, nextT }
local spent = 0 -- the round you are already out of
local broken = false
local restored = false
local view: any = nil -- for M.draw

local function health(h: string): number
	local ok, v = T.N("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
	return if ok and type(v) == "number" then v else 0
end
local function set_health(h: string, v: number)
	T.N("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", h, math.floor(v), NONE, false, false)
end
local function max_health(h: string): number
	local ok, v = T.N("ENTITY::GET_ENTITY_MAX_HEALTH", "h,b->i32", h, false)
	return if ok and type(v) == "number" then v else 0
end
local function store(v: any)
	pcall(function()
		vise.storage.set(STORE, v)
	end)
end
local function tell(text: string)
	T.dbg(text)
	pcall(function()
		vise.subtitle.show(text, 3000)
	end)
end

-- ---- Pure rules -------------------------------------------------------------------------------
-- s: down, eff (health above the cushion), downAt, standing (teammates on their feet), elapsed,
-- bleed, taken (damage while down), finish, wet (seconds down in water).
-- "stay" | "down" | "out:<why>"
function M.judge(s: any): string
	if not s.down then
		if s.standing <= 0 then -- nobody could help: fight on until the health is really gone
			return if s.eff <= 0 then "out:killed" else "stay"
		end
		return if s.eff <= s.downAt then "down" else "stay"
	end
	if s.standing <= 0 then
		return "out:nobody left"
	elseif s.elapsed >= s.bleed then
		return "out:bled out"
	elseif s.taken >= s.finish then
		return "out:finished"
	elseif s.wet >= M.WET then
		return "out:drowned"
	end
	return "stay"
end
function M.down_at(max0: number, cushion: number): number
	return math.floor(max0 * (if cushion > 0 then M.CUSHION_PART else M.DOWN_PART))
end

-- ---- State ------------------------------------------------------------------------------------
function M.is_down(): boolean
	return st ~= nil and st.down ~= nil
end
function M.bleed(): number
	local d: any = T ~= nil and T.Icons.x.down
	return if d then d.BLEED else 45.0
end
function M.left(): number
	if not M.is_down() then
		return 0.0
	end
	return math.max(M.bleed() - (T.S.clock - st.down.t0), 0.0)
end

-- Takes everything back. full: you end on full health (a round or match is over).
local function disarm(full: boolean)
	local s = st
	st, view = nil, nil
	if s == nil then
		return
	end
	local b = T.me_bot()
	if b ~= nil then
		if s.down ~= nil then
			b.down = nil
		end
		b.health = -1 -- so that the lower number is not taken for a hit (police timer)
	end
	if not T.valid(s.ped) then
		return -- the record stays in storage for the next look
	end
	local dead = T.ask("ENTITY::IS_ENTITY_DEAD", "h->b", s.ped)
	local v = health(s.ped) - s.cushion
	if s.down ~= nil then
		v = s.max0 * M.UP_PART
		standing = { ped = s.ped, till = T.S.clock + 4.0, nextT = 0.0 }
	end
	if full then
		v = s.max0
	end
	T.N("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", s.ped, NO_CRIT, s.crit)
	if s.cushion > 0 then
		T.N("ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", s.ped, s.max0)
	end
	if not dead and (s.cushion > 0 or s.down ~= nil) then
		set_health(s.ped, math.clamp(v, 1, s.max0))
	end
	store(false)
end

-- A reload or a crash in the middle of a round: give back what the storage says was changed.
local function restore_stored(me: string)
	restored = true
	local ok, rec = pcall(function()
		return vise.storage.get(STORE)
	end)
	if not ok or type(rec) ~= "table" then
		return
	end
	local r: any = rec
	T.N("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", me, NO_CRIT, r.crit == true)
	if r.max ~= r.max0 and max_health(me) == r.max then
		T.N("ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", me, r.max0)
		set_health(me, math.min(health(me), r.max0))
		T.dbg(string.format("player health limit put back to %d (left raised by a stopped script)", r.max0))
	end
	store(false)
end

local function arm(me: string)
	local hp = health(me)
	local max0 = max_health(me)
	if max0 <= 0 then
		max0 = math.max(hp, 150)
	end
	local okf, was = T.N("PED::GET_PED_CONFIG_FLAG", "h,i32->b", me, NO_CRIT)
	local crit = okf and was == true
	local cushion = 0
	if M.NEEDS_OK then
		store({ max0 = max0, max = max0 + M.CUSHION, crit = crit })
		T.N("ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", me, max0 + M.CUSHION)
		set_health(me, hp + M.CUSHION)
		if health(me) >= hp + M.CUSHION // 2 then
			cushion = M.CUSHION
		else -- the game did not take it: plain
			T.N("ENTITY::SET_ENTITY_MAX_HEALTH", "h,i32->", me, max0)
			set_health(me, hp)
		end
	end
	store({ max0 = max0, max = max0 + cushion, crit = crit })
	T.N("PED::SET_PED_CONFIG_FLAG", "h,i32,b->", me, NO_CRIT, true)
	st = { ped = me, max0 = max0, cushion = cushion, crit = crit, down = nil, last = health(me), hurtT = T.S.clock, regenT = 0.0 }
	T.dbg(string.format("player knock-down on: full health %d, cushion %d, down at %d", max0, cushion, M.down_at(max0, cushion)))
end

local function mates_standing(b: any): number
	local role, n = T.bot_role(b), 0
	for _, o in T.S.bots do
		local h = o.handle
		if not o.isPlayer and h ~= nil and T.bot_role(o) == role and not o.dead and not o.down and not o.escaped and T.valid(h) then
			n += 1
		end
	end
	return n
end

-- Enemy bots let go of you (they skip anyone who is down when they pick a target again).
local function call_off(me: string, b: any)
	if M.BOTS_FINISH then
		return
	end
	local role = T.bot_role(b)
	for _, o in T.S.bots do
		local h = o.handle
		if not o.isPlayer and h ~= nil and not o.dead and not o.down and T.bot_role(o) ~= role and T.valid(h)
			and not T.ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", h, false) then
			if o.target == me or T.ask("PED::IS_PED_IN_COMBAT", "h,h->b", h, me) then
				o.target = nil
				T.Icons.x.duels[h] = nil
				T.N("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", h, false, false)
			end
		end
	end
end

local function go_down(me: string, b: any)
	local now = T.S.clock
	st.down = { t0 = now, taken = 0.0, wet = 0.0, askT = now, offT = now }
	standing = nil
	b.down, b.target = true, nil
	if T.ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) then
		T.N("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", me, false, false)
	end
	call_off(me, b)
	tell(string.format("You are down: a teammate has %.0f s to get you up", M.bleed()))
end

-- Out for the round: everything is given back first, then the game's own death (as today).
function M.out(why: string)
	if st == nil then
		return
	end
	local ped = st.ped
	disarm(false)
	local b = T.me_bot()
	if b ~= nil then
		b.down = nil
	end
	standing = nil
	spent = T.S.round
	dying = { ped = ped, round = T.S.round, t0 = T.S.clock, nextT = 0.0 }
	tell("You are out for this round (" .. why .. ")")
end

function M.revive(): boolean
	if not M.is_down() then
		return false
	end
	local me = st.ped
	st.down = nil
	local b = T.me_bot()
	if b ~= nil then
		b.down, b.health = nil, -1
	end
	set_health(me, st.cushion + st.max0 * M.UP_PART)
	st.last, st.hurtT = health(me), T.S.clock
	standing = { ped = me, till = T.S.clock + 4.0, nextT = 0.0 }
	tell("You are back up")
	return true
end
-- An officer bot held you long enough (thraxa_down.luau).
function M.arrest(): boolean
	if not M.is_down() then
		return false
	end
	M.out("arrested")
	return true
end

local function stance(me: string): number
	local ok, v = T.N("PED::_GET_PED_MODE", "h->i32", me)
	return if ok and type(v) == "number" then v else -1
end

local function rise(now: number)
	local r = standing
	if r == nil then
		return
	end
	if now > r.till or not T.valid(r.ped) or T.ask("ENTITY::IS_ENTITY_DEAD", "h->b", r.ped) or stance(r.ped) == STANDING then
		standing = nil
	elseif now >= r.nextT then
		r.nextT = now + 0.3
		T.N("PED::_SET_PED_MODE_TYPE", "h,i32,b->", r.ped, STANDING, false)
	end
end

local function kill(now: number, me: string?)
	local k = dying
	if k == nil then
		return
	end
	-- never after the round is over, never a new body
	if T.S.state ~= "active" or T.S.round ~= k.round or me ~= k.ped or now - k.t0 > 3.0 or not T.valid(k.ped) or T.ask("ENTITY::IS_ENTITY_DEAD", "h->b", k.ped) then
		dying = nil
	elseif now >= k.nextT then
		k.nextT = now + 0.5
		T.N("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", k.ped, 5000, 0, NONE, false, CARBINE)
		set_health(k.ped, 0)
	end
end

local function step(dt: number)
	local S = T.S
	local now = S.clock
	local me = T.player_ped()
	if me ~= nil and not restored and st == nil and T.valid(me) then
		restore_stored(me)
	end
	kill(now, me)
	rise(now)
	local b = T.me_bot()
	local live = M.ON and S.active and S.state == "active" and b ~= nil and me ~= nil and b.handle == me
		and not b.dead and not b.escaped and spent ~= S.round and T.valid(me)
	if st ~= nil and (not live or st.ped ~= me) then
		disarm(not S.active or S.state ~= "active")
	end
	if not live or b == nil or me == nil then
		return
	end
	if T.ask("ENTITY::IS_ENTITY_DEAD", "h->b", me) then -- the game killed you all the same
		if st ~= nil then
			T.dbg("player knock-down: you died outright")
		end
		disarm(false)
		spent = S.round
		return
	end
	if st == nil then
		arm(me)
	end
	local hp = health(me)
	local lost = math.max(st.last - hp, 0)
	if lost > 0 then
		st.hurtT = now
	end
	st.last = hp
	local d = st.down
	if d ~= nil then
		d.taken += lost
		if T.ask("PED::IS_PED_SWIMMING", "h->b", me) then
			d.wet += dt
		else
			d.wet = 0.0
		end
	end
	local verdict = M.judge({
		down = d ~= nil,
		eff = hp - st.cushion,
		downAt = M.down_at(st.max0, st.cushion),
		standing = mates_standing(b),
		elapsed = if d ~= nil then now - d.t0 else 0.0,
		bleed = M.bleed(),
		taken = if d ~= nil then d.taken else 0.0,
		finish = st.max0 * M.FINISH_PART,
		wet = if d ~= nil then d.wet else 0.0,
	})
	if verdict == "down" then
		go_down(me, b)
		return -- health is topped up a moment later, after the mode has seen the hit
	elseif string.sub(verdict, 1, 4) == "out:" then
		M.out(string.sub(verdict, 5))
		return
	end
	view = { max0 = st.max0, eff = hp - st.cushion, cushion = st.cushion, down = d ~= nil }
	if d == nil then
		-- with the cushion the game's own slow recovery never starts: the same, up to half
		if st.cushion > 0 and now - st.hurtT > 8.0 and hp - st.cushion < st.max0 // 2 then
			st.regenT += dt
			if st.regenT >= 0.5 then
				st.regenT = 0.0
				set_health(me, hp + 3)
				st.last = health(me)
			end
		end
		return
	end
	b.down = true
	if now - d.t0 >= 0.25 and hp < st.cushion + st.max0 then -- the whole margin again for the next hit
		set_health(me, st.cushion + st.max0)
		st.last = health(me)
	end
	for _, c in SHUT do
		T.N("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, c, false)
	end
	T.N("PLAYER::DISABLE_PLAYER_FIRING", "u64,b->", 0, true)
	if now - d.offT >= 1.0 then
		d.offT = now
		call_off(me, b)
	end
	if now >= d.askT and stance(me) ~= PRONE and not T.ask("PED::IS_PED_FALLING", "h->b", me)
		and not T.ask("PED::IS_PED_RAGDOLL", "h->b", me) and not T.ask("PED::IS_PED_SWIMMING", "h->b", me)
		and not T.ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", me, false) then
		d.askT = now + 0.5
		T.N("PED::_SET_PED_MODE_TYPE", "h,i32,b->", me, PRONE, false)
	end
end

-- Every frame, from on_tick, right after protect_player_from_team.
function M.tick(dt: number)
	if T == nil or broken then
		return
	end
	local ok, err = pcall(step, dt)
	if not ok then
		broken = true
		pcall(disarm, false)
		T.dbg("player knock-down switched off after an error: " .. tostring(err))
	end
end

function M.reset() -- round start and match end
	if T == nil then
		return
	end
	pcall(disarm, true)
	dying, spent = nil, 0
end
function M.unload()
	M.reset()
	if T ~= nil and standing ~= nil and T.valid(standing.ped) then
		T.N("PED::_SET_PED_MODE_TYPE", "h,i32,b->", standing.ped, STANDING, false)
	end
	standing = nil
end
function M.set_on(v: boolean)
	M.ON = v
	pcall(function()
		vise.storage.set(ON_KEY, v)
	end)
end
function M.init(t: any)
	T = t
	broken, restored = false, false
	local ok, v = pcall(function()
		return vise.storage.get(ON_KEY)
	end)
	if ok and type(v) == "boolean" then
		M.ON = v
	end
end

function M.draw() -- from the screen callback only
	local v = view
	if T == nil or v == nil or not T.S.active or T.S.state ~= "active" then
		return
	end
	local ui: any = vise.ui
	local ok, w: any, h: any = pcall(ui.viewport_size)
	if not ok or type(w) ~= "number" or type(h) ~= "number" or h < 100 then
		w, h = 1920, 1080
	end
	local k = h / 1080
	local bw, x = 420 * k, w / 2 - 210 * k
	if v.down and M.is_down() then
		local y = h * 0.66
		local left = M.left()
		ui.draw_rect(x, y, bw, 78 * k, 0.12, 0.02, 0.02, 0.9, 8 * k)
		ui.draw_rect(x + 12 * k, y + 60 * k, bw - 24 * k, 8 * k, 1, 1, 1, 0.18, 2 * k)
		ui.draw_rect(x + 12 * k, y + 60 * k, (bw - 24 * k) * math.clamp(left / M.bleed(), 0.0, 1.0), 8 * k, 0.9, 0.15, 0.1, 1, 2 * k)
		ui.draw_text(x + 14 * k, y + 8 * k, string.format("YOU ARE DOWN  %d s", math.ceil(left)), 255, 255, 255, 255)
		local d: any = T.Icons.x.down
		local coming = "Crawl to your team or lie still"
		local rescuer: any = d and d.rescuer_of
		local _, who: any = pcall(rescuer :: any, st.ped)
		if type(who) == "table" then
			coming = string.format("Teammate %s%d is coming to help", who.team, who.idx)
			local a, c = T.coords(who.handle)
			local mx, my = T.coords(st.ped)
			if a ~= nil and mx ~= nil then
				coming ..= string.format("  (%.0f m)", math.sqrt((a - mx) ^ 2 + (c - my) ^ 2))
			end
		end
		ui.draw_text(x + 14 * k, y + 32 * k, coming, 255, 255, 255, 255)
	elseif v.cushion > 0 and v.eff < v.max0 then
		-- the game's own bar counts the cushion, so it reads too high: your real health
		local y = h * 0.93
		ui.draw_rect(x + 110 * k, y, 200 * k, 8 * k, 1, 1, 1, 0.2, 2 * k)
		ui.draw_rect(x + 110 * k, y, 200 * k * math.clamp(v.eff / v.max0, 0.0, 1.0), 8 * k, 0.9, 0.3, 0.2, 1, 2 * k)
	end
end

function M.test(): { any }
	local out: { any } = {}
	local function check(ok: boolean, text: string)
		table.insert(out, { ok = ok, text = text })
	end
	local function j(change: { [string]: any }): string
		local s: any = { down = false, eff = 200, downAt = 90, standing = 4, elapsed = 0, bleed = 45, taken = 0, finish = 80, wet = 0 }
		for k, v in change do
			s[k] = v
		end
		return M.judge(s)
	end
	check(j({}) == "stay", "healthy: nothing happens")
	check(j({ eff = 90 }) == "down", "at the line: down")
	check(j({ eff = -300 }) == "down", "a huge hit into the cushion: down, not dead")
	check(j({ eff = 40, standing = 0 }) == "stay", "nobody left to help: you fight on")
	check(j({ eff = 0, standing = 0 }) == "out:killed", "nobody left and no health: out")
	check(j({ down = true, elapsed = 44.9 }) == "stay", "down for 44.9 s: still time")
	check(j({ down = true, elapsed = 45 }) == "out:bled out", "45 s: out")
	check(j({ down = true, standing = 0 }) == "out:nobody left", "last teammate falls: out at once")
	check(j({ down = true, taken = 79 }) == "stay", "some damage while down: still there")
	check(j({ down = true, taken = 80 }) == "out:finished", "more damage while down: finished")
	check(j({ down = true, wet = M.WET }) == "out:drowned", "down in water: drowned")
	check(M.down_at(200, 0) == math.floor(200 * M.DOWN_PART), "plain line")
	check(M.down_at(200, 500) == math.floor(200 * M.CUSHION_PART), "cushion line")
	return out
end

return M
