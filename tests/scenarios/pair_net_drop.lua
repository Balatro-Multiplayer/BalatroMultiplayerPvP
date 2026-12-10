-- One player's network goes down mid-match while their game keeps running: they
-- go on playing offline, then the network comes back (or they quit). Run with
-- scripts/run_net_drop_pair.sh, which puts a relay (scripts/net_relay.py) between
-- the victim's game and the server; this scenario cuts and restores it through
-- the run dir's value.net_mode file.
--
--   BMP_DROP_AT     blind_lose | pvp_lose | shop | timer             (default pvp_lose)
--   BMP_DROP_ROLE   host | guest                                     (default guest)
--   BMP_DROP_AFTER  restore | quit                                   (default restore)
--   BMP_DROP_HOLD   seconds offline after the offline play           (default 5)
--   BMP_RELAY_PORT  the relay's port; set by the script for the victim only
--
-- blind_lose  network cut at the first blind select; the victim plays Small with
--             one-card hands and fails it (a life, death_on_round_loss) offline.
-- pvp_lose    cut as the PvP blind starts; the victim plays all its hands offline.
-- shop        cut in the shop after the first PvP; offline the victim leaves the
--             shop, skips Small and Big and readies for the next PvP.
-- timer       the survivor starts the Ante timer on the victim; the network is cut
--             and the timer runs out on the victim's side offline.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()
local D = assert(SMODS.load_file("tests/scenarios/lib/drive.lua", "MultiplayerPvP"))()
local Probe = assert(SMODS.load_file("tests/scenarios/lib/crash_probe.lua", "MultiplayerPvP"))()

local drop_at = os.getenv("BMP_DROP_AT") or "pvp_lose"
local victim = os.getenv("BMP_DROP_ROLE") or "guest"
local after = os.getenv("BMP_DROP_AFTER") or "restore"
local hold = tonumber(os.getenv("BMP_DROP_HOLD") or "5") or 5
local relay_port = tonumber(os.getenv("BMP_RELAY_PORT") or "")
local is_victim = P.role == victim
assert(
	drop_at == "blind_lose" or drop_at == "pvp_lose" or drop_at == "shop" or drop_at == "timer",
	"unknown BMP_DROP_AT " .. tostring(drop_at)
)
assert(after == "restore" or after == "quit", "unknown BMP_DROP_AFTER " .. tostring(after))
assert(not is_victim or relay_port, "the victim needs BMP_RELAY_PORT (run_net_drop_pair.sh)")

Probe.install()
P.note(("net drop scenario drop_at=%s victim=%s after=%s"):format(drop_at, victim, after))

local function lobby()
	return MPAPI.get_current_lobby()
end

local function starting()
	return PVP.LOBBY.config.starting_lives
end

local function lives_text()
	return ("mine=%s enemy=%s"):format(tostring(PVP.GAME.lives), tostring(PVP.GAME.enemy and PVP.GAME.enemy.lives))
end

local function step(fn)
	return { run = fn }
end

local function idle(seconds)
	local started
	return {
		until_ = function()
			started = started or love.timer.getTime()
			return love.timer.getTime() - started >= seconds
		end,
		timeout = seconds + 10,
	}
end

-- Only the victim's game goes through the relay: point it there before logging in.
local function use_relay()
	if not is_victim then return {} end
	return step(function()
		MPAPI.dev.set_server_defaults({ port = relay_port })
		MPAPI.reconnect()
		P.note("victim goes through the relay on :" .. relay_port)
	end)
end

local function cut()
	return {
		step(function()
			Probe.mark("net_cut")
			P.note("network cut; " .. lives_text())
			P.put("net_mode", "cut")
			P.put("cut_at", os.time())
		end),
		{
			until_ = function()
				return Probe.socket_up == false
			end,
			timeout = 30,
			run = function(S)
				S.check(true, P.role .. " game noticed its socket dropped")
				P.screenshot("offline_start")
			end,
		},
	}
end

-- The offline play is over: record what this side believes, then restore or quit.
local function offline_done()
	return step(function()
		Probe.mark("offline_play_done")
		P.note(("offline play done: state=%s lives %s timer=%s"):format(
			tostring(G.STATE), lives_text(), tostring(PVP.GAME.timer)
		))
		P.put("victim_offline_lives", tostring(PVP.GAME.lives))
		P.screenshot("offline_done")
	end)
