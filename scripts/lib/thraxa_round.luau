--!strict
-- The report after each round and match, records, the time of day and weather of a round, and the
-- camera on a teammate after you die. Lives in scripts\lib\.
-- It watches the match state itself (a new S.bots = new match, a new S.roundBanked = new round,
-- S.state "round_end" / "match_end"), so the main script only has to init, tick, draw and unload it.
-- Settings come from thraxa_settings.luau (T.Icons.set); without it the defaults below count.
local M = {}

local STORE = "thraxa_records"
local SCAN = 0.2 -- seconds between looks at the bots
local CARD_TIME = 12.0 -- the round card (the next round starts 6 s after the end)
local MATCH_CARD_TIME = 40.0
local WAIT_DEAD = 5.0 -- seconds after your death before the camera moves (the game puts you back first)
local HOURS = { 6, 12, 19, 23 } -- settings.time 2..5
local WEATHER = { "EXTRASUNNY", "CLEAR", "CLOUDS", "OVERCAST", "RAIN", "THUNDER", "FOGGY" } -- settings.weather 2..8
local KILL_WORTH = 10000 -- best player: a kill counts like this much money got out
local ROLE_NAME: { [string]: string } = { guard = "Guard", raider = "Raider", police = "Police" }

M.setup = "Motel" -- records are kept per setup name (T.setup_name() wins when it exists)
M.card = nil :: any -- { title, lines, untilT }

type Tally = { kills: number, moved: number }

local T: any = nil
local records: { [string]: any } = {}
local rosterRef: any, roundRef: any = nil, nil
local match: { [any]: Tally } = {} -- [bot] over the whole match
local cur: any = nil -- this round: { tally, kills, done, gone, hp, botHit, lastHit, aimed, shotT, fastest, bagsOut, ended }
local matchDone = false
local scanT, aimT = 0.0, 0.0
local clockSaved: { number }? = nil
local weatherSet = false
local spec = { cam = nil :: number?, target = nil :: any, frozen = nil :: string?, deadAt = nil :: number?, off = false, askT = 0.0, again = 0 }

local function setting(key: string, default: any): any
	local s: any = T.Icons.set
	if s == nil then
		return default
	end
	local v = s.get(key)
	if v == nil then
		return default
	end
	return v
end

local function setup_name(): string
	local f: any = T.setup_name
	if type(f) == "function" then
		local n = (f :: any)()
		if type(n) == "string" and n ~= "" then
			return n
		end
	end
	return M.setup
end

local function money(n: number): string
	local s = tostring(math.floor(n))
	s = string.reverse((string.gsub(string.reverse(s), "(%d%d%d)", "%1,")))
	return "$" .. (string.gsub(s, "^,", ""))
end

local function time_text(t: number): string
	return string.format("%d:%02d", math.floor(t / 60), math.floor(t % 60))
end

local function name_of(b: any): string
	if b.isPlayer then
		return "You"
	end
	return string.format("%s %s%d", ROLE_NAME[T.bot_role(b)] or "?", b.team, b.idx)
end

local function new_round()
	cur = {
		tally = {} :: { [any]: Tally },
		kills = { guard = 0, raider = 0, police = 0 },
		done = {} :: { [any]: boolean }, -- death counted
		gone = {} :: { [any]: boolean }, -- escape counted
		hp = {} :: { [string]: number },
		botHit = {} :: { [string]: any }, -- from M.hit: { by = attacker handle, t }
		lastHit = {} :: { [string]: any }, -- { by = bot, t }
		aimed = {} :: { [string]: number }, -- enemy you shot while aiming at them
		shotT = -100.0,
		fastest = nil :: number?,
		ended = false,
	}
end

local function tally(t: { [any]: Tally }, b: any): Tally
	local e = t[b]
	if e == nil then
		e = { kills = 0, moved = 0 }
		t[b] = e
	end
	return e
end

-- ---- who did it -------------------------------------------------------------------------------
-- The bot fights roll their own damage: thraxa_zones tells us through this (attacker, victim handles).
function M.hit(attacker: string, victim: string)
	if cur ~= nil then
		cur.botHit[victim] = { by = attacker, t = T.S.clock }
	end
end

local function bot_of(h: any): any
	if type(h) ~= "string" then
		return nil
	end
	for _, b in T.S.bots do
		if b.handle == h then
			return b
		end
	end
	return nil
end

local function me_and_ped(): (any, string?)
	return T.me_bot(), T.player_ped()
end

