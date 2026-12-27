-- One player drops out mid-match; the match must come out as if they had stayed.
-- BMP_AWAY=crash BMP_AT=shop bash scripts/run_pair.sh pair_disconnect
--
--   BMP_AWAY    offline  their network goes, they play on offline, it comes back (default)
--               crash    their game is killed, relaunched, and they click Reconnect
--               quit     their game is killed for good
--   BMP_AT      blind    at the first blind select; offline, they then fail the Small Blind
--               pvp      in the PvP blind, after one hand (default)
--               scoring  while their first PvP hand scores (crash and quit only)
--               shop     in the shop after the first PvP blind
--               timer    3 s before the Ante timer runs out on them
--   BMP_VICTIM  host | guest (default)
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

local away = os.getenv("BMP_AWAY") or "offline"
local at = os.getenv("BMP_AT") or "pvp"
local victim = os.getenv("BMP_VICTIM") or "guest"
local rejoining = os.getenv("BMP_REJOIN") == "1"
local is_victim = P.role == victim
assert(({ offline = true, crash = true, quit = true })[away], "unknown BMP_AWAY " .. away)
assert(({ blind = true, pvp = true, scoring = true, shop = true, timer = true })[at], "unknown BMP_AT " .. at)
assert(at ~= "scoring" or away ~= "offline", "BMP_AT=scoring needs BMP_AWAY=crash or quit")

-- The run's own PVP.GAME counters, which a rejoin must bring back.
local KEPT = { "real_money", "furthest_blind", "pincher_index", "spent_total", "pizza_discards", "asteroids" }

local function kept_state()
	local parts = {}
	for i, key in ipairs(KEPT) do
		parts[i] = key .. "=" .. tostring(PVP.GAME[key])
	end
	return table.concat(parts, " ")
end

local function pvp_hand_select()
	return G.STATE == G.STATES.SELECTING_HAND and G.GAME.blind.boss and not P.locked()
end

local function reach_drop_point()
	if at == "blind" then return {} end
	if at == "timer" then
		return {
			until_ = function()
				return PVP.GAME.nemesis_timer_started and PVP.GAME.timer <= 3
			end,
			timeout = 120,
		}
	end
	return P.play_until(function()
		if at == "shop" then return P.shop_settled() end
		if at == "scoring" then return G.STATE == G.STATES.HAND_PLAYED end
		return pvp_hand_select() and G.GAME.current_round.hands_left < G.GAME.round_resets.hands
	end)
end

local function play_offline()
	if at == "timer" then return { wait = 6 } end
	return P.steps(
		P.play_until(function()
			if at == "blind" then return G.STATE == G.STATES.ROUND_EVAL end
			if at == "shop" then return PVP.GAME.ready_blind end
			return G.GAME.current_round.hands_left == 0
		end, at == "blind"),
		{ wait = 5 } -- The last hand scores.
	)
end

local function go_offline()
	local config = MPAPI.get_connection().nakama_client.config
	local port = config.port
	return P.steps(
		{
			run = function()
				config.port = 1
				MPAPI.networking.nakama_lobby._drop_socket()
			end,
		},
		play_offline(),
		{
			run = function()
				P.screenshot("offline")
				config.port = port
			end,
		},
		{
			until_ = function()
				return P.get("reconnected")
			end,
			timeout = 60,
		}
	)
end

-- run_pair.sh kills this game, and starts it again if "relaunch" is set.
local function get_killed()
	return {
		run = function()
			P.put("kept_state", kept_state())
			if away == "crash" then P.put("relaunch", 5) end
			P.put("kill", P.role)
		end,
	}, {
		until_ = function()
			return false
		end,
		timeout = 30,
	}
end

local function reconnect()
	return P.steps(P.connect(), {
		until_ = function()
			return P.find_by_callback(G.OVERLAY_MENU, "mpapi_reconnect_prompt_reconnect")
		end,
		timeout = 30,
		run = function()
			P.find_by_callback(G.OVERLAY_MENU, "mpapi_reconnect_prompt_reconnect"):click()
		end,
	}, {
		until_ = function()
			local lobby = MPAPI.get_current_lobby()
			return lobby and lobby.code == P.get("lobby") and not lobby._catching_up and G.STAGE == G.STAGES.RUN
		end,
		timeout = 120,
	}, {
		wait = 3,
		run = function(S)
			P.screenshot("rejoined")
			local before, after = P.get("kept_state"), kept_state()
			S.check(before == after, ("run state kept: before %s, after %s"):format(before, after))
			S.check(not G.OVERLAY_MENU, "no menu left open over the run")
			local panel = MPAPI.account_button:get_uibox()
			local shown = false
			for _, box in ipairs(G.I.UIBOX) do
				shown = shown or box == panel
			end
			S.check(not shown, "no account panel over the run")
		end,
	})
