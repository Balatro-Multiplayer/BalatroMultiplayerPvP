-- Run from the repo root: luajit tests/unit/hidden_death_test.lua
-- The real outcome handlers on the survivor's client: an opponent's last life and
-- pending death the host keeps from this player change nothing they can see.
local handlers, shown

local function setup(sid)
	handlers, shown = {}, {}
	local lobby = { player_id = sid, players = { { id = "a" }, { id = "b" } } }
	function lobby:get_players()
		return self.players
	end
	MPAPI = {
		get_current_lobby = function()
			return lobby
		end,
		ActionType = function(spec)
			handlers[spec.key] = spec.on_receive
		end,
		ActionTypes = {},
		sendWarnMessage = function() end,
	}
	PVP = {
		GAME = { enemy = { lives = 1 }, lives = 1 },
		LOBBY = { config = {} },
		UI = {
			show_pending_death_notice = function()
				shown.notice = (shown.notice or 0) + 1
			end,
			show_pending_death_screen = function()
				shown.screen = (shown.screen or 0) + 1
				PVP.GAME.pending_death_screen = true
			end,
		},
		OPPONENT_SIGNALS = {
			lives_dropped = function(before, after)
				return after < before
			end,
			play_life_lost = function()
				shown.sound = true
			end,
		},
		current_target_id = function()
			return sid == "b" and "a" or "b"
		end,
		lives_cache_after = function(cache)
			return cache or {}
		end,
		dispatch_action = function() end,
		match_log = function() end,
	}
	dofile("pvp_api/actions/_helpers.lua")
	PVP._pvp_action_helpers.from_host = function()
		return true
	end
	dofile("pvp_api/actions/outcomes.lua")
end

local failures = 0
local function check(label, got, want)
	if got == want then
		print("ok   " .. label)
	else
		failures = failures + 1
		print("FAIL " .. label .. ": got " .. tostring(got) .. ", want " .. tostring(want))
	end
end

local pending = { player_id = "a", opponent_id = "b", blind_key = "3:Big" }
local function with(t, extra)
	local out = {}
	for k, v in pairs(t) do
		out[k] = v
	end
	for k, v in pairs(extra or {}) do
		out[k] = v
	end
	return out
end

-- The survivor ("b") while the death is kept from them.
setup("b")
handlers.pvp_player_lives(nil, "host", { player_id = "a", lives = 0, lost = 1, hidden_from = "b" })
handlers.pvp_death_pending(nil, "host", with(pending, { hidden_from = "b" }))
check("kept: the opponent still shows their life", PVP.GAME.enemy.lives, 1)
check("kept: no life-lost sound", shown.sound, nil)
check("kept: no pop-up", shown.notice, nil)
check("kept: no pending death known", PVP.GAME.pending_death, nil)

-- The survivor enters the blind: the host sends both again, unhidden.
handlers.pvp_player_lives(nil, "host", { player_id = "a", lives = 0, lost = 1 })
handlers.pvp_death_pending(nil, "host", pending)
check("told: the opponent shows 0 lives", PVP.GAME.enemy.lives, 0)
-- The host's first announcement can land after that one.
handlers.pvp_death_pending(nil, "host", pending)
check("told: the pop-up shows once", shown.notice, 1)

-- The dead player ("a") sees their screen once, even when it is sent again.
setup("a")
handlers.pvp_death_pending(nil, "host", with(pending, { hidden_from = "b" }))
handlers.pvp_death_pending(nil, "host", pending)
check("dead player: out of lives screen shows once", shown.screen, 1)

if failures > 0 then os.exit(1) end