-- The bot that most likely hurt (dead = false) or killed `v`. Nil when nothing says who.
local function blame(v: any, h: string, dead: boolean): any
	local role = T.bot_role(v)
	local now = T.S.clock
	local function foe(a: any): any
		return if a ~= nil and a ~= v and T.bot_role(a) ~= role then a else nil
	end
	local rolled = cur.botHit[h]
	if rolled ~= nil and now - rolled.t <= 1.5 then
		local a = foe(bot_of(rolled.by))
		if a ~= nil then
			return a
		end
	end
	local me, ped = me_and_ped()
	local mine = if not v.isPlayer then foe(me) else nil
	if mine ~= nil and ped ~= nil and T.valid(h) then
		if T.ask("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY", "h,h,b,b->b", h, ped, true, true) then
			if T.S.firstHit then -- before that the main script still needs the record
				T.N("ENTITY::CLEAR_ENTITY_LAST_DAMAGE_ENTITY", "h->", h)
			end
			return mine
		end
		local at = cur.aimed[h]
		if at ~= nil and now - at <= 1.5 then
			return mine
		end
	end
	if v.isPlayer and T.valid(h) then -- bots fighting you use the game's own combat
		local x, y = T.coords(h)
		local best, bestD = nil, 80.0
		for _, o in T.S.bots do
			local oh = o.handle
			if foe(o) ~= nil and o.target == h and not o.dead and oh ~= nil and x ~= nil and T.valid(oh) then
				local ox, oy = T.coords(oh)
				if ox ~= nil and T.dist2d(x, y, ox, oy) < bestD then
					best, bestD = o, T.dist2d(x, y, ox, oy)
				end
			end
		end
		if dead then
			local ok, src = T.N("PED::GET_PED_SOURCE_OF_DEATH", "h->h", h)
			local a = if ok then foe(bot_of(src)) else nil
			if a ~= nil then
				return a
			end
		end
		return best
	end
	if not dead then
		return nil
	end
	if T.valid(h) then
		local ok, src = T.N("PED::GET_PED_SOURCE_OF_DEATH", "h->h", h)
		if ok and type(src) == "string" then
			local a = if src == ped then mine else foe(bot_of(src))
			if a ~= nil then
				return a
			end
		end
	end
	-- bled out after a knock-down: whoever hit last
	local last = cur.lastHit[h]
	if last ~= nil and now - last.t <= 60.0 then
		return last.by
	end
	if rolled ~= nil and now - rolled.t <= 60.0 then
		return foe(bot_of(rolled.by))
	end
	return nil
end

