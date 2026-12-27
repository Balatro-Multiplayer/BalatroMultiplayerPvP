-- Run from the repo root: lua5.4 tests/unit/round_sync_test.lua
-- Real referee + client recovery, with an explicitly lossy in-memory transport.
local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, item in pairs(value) do
		out[key] = copy(item)
	end
	return out
end

local lobby, sent, notices, sequence

-- The referee asks everyone who looks ready to confirm before it starts the blind.
local function confirm_ready_check()
	local check = PVP.REF.ready_check
	if not check then return end
	for _, id in ipairs(check.ids) do
		PVP.referee_on_ready_ack(id, check.nonce, true)
	end
end

local function setup(mode, count, lives, legacy)
	sent, notices, sequence = {}, {}, 0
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
		E_MANAGER = { add_event = function() end },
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
	dofile("pvp_api/entry_sync.lua")
	dofile("pvp_api/referee.lua")
	dofile("pvp_api/round_sync.lua")
	PVP.referee_reset(lives)
	for _, p in ipairs(lobby.players) do
		PVP.referee_on_ready_blind(p.id, 4, not legacy and 1 or nil)
	end
	confirm_ready_check()
	if mode == "nemesis_pairing" then PVP.REF.nemesis_of = { a = "b", b = "a", c = "d", d = "c" } end
	PVP.begin_round_sync(PVP.REF.round.enabled and PVP.REF.round.id or nil, "a")
	sent = {}
end

local function report(id, revision, score, hands, round_id)
	PVP.referee_on_play_hand(id, {
		round_id = round_id or PVP.REF.round.id,
		revision = revision,
		score = tostring(score),
		handsLeft = hands,
	})
end

local function last(key)
	for i = #sent, 1, -1 do
		if sent[i].key == key then return sent[i].params end
	end
	error("No message " .. key)
end

local function equal(got, want)
	assert(got == want, ("got %s, wanted %s"):format(tostring(got), tostring(want)))
end

local function test(name, fn)
	fn()
	print("ok   " .. name)
end