end

local match_over = false
local function watch_victim()
	return {
		until_ = function()
			return P.get("victim_id")
		end,
		run = function()
			local lobby, id = MPAPI.get_current_lobby(), P.get("victim_id")
			local function on_victim(event, fn)
				lobby:on(event, function(player_id)
					if player_id == id then fn() end
				end)
			end
			on_victim(MPAPI.LobbyEvent.PLAYER_DISCONNECTED, function()
				P.put("disconnected", love.timer.getTime())
			end)
			on_victim(MPAPI.LobbyEvent.PLAYER_RECONNECTED, function()
				P.put("reconnected", 1)
			end)
			on_victim(MPAPI.LobbyEvent.PLAYER_LEFT, function()
				match_over = true
			end)
			lobby:on(MPAPI.LobbyEvent.GAME_ENDED, function()
				match_over = true
			end)
		end,
	}
end

-- The other player plays as far as the match lets them.
local function play_meanwhile()
	return P.play_until(function()
		if at == "timer" and not PVP.GAME.timer_started and PVP.UI.cam_timer_opponent() then
			G.FUNCS.mp_timer_button()
		end
		return match_over or PVP.GAME.won or P.get("back")
	end)
end

local function check_win()
	return {
		run = function(S)
			local seconds = love.timer.getTime() - tonumber(P.get("disconnected"))
			S.check(match_over or PVP.GAME.won, ("match ended %.0f s after the disconnect"):format(seconds))
			if at == "timer" then S.check(seconds < 30, "the Ante timer ended it, not the disconnect timer") end
			P.screenshot("match_over")
		end,
	},
		P.snapshot("match_over")
end

local function check_return()
	return {
		wait = 8, -- Let the resent results and their animations land.
		run = function(S)
			P.screenshot("back")
			if not is_victim then S.check(P.get("disconnected"), "saw the " .. victim .. " disconnect") end
			if at == "timer" or (at == "blind" and away == "offline") then
				local lives = is_victim and PVP.GAME.lives or PVP.GAME.enemy.lives
				S.check(lives == PVP.LOBBY.config.starting_lives - 1, "the " .. victim .. " lost one life: " .. lives)
			end
			local score = P.get("pvp_score." .. (P.role == "host" and "guest" or "host"))
			if at == "pvp" and score then
				local shown = PVP.GAME.enemy.score
				S.check(PVP.Score.equal(shown, score), ("enemy score shown %s, played %s"):format(shown, score))
			end
		end,
	}
end

-- Both finish the ante they are in and play the next.
local function play_on()
	local ante = at == "shop" and 2 or 1
	return P.steps(
		P.play_through(ante),
		P.sync("first_pvp", 180),
		P.snapshot("first_pvp"),
		P.play_through(ante + 1),
		P.sync("second_pvp", 180),
		P.snapshot("second_pvp")
	)
end

local function start_match()
	return P.steps(
		P.connect(),
		P.lobby(PVP.GamemodeKey.PVP_NEMESIS, function(config)
			config.pvp_start_round = 1
			if at == "timer" then
				config.timer = true
				config.timer_base_seconds = 30
				config.timer_increment_seconds = 0
				config.timer_forgiveness = 0
				if away == "quit" then config.starting_lives = 1 end
			end
		end),
		{
			run = function()
				if is_victim then P.put("victim_id", MPAPI.get_current_lobby().player_id) end
			end,
		},
		P.sync("in_lobby"),
		P.start(),
		P.reach_blind_select()
	)
end

local come_back = P.steps({
	run = function()
		if is_victim then P.put("back", 1) end
		if G.GAME.current_round.hands_left == 0 then
			P.put("pvp_score." .. P.role, PVP.Score.from_game_value(G.GAME.chips))
		end
	end,
}, P.sync("back", 180), check_return(), play_on())
if rejoining then return P.steps(reconnect(), come_back) end
if not is_victim then
	if away == "quit" then return P.steps(start_match(), watch_victim(), play_meanwhile(), check_win()) end
	return P.steps(start_match(), watch_victim(), play_meanwhile(), come_back)
end
if away ~= "offline" then return P.steps(start_match(), reach_drop_point(), get_killed()) end
return P.steps(start_match(), reach_drop_point(), go_offline(), come_back)
