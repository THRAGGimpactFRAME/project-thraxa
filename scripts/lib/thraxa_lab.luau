--!strict
-- Battle watch (tools/lab.sh): a match between the bots with you out of harm's way; every 10 s the log
-- says who lives, who shoots and who hits. Only started by the event "thraxa:side" with "lab".
local L = {}
L.on = false
L.SECONDS = 110.0
local t, snap, going = 0.0, 0.0, false
local down: any = nil -- the knock-down test ("lab-down"): ways to put a raider bot down and get him up again
local car: any = nil -- the vehicle test ("lab-cars"): each car and the helicopter shot at and blown up,
-- first empty (must stay whole), then with a raider in it (must take damage)
function L.start(cars: boolean?, downs: boolean?)
	down = if downs then { phase = "next", t = 0.0, used = {}, bad = 0 } else nil
	car = if cars then { i = 0, phase = "next", t = 0.0, bad = 0 } else nil
	L.on, t, snap, going = true, 0.0, 0.0, false
end
local function state(T: any): string
	local S, text = T.S, {}
	for _, role in { "guard", "raider", "police" } do
		local n, hp, duel, seen, inside = 0, 0, 0, 0, 0
		for _, b in S.bots do
			local h = b.handle
			if not b.isPlayer and T.bot_role(b) == role and not b.dead and h ~= nil and T.valid(h) then
				local ok, v = T.N("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
				local x, y, z = T.coords(h)
				local d = T.Icons.x.duels[h]
				n += 1
				hp += if ok and type(v) == "number" then v else 0
				duel += if d ~= nil then 1 else 0
				seen += if d ~= nil and d.see then 1 else 0
				inside += if x ~= nil and T.in_building(x, y, z) then 1 else 0
			end
		end
		table.insert(text, string.format("%s %d alive (health %d, inside %d, fighting %d, in sight %d)", role, n, hp, inside, duel, seen))
	end
	local g = T.Icons.x.duelLog
	return string.format("%s | shots %d hits %d", table.concat(text, " | "), g.shots, g.hits)
end
local function detail(T: any)
	local me = T.player_ped()
	local mx, my, mz = 0.0, 0.0, 0.0
	if me ~= nil then
		mx, my, mz = T.coords(me)
	end
	for _, b in T.S.bots do
		local h = b.handle
		if not b.isPlayer and not b.dead and h ~= nil and T.valid(h) then
			local x, y, z = T.coords(h)
			local d = T.Icons.x.duels[h]
			if x ~= nil and mx ~= nil then
				local to = "no duel"
				if d ~= nil and T.valid(d.o) then
					local a, c, e = T.coords(d.o)
					to = string.format("target %.1f m, %.1f up, see %s, ordered %.1f s ago", T.dist2d(x, y, a, c), e - z, tostring(d.see), T.S.clock - d.orderT)
				elseif b.target ~= nil then
					to = "target you or other"
				end
				local _, gun = T.N("WEAPON::IS_PED_ARMED", "h,i32->b", h, 4)
				T.dbg(string.format("LAB   %s%d at %.1f,%.1f,%.1f (%.0f m from you): %s, gun %s", T.bot_role(b), b.idx, x - mx, y - my, z - mz, T.dist2d(x, y, mx, my), to, tostring(gun)))
			end
		end
	end
end
local function health(T: any, v: string): { number }
	local out = {}
	for _, n in { "VEHICLE::GET_VEHICLE_BODY_HEALTH", "VEHICLE::GET_VEHICLE_ENGINE_HEALTH" } do
		local ok, a = T.N(n, "h->f32", v)
		table.insert(out, if ok and type(a) == "number" then a else -1)
	end
	local ok, e = T.N("ENTITY::GET_ENTITY_HEALTH", "h->i32", v)
	table.insert(out, if ok and type(e) == "number" then e else -1)
	return out
end
local function assault(T: any, v: string, boom: boolean)
	local x, y, z = T.coords(v)
	if x == nil then
		return
	end
	if boom then
		T.N("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", x + 1.5, y, z, 0, 1.0, true, false, 0.0)
		return
	end
	for k = 0, 7 do
		local w = k * math.pi / 4
		T.N("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b->", x + math.sin(w) * 6.0, y + math.cos(w) * 6.0, z + 0.8, x, y, z + 0.1, 60, true, 0x298D4E30, T.player_ped(), true, -1.0, false)
	end
end
local function car_tick(dt: number, T: any)
	local S = T.S
	car.t += dt
	local v = car.v
	if car.phase == "next" then
		car.i += 1
		local list = { S.raiderCars[1], S.heli, S.raiderCars[2], S.raiderCars[3] }
		if car.i > 4 then
			L.on = false
			T.Icons.x.handsOff = {}
			T.dbg("LAB DONE vehicles: " .. car.bad .. " wrong")
			T.stop_match(true)
			return
		end
		car.name = ({ "car 1", "helicopter", "car 2", "car 3" })[car.i]
		car.v = list[car.i]
		if car.v == nil or not T.valid(car.v) then
			T.dbg("LAB " .. car.name .. ": not there")
			return
		end
		car.phase, car.t, car.step, car.h0 = "empty", 0.0, 0, health(T, car.v)
	elseif not T.valid(v) then
		T.dbg(string.format("LAB %s: gone (%s)", car.name, car.phase))
		car.phase = "next"
	elseif car.step == 0 and car.t > 1.0 then
		car.step = 1
		assault(T, v, false)
	elseif car.step == 1 and car.t > 1.8 then
		car.step = 2
		car.h1 = health(T, v)
		assault(T, v, true)
	elseif car.step == 2 and car.t > 3.5 then
		local a, b, c = car.h0, car.h1, health(T, v)
		local hurt = c[1] < a[1] - 1 or c[2] < a[2] - 1 or c[3] < a[3]
		local good = hurt == (car.phase == "raider in it")
		car.bad += if good then 0 else 1
		T.dbg(string.format("LAB %s, %s: %s (body %.0f > bullets %.0f > blast %.0f, engine %.0f > %.0f > %.0f, health %d > %d > %d)", car.name, car.phase, if good then "right" else "WRONG", a[1], b[1], c[1], a[2], b[2], c[2], a[3], b[3], c[3]))
		if car.phase == "empty" then
			for _, b2 in S.bots do
				if b2.handle ~= nil and not b2.isPlayer and not b2.dead and not b2.used and T.bot_role(b2) == "raider" and T.valid(b2.handle) then
					b2.used = true
					T.N("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", b2.handle, v, -1)
					break
				end
			end
			car.phase, car.t, car.step, car.h0 = "raider in it", -1.0, 0, c
		else
			car.phase = "next"
		end
	end
end
-- "lab-down": knock-downs and revives (thraxa_down.luau), checked step by step.
local function down_say(T: any, good: boolean, what: string)
	down.bad += if good then 0 else 1
	T.dbg("LAB " .. (if good then "right" else "WRONG") .. ": " .. what)
end
local function down_take(T: any, role: string, away: number): any -- a fresh bot in front of you
	for _, b in T.S.bots do
		if b.handle ~= nil and not b.isPlayer and not b.dead and not b.down and not down.used[b.handle] and T.bot_role(b) == role and T.valid(b.handle) then
			down.used[b.handle] = true
			local x, y, z = T.coords(T.player_ped())
			local ok, _, _, yaw = T.N("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", 2)
			local w = if ok and type(yaw) == "number" then yaw else 0.0
			T.set_ped_pos(b.handle, x - math.sin(w) * away, y + math.cos(w) * away, z)
			T.N("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", b.handle, false, false)
			return b
		end
	end
	return nil
end
local function hp_of(T: any, b: any): number
	local ok, v = T.N("ENTITY::GET_ENTITY_HEALTH", "h->i32", b.handle)
	return if ok and type(v) == "number" then v else -1
end
local function down_tick(dt: number, T: any)
	local D = T.Icons.x.down
	down.t += dt
	local p, tm, b = down.phase, down.t, down.b
	local function go(phase: string)
		down.phase, down.t = phase, 0.0
	end
	if p == "next" then
		down.used, down.bad = {}, 0
		if L.long then
			down.lie = {}
			for i = 1, 3 do
				local r = down_take(T, "raider", 0.5 + i * 1.7)
				if r ~= nil then
					table.insert(down.lie, { b = r, at = nil :: number?, over = nil :: number? })
				end
			end
			down.b, down.look = if down.lie[1] ~= nil then down.lie[1].b else nil, 0.0
			go("l1")
			return
		end
		down.b = down_take(T, "raider", 1.6)
		go("a1")
	elseif b == nil then
		down_say(T, false, "no bot left for " .. p)
		go("end")
	elseif p == "l1" and tm > 1.5 then
		for _, r in down.lie do
			T.N("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", r.b.handle, 62, string.rep("\0", 16), false, false)
			D.hit(T, r.b.handle, 24)
		end
		go("l2")
	elseif p == "l2" then
		local open = 0
		down.look += dt
		for i, r in down.lie do
			if r.over == nil and (r.b.dead or not r.b.down) and tm > 1.5 then
				r.over = tm
				down_say(T, r.b.dead == true and tm > D.BLEED - 1.0 and tm < D.BLEED + 2.0, string.format("teammate %d nobody helped: over after %.1f s of %.0f (dead %s)", i, tm, D.BLEED, tostring(r.b.dead)))
			end
			if r.over == nil and r.b.down and r.flat == nil and tm > 2.0 and not T.ask("PED::_IS_PED_DYING", "h->b", r.b.handle) then
				r.flat = tm
				T.dbg(string.format("LAB note: teammate %d lies flat after %.1f s (health %d)", i, tm, hp_of(T, r.b)))
				T.dbg("LAB SNAP flat")
			end
			if r.over == nil and r.flat ~= nil and not down.upped and tm > r.flat + 6.0 then
				down.upped = true
				r.over, r.up = tm, tm
				D.up(T, r.b)
			end
			if r.up ~= nil and tm > r.up + 4.0 then
				r.up = nil
				local _, _, z = T.coords(r.b.handle)
				down_say(T, not r.b.dead and not r.b.down and hp_of(T, r.b) > 80, string.format("teammate %d revived from lying flat: health %d, down %s, dead %s, z %.2f", i, hp_of(T, r.b), tostring(r.b.down), tostring(r.b.dead), z or 0.0))
				T.dbg("LAB SNAP upagain")
			end
			open += if r.over == nil or r.up ~= nil then 1 else 0
			if down.look > 2.0 and r.over == nil then
				local d: any = D.info(r.b.handle)
				local _, _, z = T.coords(r.b.handle)
				T.dbg(string.format("LAB lie %d at %.0f s: health %d (kept at %s), dying %s, z %.2f", i, tm, hp_of(T, r.b), tostring(d and d.hp), tostring(T.ask("PED::_IS_PED_DYING", "h->b", r.b.handle)), z or 0.0))
			end
		end
		if down.look > 2.0 then
			down.look = 0.0
		end
		if open == 0 or tm > D.BLEED + 8.0 then
			go("end")
		end
	elseif p == "a1" and tm > 1.5 then
		T.N("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", b.handle, 62, string.rep("\0", 16), false, false)
		D.hit(T, b.handle, 24)
		go("a2")
	elseif p == "a2" and tm > 2.0 then
		down_say(T, b.down == true and not b.dead, string.format("a teammate at 62 of 150 hit for 24 is down, not dead (health %d)", hp_of(T, b)))
		D.fake = true
		go("a3")
	elseif p == "a3" and tm > 3.0 then
		D.fake = false
		T.dbg("LAB SNAP down")
		go("a4")
	elseif p == "a4" and tm > 1.0 then
		down_say(T, b.down == true and D.hold == 0.0, "holding 3 s is not enough and starts over")
		D.fake = true
		go("a5")
	elseif p == "a5" and (not b.down or tm > 8.0) then
		D.fake = false
		down_say(T, not b.down and not b.dead and tm > 4.8 and tm < 5.6, string.format("held %.1f s: the teammate is back", tm))
		go("a6")
	elseif p == "a6" and tm > 3.0 then
		down_say(T, not b.down and hp_of(T, b) > 80 and not T.ask("PED::_IS_PED_DYING", "h->b", b.handle), string.format("and still up 3 s later (health %d)", hp_of(T, b)))
		T.dbg("LAB SNAP up")
		down.b, D.BLEED = down_take(T, "raider", 4.0), 8.0
		go("b1")
	elseif p == "b1" and tm > 1.0 then
		T.N("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", b.handle, 62, string.rep("\0", 16), false, false)
		down_say(T, D.hit(T, b.handle, 24), "a bot's hit that takes the last third puts them down")
		go("b2")
	elseif p == "b2" and tm > 3.0 and not down.said then
		down.said = true
		down_say(T, b.down == true and not b.dead, "down after that hit")
	elseif p == "b2" and (b.dead or tm > 12.0) then
		down_say(T, b.dead and tm > 7.0, string.format("nobody helped: dead after %.1f s (set to 8 for this test)", tm))
		down.b, D.BLEED = down_take(T, "guard", 5.0), 45.0
		go("c1")
	elseif p == "c1" and b.dead and not b.down and (down.heads or 0) < 2 then
		down.heads = (down.heads or 0) + 1 -- a hit in the head kills at once: another one
		T.dbg(string.format("LAB note: killed outright by %d bullet(s)", math.floor(tm / 0.5)))
		down.b = down_take(T, "guard", 5.0)
		go("c1")
	elseif p == "c1" and (b.down or b.dead or tm > 14.0) then
		down_say(T, b.down == true and not b.dead, string.format("an enemy you shoot goes down first (health %d, %.1f s)", hp_of(T, b), tm))
		T.dbg("LAB SNAP enemy")
		go("c2")
	elseif p == "c2" and (b.dead or tm > 14.0) then
		down_say(T, b.dead == true, string.format("and dies from more bullets (%.1f s)", tm))
		down.b = down_take(T, "raider", 1.6)
		go("k1")
	elseif p == "c1" or (p == "c2" and tm > 2.0) then
		down.gun = (down.gun or 0.0) + dt
		if down.gun > 0.5 then
			down.gun = 0.0
			local x, y, z = T.coords(b.handle)
			local a, c, e = T.coords(T.player_ped())
			if x ~= nil and a ~= nil then
				down.shot = (down.shot or 0) + 1
				local low = ({ 0.0, 0.1, 0.25, 0.5, 0.8 })[down.shot % 5 + 1] -- crawling the middle is 1 m up, flat it is on the ground
				local zz = if b.down then z - low else z + 0.1
				if p == "c2" then
					local d: any = D.info(b.handle)
					T.dbg(string.format("LAB shot %d: last one landed %s; health %d (kept at %s), dying %s, dead %s; at %.2f,%.2f,%.2f, aiming %.2f lower", down.shot,
						tostring(T.ask("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", b.handle, T.player_ped(), true, true)), hp_of(T, b),
						tostring(d and d.hp), tostring(T.ask("PED::_IS_PED_DYING", "h->b", b.handle)), tostring(T.ask("ENTITY::IS_ENTITY_DEAD", "h->b", b.handle)), x, y, z, low))
					T.N("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", b.handle)
				end
				T.N("MISC::SHOOT_SINGLE_BULLET_BETWEEN_COORDS", "v3,v3,i32,b,u32,h,b,f32,b->", a + (x - a) * 0.4, c + (y - c) * 0.4, e + 0.5, x, y, zz, 25, true, 0x5875B5DC, T.player_ped(), true, -1.0, false)
			end
		end
	elseif p == "k1" and tm > 1.5 then
		T.N("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", b.handle, 62, string.rep("\0", 16), false, false)
		D.hit(T, b.handle, 24)
		go("k2")
	elseif p == "k2" and tm > 2.0 then
		T.dbg("LAB KEY")
		go("k3")
	elseif p == "k3" and (not b.down or tm > 20.0) then
		down_say(T, not b.down and not b.dead, "the real F key, held, brings a teammate back")
		go("end")
	elseif p == "end" and tm > 1.0 then
		L.on = false
		D.BLEED, D.fake = 45.0, false
		T.Icons.x.handsOff = {}
		T.dbg("LAB DONE: " .. down.bad .. " wrong")
		T.stop_match(true)
	end
end
function L.tick(dt: number, T: any)
	if not L.on then
		return
	end
	local S = T.S
	t += dt
	if not going then
		if S.active and S.state == "active" and T.living_role("guard") > 0 and T.living_role("raider") > 0 then
			S.setupLeft = math.min(S.setupLeft, 0.5)
			local me = T.player_ped()
			if me ~= nil then
				T.N("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", me, true)
			end
			T.Icons.x.duelLog = { shots = 0, hits = 0, kills = 0 }
			going, t = true, 0.0
		elseif t > 60.0 then
			L.on = false
			T.dbg("LAB DONE: the match never got going")
			T.stop_match(true)
		end
		return
	end
	if car ~= nil or down ~= nil then
		for _, b in S.bots do
			if b.handle ~= nil then
				T.Icons.x.handsOff[b.handle] = true
			end
		end
		if t > 4.0 and down ~= nil then
			down_tick(dt, T)
		elseif t > 4.0 then
			car_tick(dt, T)
		end
		return
	end
	snap += dt
	if snap >= 10.0 then
		snap = 0.0
		T.dbg(string.format("LAB SNAP %.0f s: %s", t, state(T)))
		if t > 35.0 and t < 46.0 then
			detail(T)
		end
	end
	if t >= L.SECONDS or not S.active or S.state ~= "active" then
		L.on = false
		T.dbg(string.format("LAB DONE after %.0f s (%s): %s", t, tostring(S.state), state(T)))
		T.stop_match(true)
	end
end
-- Fight test 2: the two bots must see each other. The loot spot differs every round and one is a narrow
-- room, so the marked guard spawns are tried after it (true: placed again, the watch starts over).
function L.face(T: any, st: any, h: string?, o: string?): boolean
	if h == nil or o == nil or not T.valid(h) or not T.valid(o) or st.t < 0.6 or st.faced == true then
		return false
	end
	local ok, los = T.N("ENTITY::HAS_ENTITY_CLEAR_LOS_TO_ENTITY", "h,h,i32->b", h, o, 17)
	st.face = (st.face or 0) + 1
	local places: { { any } } = {}
	for _, g in T.marks.guard do
		table.insert(places, { g, 0.0, 1.5 } :: { any })
		table.insert(places, { g, 1.5, 0.0 } :: { any })
	end
	local f = places[st.face]
	if (st.face > 1 and ok and los == true) or f == nil then
		st.faced = true
		T.dbg(string.format("fight test 2: the two see each other: %s (place %d)", tostring(los), st.face))
		return false
	end
	local g, ax, ay = f[1], f[2], f[3]
	T.N("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", o, false, false) -- the target stands still
	T.set_ped_pos(h, g.x + ax, g.y + ay, g.z)
	T.set_ped_pos(o, g.x - ax, g.y - ay, g.z)
	local me = T.player_ped()
	if me ~= nil then
		T.set_ped_pos(me, g.x + ay * 0.8, g.y + ax * 0.8, g.z)
	end
	T.Icons.x.duels[h] = nil
	T.Icons.x.attack(T, h, o)
	st.fc, st.t = { 0, 0, 0, 0, 0, 0 }, 0.0
	return true
end
-- Test commands sent as "thraxa:side"; what comes back is the side to start (nil: nothing to start).
function L.event(what: string, T: any): string?
	local I = T.Icons
	if string.sub(what, 1, 3) == "lab" then -- "lab", "lab-cars", "lab-guard", "lab-police"
		L.start(what == "lab-cars", what == "lab-down" or what == "lab-long")
		L.long = what == "lab-long" -- three teammates left lying: each must last the full time
		return if what == "lab" or what == "lab-cars" or what == "lab-down" or what == "lab-long" then "raider" else string.sub(what, 5)
	elseif string.sub(what, 1, 5) == "mark " then -- "mark police X Y Z": puts back a mark a test took away
		local kind, x, y, z = string.match(what, "^mark (%a+) (%S+) (%S+) (%S+)$")
		local list = if kind ~= nil then T.marks[kind] else nil
		local a, b, c = tonumber(x), tonumber(y), tonumber(z)
		if list ~= nil and a ~= nil and b ~= nil and c ~= nil then
			table.insert(list, { x = a, y = b, z = c })
			vise.storage.set("spawn_marks", T.marks)
			T.dbg(string.format("mark put back: %s #%d", tostring(kind), #list))
		end
	elseif what == "me" or what == "die" or string.sub(what, 1, 5) == "hurt " or string.sub(what, 1, 3) == "hp " then -- your own health: read it, end it, take some off
		local me = T.player_ped()
		if me ~= nil then
			local n = tonumber(string.sub(what, 6))
			if what == "die" then
				T.N("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", me, 0, string.rep("\0", 16), false, false)
			elseif string.sub(what, 1, 3) == "hp " then
				T.N("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", me, tonumber(string.sub(what, 4)) or 50, string.rep("\0", 16), false, false)
			elseif n ~= nil then
				local by = string.rep("\0", 16)
				for _, b in T.S.bots do -- an enemy did it
					if not b.isPlayer and not b.dead and b.handle ~= nil and T.me_bot() ~= nil and b.team ~= T.me_bot().team then
						by = b.handle
						break
					end
				end
				T.N("PED::APPLY_DAMAGE_TO_PED", "h,i32,i32,h,b,u32->", me, n, 0, by, false, 0x362C337E)
			end
			local _, hp = T.N("ENTITY::GET_ENTITY_HEALTH", "h->i32", me)
			local _, top = T.N("ENTITY::GET_ENTITY_MAX_HEALTH", "h,b->i32", me, false)
			local x, y, z = T.coords(me)
			T.dbg(string.format("ME: health %s of %s, dead %s, down %s, at %.0f,%.0f,%.0f, round %d %s", tostring(hp), tostring(top), tostring(T.ask("ENTITY::IS_ENTITY_DEAD", "h->b", me)),
				tostring(I.me.is_down()), x or 0, y or 0, z or 0, T.S.round, T.S.state))
		end
	elseif string.sub(what, 1, 6) == "build " then -- "build open 0 0 9": keys of build mode one after another
		for key in string.gmatch(string.sub(what, 7), "%S+") do
			local lines = I.build.press(key)
			T.dbg(string.format("BUILD %s: %s | %s | %s", key, lines[1], lines[2], T.S.roundTag or ""))
		end
	elseif what == "key entry" then -- the keys of prep and of F, pressed by the test
		I.x.prep.fake.entry = true
	elseif string.sub(what, 1, 5) == "play " then -- "play 11+32 28 0D": real key codes, one press after another
		local groups = {}
		for word in string.gmatch(string.sub(what, 6), "%S+") do
			local g = {}
			for c in string.gmatch(word, "%x+") do
				table.insert(g, tonumber(c, 16) or 0)
			end
			table.insert(groups, g)
		end
		I.keys.play(groups)
	elseif string.sub(what, 1, 5) == "look " then -- "look MODEL X Y Z": one vehicle model, in growing circles round a spot
		local mdl, x, y, z = string.match(what, "^look (%S+) (%S+) (%S+) (%S+)$")
		local a, b, c = tonumber(x), tonumber(y), tonumber(z)
		if mdl ~= nil and a ~= nil and b ~= nil and c ~= nil then
			for r = 10, 100, 10 do
				T.dbg(string.format("LOOK %s within %d m", mdl, r))
				local ok, v = I.closest_vehicle(a, b, c, r, mdl, 0x2)
				if not ok then
					break
				end
				if T.valid(v) then
					local vx, vy, vz = T.coords(v)
					T.dbg(string.format("LOOK found at %.1f,%.1f,%.1f", vx or 0.0, vy or 0.0, vz or 0.0))
					break
				end
			end
		end
	elseif what == "skiptest" then -- a lookup that fails before it reaches the game: its model must be saved and skipped
		local S, name = T.S, "thraxa-test"
		local pause, faults = S.vlookPause, S.vlookFaults
		S.vlookPause = 0.0
		local ok1 = I.closest_vehicle(0.0, 0.0, 0.0, 1.0, name, 0x2)
		local paused = S.vlookPause > S.clock
		local okg, saved = pcall(vise.storage.get, "thraxa_bad_vehicles")
		local kept = okg and type(saved) == "table" and table.find(saved :: any, name) ~= nil
		S.vlookPause = 0.0
		local ok2, v2 = I.closest_vehicle(0.0, 0.0, 0.0, 1.0, name, 0x2)
		I.skip_vehicle(name, false)
		S.vlookPause, S.vlookFaults = pause, faults
		T.dbg(string.format("SKIPTEST failed=%s paused=%s saved=%s skipped after=%s", tostring(not ok1), tostring(paused), tostring(kept), tostring(ok2 and v2 == nil)))
	elseif string.sub(what, 1, 5) == "zone " then -- "zone escape 60": test corners (never saved) that far round the building; "zone escape off"
		local role, far = string.match(what, "^zone (%S+) (%S+)$")
		local marks = T.marks
		if role ~= nil and marks[role] ~= nil then
			local lo, hi = { x = math.huge, y = math.huge, z = math.huge }, { x = -math.huge, y = -math.huge, z = 0.0 }
			for _, p in marks.building do
				lo.x, lo.y, lo.z = math.min(lo.x, p.x), math.min(lo.y, p.y), math.min(lo.z, p.z)
				hi.x, hi.y = math.max(hi.x, p.x), math.max(hi.y, p.y)
			end
			local r = tonumber(far)
			-- a flat block goes on the roof, round the helicopter's height
			local z = if string.sub(role, 1, 5) == "floor" and marks.heli[1] ~= nil then marks.heli[1].z else lo.z
			marks[role] = if r == nil then {} else {
				{ x = lo.x - r, y = lo.y - r, z = z }, { x = hi.x + r, y = lo.y - r, z = z },
				{ x = hi.x + r, y = hi.y + r, z = z }, { x = lo.x - r, y = hi.y + r, z = z },
			}
			T.dbg(string.format("ZONE %s: %d corners, x %.0f..%.0f y %.0f..%.0f z %.1f", role, #marks[role], lo.x - (r or 0), hi.x + (r or 0), lo.y - (r or 0), hi.y + (r or 0), z))
		end
	elseif what == "guards-dead" then -- as if every guard had been killed
		T.S.guardsSeen, T.S.guardsDead, T.S.raiderLock = true, true, false
	elseif what == "where" then
		local b, x, y, z = T.me_bot(), T.coords(T.player_ped())
		if b ~= nil and x ~= nil then
			T.dbg(string.format("WHERE %s at %.1f,%.1f,%.1f in building %s, prep left %.0f, entered %s, in police zone %s, escaped %s, wall %d pieces", T.bot_role(b), x, y, z, tostring(T.in_building(x, y, z)), T.S.setupLeft, tostring(b.entered == true), tostring(b.inZone == true), tostring(b.escaped == true), #I.x.wall))
		end
	elseif string.sub(what, 1, 5) == "tour " then -- "tour K": go to that test; "tour stop"
		local i = 0
		for n, t in I.tour.TESTS do
			i = if t.id == string.sub(what, 6) then n else i
		end
		if string.sub(what, 6, 12) == "forget " then -- "tour forget L": a mark a test made
			I.tour.forget(string.sub(what, 13))
		elseif what == "tour stop" then
			I.tour.stop()
		elseif I.tour.TESTS[i] ~= nil then
			I.tour.go(i)
		end
	elseif string.sub(what, 1, 5) == "back " then -- "back 82ACE2D4 0": one lent item out of your bag
		I.x.goods_do(what)
	elseif what == "hit" then -- as if the first hit had just landed
		T.S.firstHit, T.S.policeTimer = true, 0.0
	elseif what == "gone" then -- one raider bot counts as escaped: the police may confiscate at the round's end
		for _, b in T.S.bots do
			if T.bot_role(b) == "raider" and not b.isPlayer and not b.dead then
				b.escaped = true
				break
			end
		end
	elseif what == "menu" then
		T.dbg("MENU: " .. I.menu.words())
	elseif what == "key place" then
		I.x.prep.fake.place = true
	elseif what == "key f" or what == "key f-up" then
		I.x.down.fake = what == "key f"
	elseif string.sub(what, 1, 5) == "goto " then -- "goto X Y Z": put the player there
		local x, y, z = string.match(what, "^goto (%S+) (%S+) (%S+)$")
		local a, b, c = tonumber(x), tonumber(y), tonumber(z)
		local me = T.player_ped()
		if me ~= nil and a ~= nil and b ~= nil and c ~= nil then
			T.set_ped_pos(me, a, b, c)
		end
	elseif what == "beside" then -- knock down the nearest enemy that can be arrested and stand next to them
		local me, mine = T.player_ped(), T.me_bot()
		if me ~= nil and mine ~= nil then
			local mx, my = T.coords(me)
			local best, far = nil, math.huge
			for _, b in T.S.bots do
				local h = b.handle
				if not b.isPlayer and not b.dead and b.team ~= mine.team and T.bot_role(b) ~= "police" and h ~= nil and T.valid(h) then
					local x, y = T.coords(h)
					if x ~= nil and mx ~= nil and T.dist2d(mx, my, x, y) < far then
						best, far = h, T.dist2d(mx, my, x, y)
					end
				end
			end
			if best ~= nil then
				local x, y, z = T.coords(best)
				T.set_ped_pos(me, x + 0.9, y, z)
				T.N("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", best, 45, string.rep("\0", 16), false, false)
				T.dbg("beside: an enemy put down next to you")
			end
		end
	elseif what == "to-down" then -- stand next to the enemy who is lying down
		local me, mine = T.player_ped(), T.me_bot()
		for _, b in T.S.bots do
			local h = b.handle
			if me ~= nil and mine ~= nil and b.down and not b.dead and not b.isPlayer and b.team ~= mine.team and h ~= nil and T.valid(h) then
				local x, y, z = T.coords(h)
				T.set_ped_pos(me, x + 0.6, y, z + 0.3)
				T.dbg("to-down: next to " .. b.team .. b.idx)
				break
			end
		end
	elseif what == "bombs" then -- how many sticky bombs the player has
		local me = T.player_ped()
		local ok, kind = T.N("WEAPON::GET_PED_AMMO_TYPE_FROM_WEAPON", "h,u32->u32", me, 0x25EAE03C)
		local ok2, n = T.N("WEAPON::GET_PED_AMMO_BY_TYPE", "h,u32->i32", me, if ok then kind else 0)
		T.dbg(string.format("BOMBS: %s", if ok2 then tostring(n) else "?"))
	elseif what == "checks" then -- every file's own checks: no world, no save touched
		local good, bad = 0, 0
		for name, M in { build = I.build, mark = I.mark, loadout = I.loadout, spawns = I.spawns, tour = I.tour, flat = { test = I.x.flat_test }, prep = I.x.prep, round = I.round, settings = I.set, me = I.me, down = I.x.down, gear = I.gear, keys = I.keys } :: { [string]: any } do
			local ok, list = pcall(M.test)
			if not ok or type(list) ~= "table" then
				bad += 1
				T.dbg("CHECK FAIL " .. name .. ": " .. tostring(list))
				continue
			end
			for _, r in list do
				local fine, text = if r.ok ~= nil then r.ok else r[1], r.text or r[2]
				if fine then
					good += 1
				else
					bad += 1
					T.dbg("CHECK FAIL " .. name .. ": " .. tostring(text))
				end
			end
		end
		T.dbg(string.format("CHECKS DONE: %d ok, %d failed", good, bad))
	elseif string.sub(what, 1, 4) == "set " then -- "set practice 1", "set barricades false"
		local key, v = string.match(what, "^set (%S+) (%S+)$")
		if key ~= nil then
			I.set.set(key, if v == "true" then true elseif v == "false" then false else tonumber(v))
			T.dbg(string.format("setting %s = %s", key, tostring(I.set.get(key))))
		end
	elseif string.sub(what, 1, 4) == "try " then -- thraxa_gear.luau, G.try
		I.gear.try_later(what)
	elseif what == "gear-test" then
		local n, bad = 0, 0
		for _, r in I.gear.test() do
			n += 1
			if not r[1] then
				bad += 1
				T.dbg("FAIL " .. r[2])
			end
		end
		T.dbg(string.format("GEAR TEST: %d checks, %d failed", n, bad))
	elseif what == "picker on" or what == "picker off" then -- the spawn selector in test matches too
		I.spawns.force = what == "picker on"
	elseif string.sub(what, 1, 5) == "spot " then -- "spot roadblock X Y Z H": a mark for this test only, never saved
		local role, x, y, z, h = string.match(what, "^spot (%a+) (%S+) (%S+) (%S+) (%S+)$")
		if role ~= nil and T.marks[role] ~= nil then
			table.insert(T.marks[role], { x = tonumber(x), y = tonumber(y), z = tonumber(z), h = tonumber(h), test = true })
		end
	elseif what == "spots off" then
		for _, list in T.marks do
			for i = #list, 1, -1 do
				if list[i].test then
					table.remove(list, i)
				end
			end
		end
	elseif what == "spots" then
		for _, role in { "roadblock", "spikes", "car" } do
			for i, p in I.spawns.list(role) :: { any } do
				T.dbg(string.format("SPOT %s %d at %.0f,%.0f", role, i, p.x, p.y))
			end
		end
		local b = T.me_bot()
		if b ~= nil and b.spawn ~= nil then
			T.dbg(string.format("SPOT yours %.1f,%.1f, loot spots %d, cars %d, heli %s", b.spawn.x, b.spawn.y, #T.S.lootSpots, #I.spawns.list("car"), tostring(T.S.heli ~= nil)))
		end
	elseif what == "body" then
		I.gear.body()
	elseif what == "gear-parts" then
		I.gear.look_parts()
	elseif what == "gear" then -- read what you carry
		I.gear.look()
	elseif what == "gear-on" or what == "gear-off" then -- the chosen guns for you too, in this session
		I.gear.player = what == "gear-on"
	elseif what == "view" then -- enemy markers on or off
		I.x.TEST_VIEW = not I.x.TEST_VIEW
		T.dbg("test view " .. tostring(I.x.TEST_VIEW))
	else
		return what
	end
	return nil
end
return L
