-- Run from the repo root: luajit tests/unit/life_guards_test.lua
-- The real referee.lua with a stubbed lobby and a captured event queue, so the ready
-- check timeout can be fired on demand.
local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, item in pairs(value) do
		out[key] = copy(item)
	end
	return out
end

local lobby, sent, notices, sequence, events

local function setup(mode, count, lives)
	sent, notices, sequence, events = {}, {}, 0, {}
	PVP = {
		match_log = function() end,
		id = "pvp",
		GAME = {},
		LOBBY = { config = { starting_lives = lives or 4 }, roster = {} },
		UTILS = {
			string_split = function(s)
				local parts = {}
				for part in s:gmatch("[^e]+") do
					parts[#parts + 1] = part
				end
				return parts
			end,
		},
		current_target_id = function()
			return "b"
		end,
	}
	if mode ~= "pair" then PVP.LOBBY.config[mode] = true end
	G = {
		STAGE = "run",
		STAGES = { RUN = "run" },
		STATES = { GAME_OVER = "over", HAND_PLAYED = "hand" },
		STATE = "hand",
		E_MANAGER = { add_event = function(_, event)
			events[#events + 1] = event
		end },
	}
	Event = function(spec)
		return spec
	end
	Game = { update = function() end }
	love = { timer = {
		getTime = function()
			return 0
		end,
	} }
	number_format = tostring
	math.pow = math.pow or function(a, b)
		return a ^ b
	end
	sendWarnMessage = function() end
	localize = function(key)
		return key
	end
	attention_text = function(message)
		notices[#notices + 1] = message
	end
	lobby = {
		is_host = true,
		mod_id = "pvp",
		player_id = "a",
		metadata = {},
		_game = { started = { run_id = "run-1" } },
		players = {},
	}
	for i = 1, count or 2 do
		lobby.players[i] = { id = string.char(96 + i) }
	end
	function lobby:get_players()
		return self.players
	end
	function lobby:get_metadata()
		return self.metadata
	end
	function lobby:set_metadata(meta)
		self.metadata = copy(meta)
	end
	function lobby:get_gamemode_instance()
		return {}
	end
	function lobby:action(action)
		local function send(_, target, params)
			if lobby.disconnected then return false end
			sent[#sent + 1] = { key = action.key, to = target, params = copy(params) }
			return true
		end
		return {
			send = send,
			broadcast = function(self, params)
				return send(self, "*", params)
			end,
		}
	end
	MPAPI = {
		match_log = function() end,
		get_current_lobby = function()
			return lobby
		end,
		generate_id = function()
			sequence = sequence + 1
			return "round-" .. sequence
		end,
		json_encode = function()
			sequence = sequence + 1
			return tostring(sequence)
		end,
		ActionTypes = setmetatable({}, {
			__index = function(t, key)
				local action = { key = key }
				rawset(t, key, action)
				return action
			end,
		}),
		ReadyTracker = function()
			return {
				set = function(self, id, value)
					self[id] = value
				end,
				is_ready = function(self, id)
					return self[id] == true
				end,
				reset = function(self)
					for k, v in pairs(self) do
						if type(v) ~= "function" then self[k] = nil end
					end
				end,
			}
		end,
	}
	dofile((os.getenv("MPAPI_DIR") or "../BalatroMultiplayerAPI/") .. "lib/big_score.lua")
	dofile("lib/score.lua")
	dofile("lib/pending_death.lua")
	dofile("lib/ready_check.lua")
	dofile("pvp_api/server_hold.lua")
	dofile("pvp_api/referee.lua")
	dofile("pvp_api/round_sync.lua")
	PVP.referee_reset(lives)
	sent = {}
end


local function equal(got, want)
	assert(got == want, ("got %s, wanted %s"):format(tostring(got), tostring(want)))
end

local function test(name, fn)
	fn()
	print("ok   " .. name)
end

local function lives_of(id)
	return PVP.REF.players[id].lives
end

local function new_match(mode)
	setup(mode, mode == "team_based" and 4 or 2, 4)
	PVP.LOBBY.config.death_on_round_loss = true
end

test("an Ante timer run-out costs a life every time, also twice in one round", function()
	new_match("pair")
	PVP.referee_on_fail_timer("a")
	PVP.referee_on_fail_timer("a")
	equal(lives_of("a"), 2)
end)

test("a failed blind after an Ante timer life in the same round costs a life", function()
	new_match("pair")
	PVP.referee_on_fail_timer("a")
	PVP.referee_on_fail_round("a")
	equal(lives_of("a"), 2)
end)

test("a second failed blind in one round costs no life", function()
	new_match("pair")
	PVP.referee_on_fail_round("a")
	PVP.referee_on_fail_round("a")
	equal(lives_of("a"), 3)
end)

test("a failed blind then an Ante timer run-out in one round costs two lives", function()
	new_match("pair")
	PVP.referee_on_fail_round("a")
	PVP.referee_on_fail_timer("a")
	equal(lives_of("a"), 2)
end)

test("a new round re-arms the failed-blind guard", function()
	new_match("pair")
	PVP.referee_on_fail_round("a")
	PVP.referee_on_new_round("a")
	PVP.referee_on_fail_round("a")
	equal(lives_of("a"), 2)
end)

local function team_setup()
	new_match("team_based")
	PVP.LOBBY.roster = { a = "A", b = "A", c = "B", d = "B" }
	PVP.referee_reset(4)
	return PVP.REF.team_lives
end

test("Teams: an Ante timer run-out costs the team a life every time", function()
	local team_lives = team_setup()
	PVP.referee_on_fail_timer("a")
	PVP.referee_on_fail_timer("a")
	equal(team_lives.A, 2)
	equal(lives_of("b"), 2)
end)

test("Teams: a failed blind after an Ante timer life costs the team a life", function()
	local team_lives = team_setup()
	PVP.referee_on_fail_timer("a")
	PVP.referee_on_fail_round("a")
	equal(team_lives.A, 2)
end)

test("Teams: a second failed blind in one round costs no life", function()
	local team_lives = team_setup()
	PVP.referee_on_fail_round("a")
	PVP.referee_on_fail_round("a")
	equal(team_lives.A, 3)
end)

test("Teams: both teammates failing the same round cost one team life", function()
	local team_lives = team_setup()
	PVP.referee_on_fail_round("a")
	PVP.referee_on_fail_round("b")
	equal(team_lives.A, 3)
	equal(lives_of("b"), 3)
end)

test("Teams: a timer life then a teammate's failed blind cost two team lives", function()
	local team_lives = team_setup()
	PVP.referee_on_fail_timer("a")
	PVP.referee_on_fail_round("b")
	equal(team_lives.A, 2)
end)

test("Teams: the other team keeps its own guard", function()
	local team_lives = team_setup()
	PVP.referee_on_fail_round("a")
	PVP.referee_on_fail_round("c")
	equal(team_lives.B, 3)
end)

test("Teams: a new round re-arms the team guard", function()
	local team_lives = team_setup()
	PVP.referee_on_fail_round("a")
	PVP.referee_on_new_round("a")
	PVP.referee_on_fail_round("b")
	equal(team_lives.A, 2)
end)

test("Teams: a takeover mid-round keeps the team guard", function()
	team_setup()
	PVP.referee_on_fail_round("a")
	PVP.referee_checkpoint()
	local saved = lobby.metadata
	team_setup()
	lobby.metadata = saved
	PVP.referee_take_over()
	PVP.referee_on_fail_round("b")
	equal(PVP.REF.team_lives.A, 3)
end)

test("a referee takeover mid-round keeps the failed-blind guard", function()
	new_match("pair")
	PVP.referee_on_fail_round("a")
	PVP.referee_checkpoint()
	local saved = lobby.metadata
	new_match("pair")
	lobby.metadata = saved
	PVP.referee_take_over()
	equal(lives_of("a"), 3)
	PVP.referee_on_fail_round("a")
	equal(lives_of("a"), 3)
	PVP.referee_on_fail_timer("a")
	equal(lives_of("a"), 2)
end)

test("a run save with the shared guard set loads", function()
	new_match("pair")
	PVP.referee_on_fail_round("a")
	PVP.referee_checkpoint()
	local saved = lobby.metadata
	for _, key in pairs(saved) do
		for _, pl in pairs(key.players) do
			pl.blocker = 1
		end
	end
	new_match("pair")
	lobby.metadata = saved
	assert(PVP.referee_take_over() == "checkpoint")
	equal(lives_of("b"), 4)
end)

test("a 1.0.4 run save (old blocker field, no newer keys) loads with its guard state", function()
	new_match("pair")
	PVP.referee_on_fail_round("a")
	PVP.referee_checkpoint()
	local saved = lobby.metadata
	for _, snap in pairs(saved) do
		for _, key in ipairs({
			"round", "retired_rounds", "pending_death", "pending_deaths", "many_hold", "team_pending",
			"team_card_target", "team_card_ante", "eliminated", "blind_results",
		}) do
			snap[key] = nil
		end
		for _, pl in pairs(snap.players) do
			pl.round_protocol, pl.tracked_ready, pl.failed_blind = nil, nil, nil
		end
		snap.players.a.blocker = 1
		snap.players.b.blocker = 0
	end
	new_match("pair")
	lobby.metadata = saved
	assert(PVP.referee_take_over() == "checkpoint")
	PVP.referee_on_fail_round("a")
	equal(lives_of("a"), 3)
	PVP.referee_on_fail_round("b")
	equal(lives_of("b"), 3)
end)

-- A pending death in a 1v1: the survivor isn't told until they enter the blind their
-- opponent died on or get past it.

local function last_sent(key, player_id, to)
	for i = #sent, 1, -1 do
		local about = player_id == nil or sent[i].params.player_id == player_id
		if sent[i].key == key and about and (to == nil or sent[i].to == to) then return sent[i].params end
	end
	return nil
end

-- Where the host ("b") is in ante 3: playing `slot`, or (playing false) in the shop or
-- on blind select before it.
local function host_at(slot, playing)
	PVP.REF.players.b.ante = 3
	PVP.referee_on_location("b", {
		location = (playing and "loc_playing-" or "loc_shop-") .. (slot == "Small" and "bl_small" or "bl_big"),
	})
end

-- The guest ("a") loses their only life on ante 3's Big Blind; the host has `lives`.
local function guest_dies(lives, place)
	setup("pair", 2, 1)
	MPAPI.has_server_referee = function()
		return false
	end
	PVP.LOBBY.config.death_on_round_loss = true
	PVP.REF.players.b.lives = lives
	if place then place() end
	PVP.referee_on_blind_result("a", { ante = 3, blind = "Big", beaten = false })
	PVP.referee_on_fail_round("a")
end

local function kept_from_host()
	assert(PVP.REF.pending_death, "the pending death starts")
	equal(last_sent("pvp_player_lives", "a", "a").lives, 0)
	equal(last_sent("pvp_player_lives", "a", "b").lives, 1)
	equal(last_sent("pvp_player_lives", "a", "*"), nil)
	equal(last_sent("pvp_death_pending", "a", "a").blind_key, "3:Big")
	equal(last_sent("pvp_death_pending", "a", "b"), nil)
	equal(last_sent("pvp_death_pending", "a", "*"), nil)
	equal(last_sent("pvp_win"), nil)
end

local function host_told()
	equal(last_sent("pvp_player_lives", "a", "*").lives, 0)
	assert(last_sent("pvp_death_pending", "a", "*") or last_sent("pvp_death_pending", "a", "b"), "the survivor is told")
end

local function host_wins()
	equal(PVP.REF.pending_death, nil)
	equal(last_sent("pvp_win").winner_id, "b")
end

test("survivor in that blind on their last life is told and must finish it", function()
	guest_dies(1, function()
		host_at("Big", true)
	end)
	assert(PVP.REF.pending_death, "the pending death starts")
	host_told()
	equal(last_sent("pvp_win"), nil)
end)

test("shopping before the Small Blind with 3 lives: more lives than blinds left, wins at once", function()
	guest_dies(3, function()
		host_at("Small", false)
	end)
	host_wins()
end)

test("playing the Small Blind with 2 lives isn't told; getting past it wins", function()
	guest_dies(2, function()
		host_at("Small", true)
	end)
	kept_from_host()
	-- Beat it: now shopping before the Big Blind, 2 lives for 1 blind.
	host_at("Big", false)
	host_wins()
end)

test("playing the Small Blind with 2 lives and failing it: on 1 life, still not told", function()
	guest_dies(2, function()
		host_at("Small", true)
	end)
	PVP.REF.players.b.lives = 1
	host_at("Big", false)
	kept_from_host()
end)

test("an unaware survivor who enters that blind on their last life is told then", function()
	guest_dies(1, function()
		host_at("Big", false)
	end)
	host_at("Big", true)
	assert(PVP.REF.pending_death, "still pending")
	host_told()
	equal(last_sent("pvp_win"), nil)
end)

test("an unaware survivor who skips that blind wins", function()
	guest_dies(1, function()
		host_at("Big", false)
	end)
	PVP.referee_on_blind_result("b", { ante = 3, blind = "Big", beaten = true })
	host_wins()
end)

test("the dead player leaving while the survivor is unaware loses at once", function()
	guest_dies(1, function()
		host_at("Big", false)
	end)
	equal(PVP.referee_pending_death_on_player_gone("a"), true)
	host_wins()
end)

test("a reconnect's lives resend still keeps the death from the survivor", function()
	guest_dies(1, function()
		host_at("Big", false)
	end)
	sent = {}
	PVP.referee_on_player_reconnected("b")
	equal(last_sent("pvp_player_lives", "a", "b").lives, 1)
	equal(last_sent("pvp_player_lives", "a", "*"), nil)
end)

test("the host's own lives display keeps the death hidden too", function()
	guest_dies(1, function()
		host_at("Big", false)
	end)
	dofile("lib/lives_lookup.lua")
	local shown = { ref_players = PVP.REF.players, pending_death = PVP.REF.pending_death, self_id = "b" }
	equal(PVP.lives_of("a", shown), 1)
	host_at("Big", true)
	equal(PVP.lives_of("a", shown), 0)
end)

test("the first ante, which clients report as 0, counts as ante 1", function()
	setup("pair", 2, 1)
	MPAPI.has_server_referee = function()
		return false
	end
	PVP.LOBBY.config.death_on_round_loss = true
	PVP.REF.players.b.lives = 2
	PVP.REF.players.b.ante = 0
	PVP.referee_on_location("b", { location = "loc_shop-bl_big" })
	PVP.referee_on_blind_result("a", { ante = 1, blind = "Big", beaten = false })
	PVP.referee_on_fail_round("a")
	host_wins()
end)

test("a survivor whose location is unknown isn't told until they get past", function()
	guest_dies(3, nil)
	-- No location: lives can't be weighed against blinds left, so it waits.
	kept_from_host()
	PVP.referee_on_blind_result("b", { ante = 3, blind = "Big", beaten = true })
	host_wins()
end)

-- The ante goes up when the boss falls, before the shop: the location still names the boss.
local function boss_beaten_then_opponent_dies(survivor, dead)
	setup("pair", 2, 1)
	MPAPI.has_server_referee = function()
		return false
	end
	PVP.LOBBY.config.death_on_round_loss = true
	PVP.REF.players[survivor].ante = 2
	PVP.referee_on_location(survivor, { location = "loc_playing-bl_mp_nemesis" })
	PVP.referee_on_set_ante(survivor, { ante = 3 })
	PVP.referee_on_blind_result(dead, { ante = 3, blind = "Small", beaten = false })
	PVP.referee_on_fail_round(dead)
	assert(PVP.REF.pending_death and PVP.REF.pending_death.hidden, "the death waits, kept from the survivor")
	equal(last_sent("pvp_win"), nil)
	PVP.referee_on_location(survivor, { location = "loc_shop-bl_small" })
	equal(last_sent("pvp_win"), nil)
	PVP.referee_on_location(survivor, { location = "loc_playing-bl_small" })
	equal(last_sent("pvp_death_pending", dead, survivor).blind_key, "3:Small")
	PVP.referee_on_blind_result(survivor, { ante = 3, blind = "Small", beaten = true })
	equal(last_sent("pvp_win").winner_id, survivor)
end

test("a survivor cashing out the boss on their last life doesn't win before the next Small Blind", function()
	boss_beaten_then_opponent_dies("b", "a")
end)

test("the same with the referee's own player as the survivor", function()
	boss_beaten_then_opponent_dies("a", "b")
end)