local function scan()
	local S = T.S
	for _, b in S.bots do
		local h = b.handle
		if h == nil or cur.done[b] then
			continue
		end
		if b.dead then
			cur.done[b] = true
			local a = blame(b, h, true)
			if a ~= nil then
				tally(cur.tally, a).kills += 1
				tally(match, a).kills += 1
				cur.kills[T.bot_role(a)] += 1
				T.dbg(string.format("report: %s killed %s", name_of(a), name_of(b)))
			else
				T.dbg(string.format("report: nobody credited for %s", name_of(b)))
			end
		elseif b.escaped then
			if not cur.gone[b] then
				cur.gone[b] = true
				if T.bot_role(b) == "raider" and b.bag > 0 then
					tally(cur.tally, b).moved += b.bag
					tally(match, b).moved += b.bag
					cur.fastest = cur.fastest or S.t_round
				end
			end
		elseif T.valid(h) then
			local ok, hp = T.N("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
			if ok and type(hp) == "number" then
				local was = cur.hp[h]
				if was ~= nil and hp < was then
					local a = blame(b, h, false)
					if a ~= nil then
						cur.lastHit[h] = { by = a, t = S.clock }
					end
				end
				cur.hp[h] = hp
			end
		end
	end
end

local function watch_player() -- every frame: one ped only
	local me, ped = me_and_ped()
	if me == nil or ped == nil or me.dead or not T.ask("PED::IS_PED_SHOOTING", "h->b", ped) then
		return
	end
	local now = T.S.clock
	cur.shotT = now
	if now - aimT < 0.2 then
		return
	end
	aimT = now
	local role = T.bot_role(me)
	for _, o in T.S.bots do
		local h = o.handle
		if h ~= nil and not o.isPlayer and not o.dead and T.bot_role(o) ~= role and T.valid(h) then
			if T.ask("PLAYER::IS_PLAYER_FREE_AIMING_AT_ENTITY", "i32,h->b", 0, h) then
				cur.aimed[h] = now
			end
		end
	end
end

-- ---- the report and the records ---------------------------------------------------------------
function M.winner_of(raid: number, guard: number, police: number): string
	if raid > guard and raid > police then
		return "raider"
	elseif guard > raid and guard > police then
		return "guard"
	elseif police > raid and police > guard then
		return "police"
	end
	return "draw"
end

function M.why(reason: string, raid: number, police: number): string
	local text = if reason == "raiders wiped"
		then "Every raider was stopped"
		elseif reason == "raiders out" then (if raid > 0 then "The guards fell and raiders got away with goods" else "The guards fell, but no raider got out")
		elseif reason == "timeout" then "Time ran out"
		elseif reason == "forced" then "The round was ended by hand"
		else "The round is over"
	if police > 0 then
		text ..= if T ~= nil then string.format("; police confiscated %.0f%% of what was left", T.CFG.CONFISCATE_PCT * 100) else "; police confiscated part of what was left"
	end
	return text
end

local function record_of(name: string): any
	local r = records[name]
	if type(r) ~= "table" then
		r = { bestTake = 0, fastest = 0, wins = { raider = 0, guard = 0, police = 0 }, matches = { A = 0, B = 0, P = 0 } }
		records[name] = r
	end
	return r
end

-- Adds a round to a setup's record; true for each thing that is new.
function M.add_round(r: any, raid: number, fastest: number?, winner: string): (boolean, boolean)
	local best, quick = false, false
	if raid > r.bestTake then
		r.bestTake, best = raid, true
	end
	if fastest ~= nil and raid > 0 and (r.fastest <= 0 or fastest < r.fastest) then
		r.fastest, quick = math.max(math.floor(fastest), 1), true
	end
	if r.wins[winner] ~= nil then
		r.wins[winner] += 1
	end
	return best, quick
end

local function counts(): boolean -- practice and test rounds leave the records alone
	return setting("practice", 0) == 0 and not T.S.lootTest and not T.Icons.x.forced and T.Icons.tour.cur == nil
end

local function save()
	pcall(vise.storage.set, STORE, records)
end

local function best_of(t: { [any]: Tally }): string
	local who: any, score = nil, 0
	local e: Tally = { kills = 0, moved = 0 }
	for _, b in T.S.bots do -- in roster order: a tie goes to the first
		local x = t[b]
		if x ~= nil and x.kills * KILL_WORTH + x.moved > score then
			who, score, e = b, x.kills * KILL_WORTH + x.moved, x
		end
	end
	if who == nil then
		return "nobody stood out"
	end
	return string.format("%s: %d kill(s), %s got out", name_of(who), e.kills, money(e.moved))
end

local function your_line(t: { [any]: Tally }): string
	local me = T.me_bot()
	local e = if me ~= nil then t[me] else nil
	return string.format("You: %d kill(s), %s got out", if e then e.kills else 0, money(if e then e.moved else 0))
end

local function finish_round()
	local S = T.S
	scan() -- the last death or escape ended the round in this very frame
	cur.ended = true
	local reason = string.match(S.roundTag, "OVER %((.-)%)") or "?"
	local raid = S.roundBanked[S.raiderTeam] or 0
	local police = S.roundBanked.P or 0
	local guard = S.pot - police
	local winner = M.winner_of(raid, guard, police)
	local out = 0
	for _, b in S.bots do
		if cur.gone[b] then
			out += b.bags
		end
	end
	local cops = T.Icons.set.police()
	local lines = {
		M.why(reason, raid, police),
		string.format(if cops then "Raiders took %s | guards kept %s | police seized %s" else "Raiders took %s | guards kept %s", money(raid), money(guard), money(police)),
		string.format(if cops then "Kills: raiders %d | guards %d | police %d" else "Kills: raiders %d | guards %d", cur.kills.raider, cur.kills.guard, cur.kills.police),
		string.format("Bags filled %d | bags got out %d", S.bagsOut, out),
		"Best: " .. best_of(cur.tally),
		your_line(cur.tally),
	}
	local name = setup_name()
	if counts() and reason ~= "forced" then
		local r = record_of(name)
		local best, quick = M.add_round(r, raid, cur.fastest, winner)
		save()
		table.insert(lines, string.format("%s records: best take %s%s | fastest escape %s%s", name, money(r.bestTake), if best then " NEW" else "",
			if r.fastest > 0 then time_text(r.fastest) else "-", if quick then " NEW" else ""))
		table.insert(lines, string.format("Rounds won here: raiders %d | guards %d | police %d", r.wins.raider, r.wins.guard, r.wins.police))
	else
		table.insert(lines, "Practice or ended by hand: not put in the records")
	end
	local head = if winner == "draw" then "DRAW" elseif winner == "police" then "POLICE WIN THE ROUND" else string.upper(winner) .. "S WIN THE ROUND"
	M.card = { title = string.format("ROUND %d/%d - %s", S.round, T.CFG.ROUNDS, head), lines = lines, untilT = S.clock + CARD_TIME }
	T.dbg(string.format("report: %s (%s), raiders %d guards %d police %d", M.card.title, reason, raid, guard, police))
end

local function finish_match()
	local S = T.S
	matchDone = true
	local lines = {
		string.format(if T.Icons.set.police() then "Team A %s | Team B %s | Police %s" else "Team A %s | Team B %s", money(S.banked.A), money(S.banked.B), money(S.banked.P)),
		"Best of the match: " .. best_of(match),
		your_line(match),
	}
	if counts() then
		local name = setup_name()
		local r = record_of(name)
		local key = if S.winner == "TEAM A WINS" then "A" elseif S.winner == "TEAM B WINS" then "B" elseif S.winner == "POLICE WIN" then "P" else nil
		if key ~= nil then
			r.matches[key] += 1
			save()
		end
		table.insert(lines, string.format("%s matches won: A %d | B %d | Police %d", name, r.matches.A, r.matches.B, r.matches.P))
	end
	table.insert(lines, T.Icons.keys.name("start") .. " = new match")
	M.card = { title = "MATCH OVER - " .. S.winner, lines = lines, untilT = S.clock + MATCH_CARD_TIME }
end

-- ---- time of day and weather ------------------------------------------------------------------
local function clock_part(name: string): number
	local ok, v = T.N(name, "->i32")
	return if ok and type(v) == "number" then v else 0
end

local function sky_back()
	local c = clockSaved
	if c ~= nil then
		T.N("CLOCK::PAUSE_CLOCK", "b->", false)
		T.N("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", c[1], c[2], c[3], false)
		clockSaved = nil
	end
	if weatherSet then
		T.N("MISC::CLEAR_OVERRIDE_WEATHER", "->")
		T.N("MISC::CLEAR_WEATHER_TYPE_PERSIST", "->")
		T.N("MISC::_SET_WEATHER_TYPE_FROZEN", "b->", false)
		weatherSet = false
	end
end

local function sky_pick()
	local time, weather = setting("time", 0), setting("weather", 0)
	local hour = HOURS[if time == 1 then math.random(#HOURS) else time - 1]
	if hour ~= nil then
		if clockSaved == nil then
			clockSaved = { clock_part("CLOCK::GET_CLOCK_HOURS"), clock_part("CLOCK::GET_CLOCK_MINUTES"), clock_part("CLOCK::GET_CLOCK_SECONDS") }
		end
		T.N("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", hour, 0, 0, false)
		T.N("CLOCK::PAUSE_CLOCK", "b->", true) -- a night round stays night
	end
	local key = WEATHER[if weather == 1 then math.random(#WEATHER) else weather - 1]
	if key ~= nil then
		weatherSet = true
		T.N("MISC::SET_WEATHER_TYPE", "u32,b,b,b,f32,b,b->", vise.joaat(key), true, true, false, 0.0, false, false)
	end
	if hour ~= nil or key ~= nil then
		T.dbg(string.format("round sky: hour %s, weather %s", tostring(hour), tostring(key)))
	end
end

-- ---- the camera on a teammate -----------------------------------------------------------------
local function unfreeze()
	if spec.frozen ~= nil then
		T.N("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", spec.frozen, false)
		spec.frozen = nil
	end
end

-- Gives the game's camera back. Safe to call at any time.
local function watch_stop()
	local cam = spec.cam
	if cam ~= nil then
		T.N("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
		if T.ask("CAMERA::DOES_CAM_EXIST", "i32->b", cam) then
			T.N("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, false)
			T.N("CAMERA::DESTROY_CAM", "i32,b->", cam, false)
		end
		T.N("STREAMING::CLEAR_FOCUS", "->")
		spec.cam, spec.target = nil, nil
	end
	unfreeze()
end

local function mates(me: any): { any }
	local up, down = {}, {}
	for _, b in T.S.bots do
		local h = b.handle
		if b ~= me and b.team == me.team and not b.dead and not b.escaped and h ~= nil and T.valid(h) then
			table.insert(if b.down then down else up, b)
		end
	end
	table.move(down, 1, #down, #up + 1, up)
	return up
end

local function eye(h: string): (number?, number, number)
	local x, y, z = T.coords(h)
	local ok, hd = T.N("ENTITY::GET_ENTITY_HEADING", "h->f32", h) -- radians
	if x == nil or not ok or type(hd) ~= "number" then
		return nil, 0.0, 0.0
	end
	local dx, dy, dz = math.sin(hd) * 2.8, -math.cos(hd) * 2.8, 0.5 -- behind and above, but on this side of any wall
	local part = 1.0
	local prep: any = T.Icons.x.prep
	if prep ~= nil and prep.probe ~= nil then
		local fromX, fromY, fromZ = x + dx * 0.16, y + dy * 0.16, z + 0.6
		local ask_ray: any = prep.probe
		local fine, hx, hy, hz = ask_ray(fromX, fromY, fromZ, x + dx, y + dy, z + 0.6 + dz)
		if fine and hx ~= nil then
			local d = math.sqrt((hx - x) ^ 2 + (hy - y) ^ 2 + (hz - z - 0.6) ^ 2)
			part = math.clamp((d - 0.25) / 2.85, 0.16, 1.0)
		end
	end
	return x + dx * part, y + dy * part, z + 0.6 + dz * part
end

local function watch_tick()
	local S = T.S
	local me, ped = me_and_ped()
	if me == nil or not me.dead or S.state ~= "active" or not setting("spectate", true) then
		watch_stop()
		spec.deadAt, spec.off = nil, false
		return
	end
	spec.deadAt = spec.deadAt or S.clock
	if spec.frozen ~= nil and spec.frozen ~= ped then -- you were respawned: the new body is the one to hold
		unfreeze()
	end
	if ped == nil or S.clock - (spec.deadAt :: number) < WAIT_DEAD or T.ask("ENTITY::IS_ENTITY_DEAD", "h->b", ped) then
		watch_stop()
		return
	end
	local list = mates(me)
	local at = table.find(list, spec.target)
	local pressed = T.Icons.keys.tap("side") -- it has no other job during a match
	if pressed and spec.off then
		spec.off = false
	elseif pressed and at ~= nil then
		if at == #list then
			spec.off = true -- after the last one: your own view
		else
			spec.target, at = list[at + 1], at + 1
			if spec.cam ~= nil then
				T.N("STREAMING::SET_FOCUS_ENTITY", "h->", spec.target.handle)
			end
		end
	end
	if spec.off or #list == 0 then
		watch_stop()
		return
	end
	if at == nil then
		spec.target = list[1]
		if spec.cam ~= nil then
			T.N("STREAMING::SET_FOCUS_ENTITY", "h->", spec.target.handle)
		end
	end
	local h = spec.target.handle
	local cx, cy, cz = eye(h)
	local x, y, z = T.coords(h)
	if cx == nil or x == nil then
		return
	end
	if spec.cam == nil then
		local ok, cam = T.N("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", vise.joaat("DEFAULT_SCRIPTED_CAMERA"), cx, cy, cz, 0.0, 0.0, 0.0, 55.0, true, 2)
		if not ok or type(cam) ~= "number" or cam == 0 or cam == -1 then
			T.dbg("watch: no camera (" .. tostring(cam) .. ")")
			spec.off = true
			return
		end
		spec.cam = cam
		spec.frozen = ped
		T.N("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true) -- you would walk blind otherwise
		T.N("CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
		T.N("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
		T.N("STREAMING::SET_FOCUS_ENTITY", "h->", h)
		T.dbg("watching " .. name_of(spec.target))
	elseif spec.frozen == nil then
		spec.frozen = ped
		T.N("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
	end
	if S.clock - spec.askT >= 0.5 or S.clock < spec.askT then -- the hospital scene takes the picture: back to ours
		spec.askT = S.clock
		if not T.ask("CAMERA::IS_CAM_RENDERING", "i32->b", spec.cam) then
			spec.again += 1
			T.N("CAMERA::SET_CAM_ACTIVE", "i32,b->", spec.cam, true)
			T.N("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
			T.N("STREAMING::SET_FOCUS_ENTITY", "h->", h)
			T.dbg("watch: picture taken back, " .. spec.again)
		end
	end
	T.N("CAMERA::SET_CAM_COORD", "i32,v3,b->", spec.cam, cx, cy, cz, false)
	T.N("CAMERA::POINT_CAM_AT_COORD", "i32,v3->", spec.cam, x, y, z + 0.5)
end

-- ---- hooks ------------------------------------------------------------------------------------
local function idle()
	watch_stop()
	sky_back()
	spec.deadAt, spec.off = nil, false
	M.card = nil
	cur, match, rosterRef, roundRef = nil, {}, nil, nil
end

function M.tick(dt: number)
	if T == nil then
		return
	end
	local S = T.S
	if not S.active then
		if rosterRef ~= nil or spec.cam ~= nil or clockSaved ~= nil or weatherSet or M.card ~= nil then
			idle()
		end
		return
	end
	if S.bots ~= rosterRef then -- a new match
		rosterRef, roundRef, match, matchDone, M.card = S.bots, nil, {}, false, nil
		cur = nil
		watch_stop()
		sky_back()
	end
	if S.roundBanked ~= roundRef and S.state == "spawning" then -- a new round
		roundRef = S.roundBanked
		new_round()
		sky_pick()
	end
	if cur == nil then
		return
	end
	if not cur.ended then
		if S.state == "active" then
			watch_player()
			scanT += dt
			if scanT >= SCAN then
				scanT = 0.0
				scan()
			end
		elseif S.state == "round_end" or S.state == "match_end" then
			finish_round()
		end
	end
	if S.state == "match_end" and not matchDone then
		finish_match()
		sky_back()
	end
	watch_tick()
end

function M.draw() -- from the screen callback only
	if T == nil or not T.S.active then
		return
	end
	local ui: any = vise.ui
	local card = if M.card ~= nil and T.S.clock < M.card.untilT and T.S.hudOn then M.card else nil
	if card == nil and spec.cam == nil then
		return
	end
	local ok, w: any, h: any = pcall(ui.viewport_size)
	if not ok or type(w) ~= "number" or type(h) ~= "number" or h < 100 then
		w, h = 1920, 1080
	end
	local k = h / 1080
	if card ~= nil then
		local bw, bh = 640 * k, (60 + #card.lines * 26) * k
		local x, y = w / 2 - bw / 2, h * 0.42
		ui.draw_rect(x, y, bw, bh, 0.03, 0.04, 0.05, 0.92, 10 * k)
		ui.draw_rect(x + 16 * k, y + 40 * k, bw - 32 * k, 2 * k, 1.0, 0.8, 0.1, 1, 1)
		ui.draw_text(x + 18 * k, y + 14 * k, card.title, 1, 0.8, 0.16, 1)
		for i, line in card.lines do
			ui.draw_text(x + 18 * k, y + (50 + (i - 1) * 26) * k, line, 255, 255, 255, 255)
		end
	end
	if spec.cam ~= nil and spec.target ~= nil then
		local x, y = w / 2 - 170 * k, h * 0.88
		ui.draw_rect(x, y, 340 * k, 34 * k, 0.03, 0.04, 0.05, 0.85, 6 * k)
		ui.draw_text(x + 14 * k, y + 9 * k, "WATCHING " .. name_of(spec.target) .. "   (" .. T.Icons.keys.name("side") .. ": next)", 255, 255, 255, 255)
	end
end

function M.init(t: any)
	T = t
	local ok, kept = pcall(vise.storage.get, STORE)
	if ok and type(kept) == "table" then
		for name, r in kept :: any do
			if type(name) == "string" and type(r) == "table" and type(r.bestTake) == "number" and type(r.fastest) == "number" and type(r.wins) == "table" and type(r.matches) == "table" then
				records[name] = r
			end
		end
	end
end

function M.records(name: string?): any
	return records[name or setup_name()]
end

function M.unload()
	if T ~= nil then
		idle()
	end
end

function M.test(): { { ok: boolean, text: string } }
	local out = {}
	local function eq(got: any, want: any, text: string)
		table.insert(out, { ok = got == want, text = string.format("%s (got %s, want %s)", text, tostring(got), tostring(want)) })
	end
	eq(M.winner_of(40000, 60000, 0), "guard", "the most money wins the round")
	eq(M.winner_of(50000, 50000, 0), "draw", "equal money is a draw")
	local r = { bestTake = 0, fastest = 0, wins = { raider = 0, guard = 0, police = 0 } }
	local best, quick = M.add_round(r, 20000, 95.4, "raider")
	eq(best and quick, true, "a first take is a record")
	best, quick = M.add_round(r, 10000, 200.0, "guard")
	eq(best or quick, false, "a worse round is not")
	eq(r.fastest, 95, "the fastest escape stays")
	eq(money(1234567), "$1,234,567", "money text")
	return out
end

return M