end

local function restore_or_quit()
	if after == "quit" then
		return {
			step(function()
				Probe.mark("quit_while_offline")
				P.put("quit_now", 1)
			end),
			{ until_ = function() return false end, timeout = 60 },
		}
	end
	return {
		idle(hold),
		step(function()
			Probe.mark("net_restore")
			P.note("network restored")
			P.put("net_mode", "open")
		end),
		{
			until_ = function()
				return Probe.socket_up == true
			end,
			timeout = 150,
			run = function(S)
				S.check(true, P.role .. " game rejoined its lobby after the network came back")
				Probe.mark("victim_rejoined")
			end,
		},
		idle(8), -- Let the rejoin snapshot and any resends land.
		step(function()
			P.screenshot("back_online")
			P.note("back online: " .. lives_text())
			P.put("victim_back", 1)
		end),
	}
end

-- What the victim does offline, by drop point. Each starts where live play left it.
local function victim_offline_steps()
	if drop_at == "blind_lose" then
		return P.steps(cut(), D.drive_pvp_blind(P, {
			play_small = true,
			label = "fail Small offline",
			stop = function(s)
				return s.small_played and G.STATE == G.STATES.ROUND_EVAL and not D.any_lock()
			end,
			timeout = 180,
		}), offline_done())
	elseif drop_at == "pvp_lose" then
		local out_since
		return P.steps(cut(), D.drive_pvp_blind(P, {
			label = "play the PvP offline",
			stop = function()
				-- Offline, nobody tells this side the PvP is over: stop once its hands
				-- are spent and nothing has moved for a few seconds.
				-- (Its last hand leaves it in HAND_PLAYED, waiting for a verdict.)
				local spent = G.GAME.current_round.hands_left == 0
					and D.in_any({ "SELECTING_HAND", "HAND_PLAYED", "DRAW_TO_HAND" })
				if spent then
					out_since = out_since or love.timer.getTime()
					return love.timer.getTime() - out_since > 5
				end
				out_since = nil
				return false
			end,
			timeout = 240,
		}), offline_done())
	elseif drop_at == "shop" then
		return P.steps(cut(), D.drive_pvp_blind(P, {
			label = "leave shop, skip and ready offline",
			stop = function(s)
				return G.STATE == G.STATES.BLIND_SELECT and (s.readied or PVP.GAME.ready_blind)
			end,
			timeout = 180,
		}), idle(2), offline_done())
	else -- timer
		-- On a run-out the game takes it locally and restarts the timer, so watch
		-- for the timer reaching 0 (or jumping back up) once, then a few seconds.
		local zero_since, last_timer
		return P.steps(cut(), {
			until_ = function()
				local now_timer = PVP.GAME.timer or 0
				if not zero_since and (now_timer <= 0 or (last_timer and now_timer > last_timer + 1) or not PVP.GAME.nemesis_timer_started) then
					zero_since = love.timer.getTime()
					P.note(("timer ran out offline (timer %s, was %s)"):format(tostring(now_timer), tostring(last_timer)))
				end
				last_timer = now_timer
				return zero_since ~= nil and love.timer.getTime() - zero_since > 3
			end,
			timeout = 120,
			run = function(S)
				S.check(true, ("%s timer ran out offline (timer %s)"):format(P.role, tostring(PVP.GAME.timer)))
			end,
		}, offline_done())
	end
end