test("lost final report retries the committed score while in HAND_PLAYED", function()
	setup("pair")
	report("b", 1, 200, 0)
	lobby.disconnected = true
	PVP.commit_round_report({ score = "100", handsLeft = 0 })
	equal(#sent, 1)
	equal(PVP.GAME.round_sync.pending, true)
	PVP.GAME.score = "999" -- Represents unrelated/mid-scoring live state: never sampled.
	lobby.disconnected = false
	local shown = {}
	PVP.relay_enemy_info = function(payload) shown[#shown + 1] = payload.score end
	PVP.reconcile_round()
	PVP.update_round_sync(0)
	PVP.update_round_sync(2)
	equal(table.concat(shown, " "), "100") -- the opponent's HUD gets the dropped score, once
	local pending = last("pvp_play_hand")
	equal(pending.score, "100")
	PVP.referee_on_play_hand("a", pending)
	equal(PVP.REF.players.a.lives, 3)
	equal(last("pvp_round_state").outcome.key, "pvp_end_pvp")
end)

test("a returning player is sent the score of the open round only", function()
	setup("pair")
	local shown = {}
	PVP.relay_enemy_info = function(payload) shown[#shown + 1] = payload.score end
	PVP.commit_round_report({ score = "100", handsLeft = 0 })
	PVP.resend_round_score()
	PVP.GAME.round_sync.applied = true
	PVP.resend_round_score()
	equal(table.concat(shown, " "), "100")
end)

test("lost ack retries; a matching ack stops retries; stale ack does not", function()
	setup("pair")
	PVP.commit_round_report({ score = "100", handsLeft = 3 })
	local first = last("pvp_play_hand")
	PVP.referee_on_play_hand("a", first)
	local old_ack = copy(last("pvp_round_state"))
	Game:update(2)
	equal(last("pvp_play_hand").revision, 1)
	PVP.commit_round_report({ score = "200", handsLeft = 2 })
	PVP.receive_round_state("a", old_ack)
	equal(PVP.GAME.round_sync.pending, true)
	PVP.referee_on_play_hand("a", last("pvp_play_hand"))
	PVP.receive_round_state("a", last("pvp_round_state"))
	equal(PVP.GAME.round_sync.pending, false)
	local before = #sent
	PVP.update_round_sync(20)
	equal(#sent, before)
end)

test("reordered reports cannot roll score/hands back", function()
	setup("pair")
	report("a", 2, 200, 2)
	report("a", 1, 100, 3)
	equal(PVP.Score.display(PVP.REF.players.a.score), PVP.Score.display("200"))
	equal(PVP.REF.players.a.hands_left, 2)
	equal(last("pvp_round_state").revisions.a, 2)
end)

test("wrong round, unknown sender and malformed revisions cannot mutate referee", function()
	setup("pair")
	report("a", 1, 100, 0, "previous-run")
	report("outsider", 1, 100, 0)
	report("a", -1, 100, 0)
	report("a", 0.5, 100, 0)
	report("a", 0 / 0, 100, 0)
	equal(PVP.REF.players.a.hands_left, 4)
	equal(PVP.REF.players.outsider, nil)
	equal(#sent, 0)
end)

for _, mode in ipairs({ "pair", "team_based", "manhunt", "nemesis_pairing", "royale" }) do
	test(mode .. ": duplicate and newer reports after resolution cannot deduct another life", function()
		setup(mode, mode == "pair" and 2 or 4)
		for i, p in ipairs(lobby.players) do
			report(p.id, 1, 500 - i * 100, 0)
		end
		assert(PVP.REF.round.outcome, "round did not resolve")
		local lives, teams = {}, copy(PVP.REF.team_lives)
		for id, pl in pairs(PVP.REF.players) do
			lives[id] = pl.lives
			PVP.referee_on_new_round(id)
		end
		for _, p in ipairs(lobby.players) do
			report(p.id, 1, 999, 0)
			report(p.id, 2, 999, 0)
		end
		for id, value in pairs(lives) do
			equal(PVP.REF.players[id].lives, value)
		end
		for id, value in pairs(teams) do
			equal(PVP.REF.team_lives[id], value)
		end
	end)
end

test("lost outcome is returned with lives, and client applies it exactly once", function()
	setup("pair")
	PVP.commit_round_report({ score = "100", handsLeft = 0 })
	PVP.referee_on_play_hand("a", last("pvp_play_hand"))
	PVP.receive_round_state("a", last("pvp_round_state"))
	report("b", 1, 200, 0) -- All broadcasts from resolution are dropped.
	local applied = 0
	MPAPI.ActionTypes.pvp_player_lives.on_receive = function(_, _, params)
		if params.player_id == "a" then PVP.GAME.lives = params.lives end
	end
	MPAPI.ActionTypes.pvp_end_pvp.on_receive = function()
		applied = applied + 1
	end
	PVP.reconcile_round()
	PVP.update_round_sync(0)
	PVP.referee_on_play_hand("a", last("pvp_play_hand"))
	local state = last("pvp_round_state")
	PVP.receive_round_state("a", state)
	PVP.receive_round_state("a", state)
	equal(PVP.GAME.lives, 3)
	equal(applied, 1)
	equal(PVP.GAME.round_sync.pending, false)
end)

test("final-life result is retained as a match win", function()
	setup("pair", 2, 1)
	report("a", 1, 100, 0)
	report("b", 1, 200, 0)
	report("a", 1, 100, 0)
	equal(last("pvp_round_state").outcome.key, "pvp_win")
	equal(last("pvp_round_state").outcome.params.winner_id, "b")
	equal(last("pvp_round_state").lives.a, 0)
end)

test("resolved round and accepted revisions survive checkpoint takeover", function()
	setup("pair")
	report("a", 1, 100, 0)
	report("b", 1, 200, 0)
	local id = PVP.REF.round.id
	PVP.REF.round = nil
	equal(PVP.referee_take_over(), "checkpoint")
	equal(PVP.REF.round.id, id)
	equal(PVP.REF.round.revisions.a, 1)
	report("a", 1, 100, 0)
	equal(last("pvp_round_state").lives.a, 3)
	equal(PVP.REF.players.a.lives, 3)
end)

test("new round rejects previous round reports and responses", function()
	setup("pair")
	report("a", 1, 100, 0)
	report("b", 1, 200, 0)
	local old = copy(last("pvp_round_state"))
	for _, p in ipairs(lobby.players) do
		PVP.referee_on_ready_blind(p.id, 4, 1)
	end
	confirm_ready_check()
	PVP.begin_round_sync(PVP.REF.round.id, "a")
	report("a", 2, 999, 0, old.round_id)
	PVP.receive_round_state("a", old)
	equal(PVP.REF.players.a.hands_left, 4)
	equal(PVP.GAME.round_sync.applied, nil)
end)

test("unanswered requests surface failure; reconnect retries; leaving cancels", function()
	setup("pair")
	PVP.commit_round_report({ score = "100", handsLeft = 0 })
	PVP.update_round_sync(30)
	equal(PVP.GAME.round_sync.failed, true)
	equal(#notices, 1)
	PVP.update_round_sync(30)
	equal(#notices, 1)
	PVP.reconcile_round()
	PVP.update_round_sync(0)
	equal(PVP.GAME.round_sync.failed, false)
	local before = #sent
	lobby = nil
	PVP.update_round_sync(30)
	equal(#sent, before)
	PVP.GAME = {}
	PVP.update_round_sync(30)
	equal(#sent, before)
end)

test("mixed-version lobby stays on legacy wire protocol without retries", function()
	setup("pair", 2, 4, true)
	equal(PVP.REF.round.enabled, false)
	equal(PVP.GAME.round_sync, nil)
	equal(PVP.commit_round_report({ score = "100", handsLeft = 0 }), false)
	PVP.referee_on_play_hand("a", { score = "100", handsLeft = 0 })
	PVP.referee_on_play_hand("b", { score = "200", handsLeft = 0 })
	equal(last("pvp_end_pvp").loser_id, "a")
end)

test("a query before the first hand does not fabricate a zero-hand report", function()
	setup("pair")
	PVP.reconcile_round()
	PVP.update_round_sync(0)
	PVP.referee_on_play_hand("a", last("pvp_play_hand"))
	equal(PVP.REF.players.a.hands_left, 4)
	equal(PVP.REF.round.outcome, nil)
	equal(last("pvp_round_state").revisions.a, 0)
end)

for _, mode in ipairs({ "pair", "team_based" }) do
	for _, timer_first in ipairs({ true, false }) do
		test(mode .. ": timer losses recur independently of the round guard, " .. (timer_first and "timer" or "round") .. " first", function()
			setup(mode, mode == "pair" and 2 or 4, 6)
			PVP.LOBBY.config.death_on_round_loss = true
			local first = timer_first and PVP.referee_on_fail_timer or PVP.referee_on_fail_round
			local second = timer_first and PVP.referee_on_fail_round or PVP.referee_on_fail_timer
			local function lives(want)
				equal(PVP.REF.players.a.lives, want)
				if mode == "team_based" then
					local team = PVP.REF.players.a.team_id
					equal(PVP.REF.team_lives[team], want)
					for _, pl in pairs(PVP.REF.players) do
						equal(pl.lives, pl.team_id == team and want or 6)
					end
				end
			end
			first("a")
			lives(5)
			first("a")
			lives(timer_first and 4 or 5)
			second("a")
			lives(timer_first and 3 or 4)
			second("a")
			lives(3)
			PVP.referee_on_new_round("a")
			first("a")
			second("a")
			lives(1)
		end)
	end

	test(mode .. ": a different loss cause cannot take lives below zero", function()
		setup(mode, mode == "pair" and 2 or 4, 1)
		PVP.LOBBY.config.death_on_round_loss = true
		PVP.referee_on_fail_timer("a")
		PVP.referee_on_fail_round("a")
		equal(PVP.REF.players.a.lives, 0)
		if mode == "team_based" then
			equal(PVP.REF.team_lives[PVP.REF.players.a.team_id], 0)
		end
	end)

	for _, timer_first in ipairs({ true, false }) do
		test(mode .. ": takeover preserves the round guard without blocking timer restarts, " .. (timer_first and "timer" or "round") .. " first", function()
			setup(mode, mode == "pair" and 2 or 4, 8)
			PVP.LOBBY.config.death_on_round_loss = true
			local first = timer_first and PVP.referee_on_fail_timer or PVP.referee_on_fail_round
			local second = timer_first and PVP.referee_on_fail_round or PVP.referee_on_fail_timer
			first("a")
			equal(PVP.REF.players.a.lives, 7)
			equal(PVP.referee_take_over(), "checkpoint")
			first("a")
			equal(PVP.REF.players.a.lives, timer_first and 6 or 7)
			second("a")
			equal(PVP.REF.players.a.lives, timer_first and 5 or 6)
			equal(PVP.referee_take_over(), "checkpoint")
			first("a")
			second("a")
			equal(PVP.REF.players.a.lives, timer_first and 4 or 5)
		end)
	end
end

test("a PvP score loss is not blocked by an earlier timer loss", function()
	setup("pair")
	PVP.referee_on_fail_timer("a")
	report("a", 1, 100, 0)
	report("b", 1, 200, 0)
	equal(PVP.REF.players.a.lives, 2)
	equal(last("pvp_round_state").lives.a, 2)
	report("b", 1, 200, 0)
	equal(PVP.REF.players.a.lives, 2)
end)

test("disabled blind-loss penalties do not charge lives after a timer loss", function()
	setup("pair")
	PVP.referee_on_fail_timer("a")
	PVP.referee_on_fail_round("a")
	equal(PVP.REF.players.a.lives, 3)
end)

test("an old checkpoint's shared blocker guards the round but not timer restarts", function()
	setup("pair", 2, 6)
	PVP.LOBBY.config.death_on_round_loss = true
	PVP.referee_on_fail_round("a")
	local saved = lobby.metadata._pvp_ref.players.a
	equal(saved.blocker, 1)
	equal(PVP.referee_take_over(), "checkpoint")
	PVP.referee_on_fail_timer("a")
	PVP.referee_on_fail_round("a")
	equal(PVP.REF.players.a.lives, 4)
	PVP.referee_on_new_round("a")
	PVP.referee_on_fail_timer("a")
	PVP.referee_on_fail_round("a")
	equal(PVP.REF.players.a.lives, 2)
end)

test("after a lost PvP, newRound lets the ante timer take a life", function()
	setup("pair")
	report("a", 1, 500, 0)
	report("b", 1, 100, 0)
	equal(PVP.REF.players.b.lives, 3)
	-- b's client sends newRound when the PvP ends (action_end_pvp).
	PVP.referee_on_new_round("b")
	PVP.referee_on_fail_timer("b")
	equal(PVP.REF.players.b.lives, 2)
	equal(last("pvp_player_lives").player_id, "b")
end)

test("host socket drop keeps the referee's result available after rejoin", function()
	setup("pair")
	report("a", 1, 100, 0)
	lobby.disconnected = true
	report("b", 1, 200, 0) -- The inbound report landed just before outgoing transport failed.
	equal(PVP.REF.players.a.lives, 3)
	lobby.disconnected = false
	report("b", 1, 200, 0)
	equal(last("pvp_round_state").outcome.key, "pvp_end_pvp")
	equal(PVP.REF.players.a.lives, 3)
end)

test("only the current host can acknowledge a report, including after takeover", function()
	setup("pair")
	PVP.commit_round_report({ score = "100", handsLeft = 2 })
	local state = { round_id = PVP.REF.round.id, revisions = { a = 1 } }
	PVP.receive_round_state("b", state)
	equal(PVP.GAME.round_sync.pending, true)
	PVP.reconcile_round("b")
	PVP.receive_round_state("a", state)
	equal(PVP.GAME.round_sync.pending, true)
	PVP.receive_round_state("b", state)
	equal(PVP.GAME.round_sync.pending, false)
end)

test("the final result still reaches players eliminated in an earlier round", function()
	setup("royale", 3, 1)
	report("a", 1, 300, 0)
	report("b", 1, 200, 0)
	report("c", 1, 100, 0)
	local retired = PVP.REF.round.id
	equal(PVP.REF.players.c.lives, 0)
	for _, id in ipairs({ "a", "b" }) do
		PVP.referee_on_new_round(id)
		PVP.referee_on_ready_blind(id, 4, 1)
	end
	confirm_ready_check()
	local active = PVP.REF.round.id
	-- c missed both its elimination and the old round's end. The survivors moved on.
	report("c", 1, 100, 0, retired)
	equal(last("pvp_round_state").round_id, retired)
	equal(last("pvp_round_state").eliminated.c, true)
	equal(PVP.REF.round.id, active)
	report("a", 1, 300, 0)
	report("b", 1, 200, 0)
	equal(last("pvp_win").winner_id, "a")
	local recipient
	for _, message in ipairs(sent) do
		if message.key == "pvp_win" then recipient = message.to end
	end
	equal(recipient, "c")
	equal(last("pvp_round_state").outcome.key, "pvp_win")
end)

test("real action handlers restore lives before ending the blind and ignore duplicate state", function()
	setup("pair")
	MPAPI.ActionType = function(def)
		MPAPI.ActionTypes[def.key] = def
	end
	dofile("pvp_api/actions/_helpers.lua")
	dofile("pvp_api/actions/blind_handshake.lua")
	dofile("pvp_api/actions/score_resolution.lua")
	dofile("pvp_api/actions/outcomes.lua")
	dofile("lib/lives_lookup.lua")
	local ended = 0
	PVP.dispatch_action = function(action, params)
		if action == "playerInfo" then PVP.GAME.lives = params.lives end
		if action == "endPvP" then
			equal(PVP.GAME.lives, 3)
			equal(params.lost, true)
			ended = ended + 1
		end
	end
	local hand = MPAPI.ActionTypes.pvp_play_hand
	hand:on_receive("a", { round_id = PVP.REF.round.id, revision = 1, score = "100", handsLeft = 0 })
	hand:on_receive("b", { round_id = PVP.REF.round.id, revision = 1, score = "200", handsLeft = 0 })
	local state = last("pvp_round_state")
	MPAPI.ActionTypes.pvp_round_state:on_receive("a", state)
	MPAPI.ActionTypes.pvp_round_state:on_receive("a", state)
	equal(ended, 1)
	PVP.end_pending_death = function() end
	MPAPI.has_server_referee = function()
		return false
	end
	MPAPI.ActionTypes.pvp_win:on_receive("a", { winner_id = "a" })
	equal(PVP.GAME.round_sync, nil)
end)

test("the opponent leaving after the result does not end the match again", function()
	setup("pair")
	MPAPI.ActionType = function(def)
		MPAPI.ActionTypes[def.key] = def
	end
	dofile("pvp_api/actions/_helpers.lua")
	dofile("pvp_api/actions/outcomes.lua")
	local ends = {}
	PVP.dispatch_action = function(action)
		ends[#ends + 1] = action
	end
	PVP.end_pending_death = function() end
	PVP.release_held_result = function() end
	MPAPI.has_server_referee = function()
		return false
	end
	-- a lost; b then leaves the end screen, so a is the single survivor.
	MPAPI.ActionTypes.pvp_win:on_receive("a", { winner_id = "b" })
	MPAPI.ActionTypes.pvp_player_won:on_receive("a", { player_id = "a" })
	MPAPI.ActionTypes.pvp_win:on_receive("a", { winner_id = "b" })
	equal(#ends, 1)
	equal(ends[1], "loseGame")
	-- A mid-match forfeit still ends the run.
	PVP.GAME = {}
	ends = {}
	MPAPI.ActionTypes.pvp_player_won:on_receive("a", { player_id = "a" })
	equal(#ends, 1)
	equal(ends[1], "winGame")
end)

test("a late result after Leave from the Pending death screen does nothing", function()
	setup("pair")
	MPAPI.ActionType = function(def)
		MPAPI.ActionTypes[def.key] = def
	end
	dofile("pvp_api/actions/_helpers.lua")
	dofile("pvp_api/actions/outcomes.lua")
	local dispatched, ended, released = {}, 0, 0
	PVP.dispatch_action = function(action)
		dispatched[#dispatched + 1] = action
	end
	PVP.RLOG = { end_run = function() ended = ended + 1 end }
	PVP.end_pending_death = function() end
	PVP.release_held_result = function() released = released + 1 end
	MPAPI.has_server_referee = function()
		return false
	end
	-- Leave went to the main menu: the stage is no longer a run.
	G.STAGE = "main_menu"
	PVP.GAME.pending_death_screen = true
	MPAPI.ActionTypes.pvp_win:on_receive("a", { winner_id = "b" })
	equal(#dispatched, 0)
	equal(ended, 0)
	equal(released, 0)
	equal(PVP.GAME.result_handled, nil)
end)

test("a new run clears archived results and rejects a previous run's report", function()
	setup("pair")
	local old = PVP.REF.round.id
	PVP.referee_reset(4)
	for _, p in ipairs(lobby.players) do
		PVP.referee_on_ready_blind(p.id, 4, 1)
	end
	confirm_ready_check()
	assert(old ~= PVP.REF.round.id)
	report("a", 1, 999, 0, old)
	equal(PVP.REF.players.a.hands_left, 4)
	equal(next(PVP.REF.retired_rounds), nil)
end)

test("outgoing router advertises the protocol and retains the exact committed report", function()
	setup("pair")
	dofile("pvp_api/net.lua")
	PVP.net_route({ action = "readyBlind", startingHands = 5 })
	equal(last("pvp_ready_blind").round_protocol, 1)
	PVP.net_route({ action = "playHand", score = "1e100", handsLeft = 0 })
	local report_sent = last("pvp_play_hand")
	equal(report_sent.round_id, PVP.REF.round.id)
	equal(report_sent.score, "1e100")
	equal(report_sent.handsLeft, 0)
	equal(PVP.GAME.round_sync.report.score, "1e100")
end)

test("results sent while offline reach the referee in order once the connection is back", function()
	setup("pair")
	dofile("pvp_api/net.lua")
	local restarted, as_resend
	PVP.ACTIONS = { announce_ante_timer_restart = function(time, rejoined) restarted, as_resend = time, rejoined end }
	lobby.disconnected = true
	PVP.net_route({ action = "failRound" })
	PVP.net_route({ action = "newRound" })
	PVP.net_route({ action = "failTimer" })
	PVP.update_unsent_results(0)
	equal(#sent, 0)
	lobby.disconnected = false
	PVP.net_route({ action = "setAnte", ante = 2 }) -- waits behind the older results
	equal(#sent, 0)
	PVP.GAME.nemesis_timer_started, PVP.GAME.timer = true, 70
	PVP.update_unsent_results(2)
	local keys = {}
	for i, message in ipairs(sent) do
		keys[i] = message.key
	end
	equal(table.concat(keys, " "), "pvp_fail_round pvp_new_round pvp_fail_timer pvp_set_ante")
	equal(restarted, 70)
	equal(as_resend, true)
	PVP.update_unsent_results(2)
	equal(#sent, 4)
end)

test("results from a previous run are not sent into the next one", function()
	setup("pair")
	dofile("pvp_api/net.lua")
	lobby.disconnected = true
	PVP.net_route({ action = "failRound" })
	PVP.GAME = {}
	lobby.disconnected = false
	PVP.update_unsent_results(2)
	equal(#sent, 0)
end)

test("a ready that outlived its blind does not start the next one under a player still in it", function()
	setup("pair")
	local function starts()
		local n = 0
		for _, message in ipairs(sent) do
			if message.key == "pvp_start_blind" then n = n + 1 end
		end
		return n
	end
	-- b's Ready arrived after the blind it belonged to had started, so it stayed set.
	PVP.referee_on_ready_blind("b", 4, 1)
	PVP.referee_on_ready_blind("a", 4, 1)
	local check = last("pvp_ready_check")
	equal(starts(), 0)
	PVP.referee_on_ready_ack("a", check.nonce, true)
	PVP.referee_on_ready_ack("b", check.nonce, false) -- b is still inside the previous blind
	equal(starts(), 0)
	equal(PVP.REF.players.b.is_ready, false)
	equal(PVP.REF.players.a.is_ready, true)
	-- b readies for real; the blind starts once both confirm.
	PVP.referee_on_ready_blind("b", 4, 1)
	check = last("pvp_ready_check")
	PVP.referee_on_ready_ack("a", check.nonce, true)
	PVP.referee_on_ready_ack("b", check.nonce, true)
	equal(starts(), 1)
end)

test("a client that rejoined with no round of its own learns it from the referee and its hand counts", function()
	setup("pair")
	-- The relaunched client missed the start of the blind, so it has no round record.
	PVP.GAME.round_sync = nil
	sent = {}
	PVP.referee_on_player_reconnected("a")
	local state = last("pvp_round_state")
	equal(state.round_id, PVP.REF.round.id)
	PVP.receive_round_state("a", state)
	assert(PVP.GAME.round_sync, "the round was not adopted")
	equal(PVP.commit_round_report({ score = "100", handsLeft = 0 }), true)
	PVP.referee_on_play_hand("a", last("pvp_play_hand"))
	equal(PVP.Score.display(PVP.REF.players.a.score), PVP.Score.display("100"))
	equal(PVP.REF.players.a.hands_left, 0)
end)

test("a resolved round is not adopted by a client that rejoined", function()
	setup("pair")
	report("a", 1, 100, 0)
	report("b", 1, 200, 0)
	PVP.GAME.round_sync = nil
	sent = {}
	PVP.referee_on_player_reconnected("a")
	for _, message in ipairs(sent) do
		assert(message.key ~= "pvp_round_state", "a resolved round must not be pushed")
	end
end)