-- Victim, online: play until the drop point.
local function victim_to_drop_point()
	if drop_at == "blind_lose" then
		return {}
	elseif drop_at == "pvp_lose" then
		return D.drive_pvp_blind(P, {
			label = "reach the PvP",
			stop = function()
				return G.STATE == G.STATES.SELECTING_HAND and G.GAME.blind and G.GAME.blind.boss and not D.any_lock()
			end,
		})
	elseif drop_at == "shop" then
		return P.steps(D.drive_pvp_blind(P, { label = "PvP 1 online" }), {
			until_ = function()
				if G.STATE == G.STATES.ROUND_EVAL and not D.any_lock() then
					for _, box in ipairs(G.I.UIBOX) do
						local button = box.get_UIE_by_ID and box:get_UIE_by_ID("cash_out_button")
						if button and button.config.button then
							button:click()
							break
						end
					end
				end
				return G.STATE == G.STATES.SHOP and P.shop_settled()
			end,
			timeout = 90,
		})
	else -- timer: stay at blind select until the timer runs against us
		return {
			until_ = function()
				return PVP.GAME.nemesis_timer_started and (PVP.GAME.timer or 0) > 0
			end,
			timeout = 180,
			run = function(S)
				S.check(true, ("%s is being timed (%.1f s left)"):format(P.role, PVP.GAME.timer))
			end,
		}
	end
end

-- Survivor: watch the victim come and go.
local saw = { disconnected = false, reconnected = false, left = false, ended = false }
local function survivor_watch()
	return {
		until_ = function()
			return P.get("id_" .. victim) ~= nil
		end,
		timeout = 30,
		run = function()
			local victim_id = P.get("id_" .. victim)
			local l = lobby()
			l:on(MPAPI.LobbyEvent.PLAYER_DISCONNECTED, function(id)
				if id == victim_id then saw.disconnected = love.timer.getTime() end
			end)
			l:on(MPAPI.LobbyEvent.PLAYER_RECONNECTED, function(id)
				if id == victim_id then saw.reconnected = love.timer.getTime() end
			end)
			l:on(MPAPI.LobbyEvent.PLAYER_LEFT, function(id)
				if id == victim_id then saw.left = love.timer.getTime() end
			end)
			if MPAPI.LobbyEvent.GAME_ENDED then
				l:on(MPAPI.LobbyEvent.GAME_ENDED, function()
					saw.ended = love.timer.getTime()
				end)
			end
		end,
	}
end

-- Survivor: play until it waits on the victim (ready for the PvP, or the PvP played).
local function survivor_until_waiting()
	if drop_at == "shop" then
		return P.steps(D.drive_pvp_blind(P, { label = "PvP 1 online" }), D.drive_pvp_blind(P, {
			label = "ready for PvP 2",
			stop = function(s)
				return G.STATE == G.STATES.BLIND_SELECT and (s.readied or PVP.GAME.ready_blind) and G.GAME.round_resets.ante == 2
			end,
		}))
	elseif drop_at == "pvp_lose" then
		-- Plays the PvP; offline the victim's hands never arrive, so it may not resolve.
		local out_since
		return D.drive_pvp_blind(P, {
			label = "play the PvP",
			stop = function()
				if saw.left or saw.ended then return true end
				local spent = G.GAME.current_round.hands_left == 0
					and D.in_any({ "SELECTING_HAND", "HAND_PLAYED", "DRAW_TO_HAND" })
				if spent then
					out_since = out_since or love.timer.getTime()
					return love.timer.getTime() - out_since > 3
				end
				out_since = nil
				return false
			end,
		})
	end
	local steps = {
		D.drive_pvp_blind(P, {
			label = "ready for the PvP",
			stop = function(s)
				return G.STATE == G.STATES.BLIND_SELECT and (s.readied or PVP.GAME.ready_blind)
			end,
		}),
	}
	if drop_at == "timer" then
		steps[#steps + 1] = {
			until_ = function()
				if PVP.GAME.timer_started then return true end
				if PVP.UI.cam_timer_opponent() then G.FUNCS.mp_timer_button() end
				return false
			end,
			timeout = 30,
			run = function(S)
				Probe.mark("timer_pressed")
				S.check(true, P.role .. " started the Ante timer on the " .. victim)
			end,
		}
	end
	return P.steps((table.unpack or unpack)(steps))
end

-- Survivor, quit ending: the victim's game is gone for good. The server holds its
-- seat for its grace period (120 s locally), then the survivor should get the win.
local function survivor_after_quit()
	local quit_seen
	return {
		{
			until_ = function()
				return P.get("quit_now") ~= nil
			end,
			timeout = 400,
			run = function()
				quit_seen = love.timer.getTime()
				Probe.mark("survivor_saw_quit")
				P.note("victim quit while offline; " .. lives_text() .. " state " .. tostring(G.STATE))
			end,
		},
		{
			until_ = function()
				P.note_state()
				return saw.left or saw.ended or G.STATE == G.STATES.GAME_OVER
			end,
			timeout = 200,
			run = function(S)
				S.check(true, ("%s match moved on %.0fs after the quit (left=%s ended=%s state=%s)"):format(
					P.role, love.timer.getTime() - quit_seen, tostring(saw.left ~= false), tostring(saw.ended ~= false),
					tostring(G.STATE)
				))
				Probe.mark("survivor_released")
			end,
		},
		idle(5),
		step(function(S)
			P.screenshot("after_quit")
			local overlay = Probe.overlay_buttons()
			P.note("after quit: overlay " .. table.concat(overlay, ",") .. " " .. lives_text())
		end),
	}
end

-- Restore ending, both sides: the outcome the offline play should have had.
local function expected_checks()
	return {
		until_ = function()
			return P.get("victim_back") ~= nil
		end,
		timeout = 400,
		run = function(S)
			P.note(("after the victim's return: %s ready=%s state=%s"):format(
				lives_text(), tostring(PVP.GAME.ready_blind), tostring(G.STATE)
			))
			local victim_lives = is_victim and PVP.GAME.lives or (PVP.GAME.enemy and PVP.GAME.enemy.lives)
			if drop_at == "blind_lose" then
				S.check(victim_lives == starting() - 1, ("%s sees the %s lost a life for the Small blind it failed offline (%s of %s)"):format(
					P.role, victim, tostring(victim_lives), tostring(starting())
				))
			elseif drop_at == "timer" then
				S.check(victim_lives == starting() - 1, ("%s sees the %s lost a life to the timer that ran out offline (%s of %s)"):format(
					P.role, victim, tostring(victim_lives), tostring(starting())
				))
			end
			if not is_victim then
				S.check(saw.disconnected, P.role .. " saw the " .. victim .. " disconnect")
				S.check(saw.reconnected, P.role .. " saw the " .. victim .. " reconnect")
			end
		end,
	}
end

-- Restore ending: both play on through the next PvP; the match must not stall.
local function play_on()
	local steps = {}
	if drop_at == "pvp_lose" then
		-- The PvP that was played offline has to resolve now.
		steps[#steps + 1] = D.drive_pvp_blind(P, { label = "offline PvP resolves", timeout = 120 })
	else
		steps[#steps + 1] = D.drive_pvp_blind(P, { label = "next PvP", timeout = 300 })
	end
	steps[#steps + 1] = P.sync("pvp_done", 300)
	steps[#steps + 1] = P.snapshot("after_pvp")
	steps[#steps + 1] = step(function()
		Probe.mark("after_pvp")
		P.screenshot("after_pvp")
		P.note("after the PvP: " .. lives_text())
	end)
	steps[#steps + 1] = idle(1)
	steps[#steps + 1] = D.drive_pvp_blind(P, { label = "one more PvP", timeout = 300 })
	steps[#steps + 1] = P.sync("pvp_next_done", 300)
	steps[#steps + 1] = P.snapshot("after_next_pvp")
	steps[#steps + 1] = step(function()
		P.note("after one more PvP: " .. lives_text())
	end)
	return P.steps((table.unpack or unpack)(steps))
end

local role_part
if is_victim then
	role_part = P.steps(victim_to_drop_point(), victim_offline_steps(), restore_or_quit())
else
	role_part = P.steps(survivor_watch(), survivor_until_waiting(), after == "quit" and survivor_after_quit() or {})
end

return P.steps(
	use_relay(),
	P.connect(),
	P.lobby(PVP.GamemodeKey.PVP_NEMESIS, function(config)
		config.pvp_start_round = 1
		if drop_at == "timer" then
			config.timer = true
			config.timer_base_seconds = 30
			config.timer_increment_seconds = 0
			config.timer_forgiveness = 0
		end
	end),
	step(function()
		P.put("id_" .. P.role, lobby().player_id)
	end),
	P.sync("in_lobby"),
	P.start(),
	P.reach_blind_select(),
	step(function()
		Probe.mark("blind_select_ante1")
	end),
	role_part,
	after == "restore" and P.steps(expected_checks(), play_on()) or {}
)
