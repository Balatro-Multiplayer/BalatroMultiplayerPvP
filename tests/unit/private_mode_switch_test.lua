-- MPAPI_DIR=/path/to/BalatroMultiplayerAPI luajit tests/unit/private_mode_switch_test.lua
-- Separate host and guest Lua environments. Use real MPAPI lobby objects,
-- events, snapshots and trackers; deliver the wire messages explicitly.
local api = (os.getenv("MPAPI_DIR") or "../BalatroMultiplayerAPI") .. "/"
local function noop() end
local function client(id, metadata, revision)
	local lobby
	local writes, actions = {}, {}
	local server_revision = revision or 0
	local mp = {
		_internal = {}, ActionTypes = {}, ActionType = { obj_buffer = {} }, GameModes = {},
		load_mpapi_file = noop, on_winner_declared = noop, create_lobby_ui = noop,
		get_current_lobby = function() return lobby end,
		networking = { nakama_lobby = {
			ClientOp = { SET_METADATA = 3 }, set_grace_seconds = noop,
			send = function(op, data)
				assert(op == 3)
				if data.resetReady then server_revision = server_revision + 1 end
				writes[#writes + 1] = {
					type = "metadata_changed", data = data.metadata,
					writeId = data.writeId, readyRevision = server_revision,
				}
				return true
			end,
		} },
		sendWarnMessage = error, refresh_current_view = noop, plain_letters = tostring,
		apply_default_modifiers = noop, modifiers_serialize = noop, add_modifier = noop,
	}
	setmetatable(mp.ActionType, { __call = function(_, def) mp.ActionTypes[def.key] = def end })
	mp.GameMode = function(def)
		def.new_instance = function() return { key = def.key } end
		mp.GameModes[def.key] = def
	end
	local p = {
		id = "MultiplayerPvP", GAME = {}, LOBBY = { config = {}, deck = {} },
		UTILS = { version_mismatches = function() return {} end },
		SETUP = { apply_results = noop, continue = noop, on_changed = noop },
		MatchmakingPolicy = { cocktail_recipe = noop, next_game_cocktail = noop },
		roll_cocktail_recipe = noop, compute_verified_lobby = function() return false end,
		refresh_verified_lobby = noop, reset_game_states = noop, reconcile_round = noop,
	}
	local env = setmetatable({
		PVP = p, MPAPI = mp, G = { FUNCS = {}, STAGE = 1, STAGES = { RUN = 2 } },
		love = { timer = { getTime = function() return 0 end } },
	}, { __index = _G })
	local function load(path) assert(loadfile(path, "t", env))() end
	for _, path in ipairs({
		"domain/lobby_event", "domain/lobby_type", "api/lobby/state", "api/lobby/events",
		"api/lobby/ready", "api/lobby/nakama", "api/lobby_flow", "api/action/builtin", "api/matchmaking/group/party",
	}) do load(api .. path .. ".lua") end
	for _, path in ipairs({
		"rulesets/_rulesets", "lib/lobby_settings", "pvp_api/gamemodes", "pvp_api/flow",
		"pvp_api/lobby_bridge", "pvp_api/actions/_helpers", "pvp_api/actions/team_manhunt",
		"ui/lobby/_ready", "ui/lobby/options/_widgets", "ui/lobby/options/actions",
	}) do load(path .. ".lua") end
	p.lobby_opts.refresh = noop
	local L = mp._internal.lobby
	lobby = L.create_object({ mod_id = p.id, player_id = id, nakama = true })
	function lobby:action(action)
		return {
			callback = function(self) return self end,
			send = function(_, _, params) actions[#actions + 1] = { key = action.key, params = params } end,
			broadcast = function(_, params) actions[#actions + 1] = { key = action.key, params = params } end,
		}
	end
	local function snapshot(meta, revision, announce)
		server_revision = revision
		L.apply_snapshot(lobby, {
			code = "ABC123", hostId = "host", metadata = meta,
			readyRevision = revision, serverFeatures = { metadata_ready = 1 },
			players = { { id = "host" }, { id = "guest" } },
		}, announce)
	end
	snapshot(metadata, server_revision, false)
	p._pvp_kind = "private"
	p.setup_lobby_mirror(lobby)
	return {
		p = p, mp = mp, lobby = lobby, config = p.LOBBY.config, writes = writes, actions = actions,
		snapshot = snapshot, switch = p.set_private_lobby_mode,
		receive = function(event) L.apply_event(lobby, event) end,
		ready = function(player, revision)
			mp.ActionTypes.mpapi_ready.on_receive(nil, nil, {
				playerId = player, ready = true, readyRevision = revision or lobby.ready_revision,
			})
		end,
		cycle = function(dir)
			env.G.FUNCS.mp_pvp_opt_format({ config = { ref_table = { lobby = lobby, field = "ruleset", dir = dir } } })
		end,
	}
end

local initial = {
	kind = "private", queue_mode = "pvp_nemesis", ruleset = "ruleset_mp_vanilla",
	setting_choices = { starting_lives = 6, timer = false }, deck = "Blue Deck", stake = "3",
}
local host, guest = client("host", initial), client("guest", initial)
local h, g = host.p, guest.p
assert(not guest.switch("pvp_teams"))
assert(not host.switch("pvp_nemesis") and not host.switch("pvp_smallworld") and not host.switch("unknown"))
for _, kind in ipairs({ "casual", "ranked", "practice" }) do
	h._pvp_kind = kind
	assert(not host.switch("pvp_teams"))
end
h._pvp_kind = "private"
host.mp.Party.created = host.lobby
assert(not host.switch("pvp_teams"))
host.mp.Party.created = nil
host.lobby._game.started = {}
assert(not host.switch("pvp_teams"))
host.lobby._game.started = nil
host.lobby.type = "public"
assert(not host.switch("pvp_teams"))
host.lobby.type = "private"
host.lobby.server_features = {}
assert(not host.switch("pvp_teams"))
host.lobby.server_features.metadata_ready = 1
assert(#host.writes == 0 and #guest.writes == 0)
local crowded = { get_players = function() return { {}, {}, {} } end }
assert(not h.private_format_compatible(crowded, "pvp_nemesis", h.RulesetKey.ALMANAC))

-- An edit invalidates readiness on both sides, exactly once, not on every echo.
host.ready("guest")
guest.ready("guest")
g.lobby.local_ready = true
host.lobby:set_gamemode_instance({ key = "pvp_nemesis" })
assert(h.lobby.ready:is_ready("guest") and host.switch("pvp_teams"))
assert(not h.lobby.ready:is_ready("guest") and not host.lobby:get_gamemode_instance())
assert(host.config.team_based and not host.config.nemesis_pairing)
local teams = host.writes[1].data
assert(teams.queue_mode == "pvp_teams" and teams.ruleset == initial.ruleset and teams.gamemode == "gamemode_mp_attrition")
assert(teams.starting_lives == 6 and not teams.timer and teams.deck == "Blue Deck" and teams.stake == "3")
local rejoined = client("guest", teams, 1)
assert(rejoined.config.team_based and #rejoined.actions == 0)
h.pvp_start_match()
assert(#host.actions == 0, "started before the new format echoed")
host.receive(host.writes[1])
assert(host.lobby.ready_revision == 1)
host.ready("guest", 0)
assert(not h.can_start_private_game(host.lobby), "an old Ready bypassed the switch")
guest.receive(host.writes[1])
assert(guest.config.team_based and not g.lobby.local_ready and g._pvp_gamemode == "pvp_teams")
assert(#guest.actions == 0, "the guest should not have to withdraw readiness")
guest.lobby:set_ready(true)
assert(guest.actions[1].params.readyRevision == 1)
host.ready("guest")
assert(h.can_start_private_game(host.lobby))
g.pvp_set_team("B")
local pick = guest.actions[2].params
local function receive_pick(params)
	guest.mp.ActionTypes.pvp_set_team.on_receive(nil, "guest", params)
end
receive_pick(pick)
g.lobby.local_ready = true
guest.receive(host.writes[1])
assert(g.LOBBY.team_id == "B" and g.lobby.local_ready and #guest.actions == 2)

-- Two rapid writes, including the duplicate metadata event for the first.
assert(host.switch("pvp_manhunt"))
h.LOBBY.setting_choices.manhunt_hunter_lives = 12
assert(host.switch("pvp_royale"))
local hunt, royale = host.writes[2], host.writes[3]
host.receive(hunt)
host.receive(hunt)
assert(h._pvp_gamemode == "pvp_royale" and not host.config.manhunt)
host.receive(royale)
assert(not royale.data.setting_choices.manhunt_hunter_lives and royale.data.manhunt_hunter_lives == 7)
guest.receive(hunt)
assert(guest.config.manhunt and not guest.config.team_based and not g.LOBBY.team_id and not next(g.LOBBY.roster))
receive_pick(pick)
assert(not g.LOBBY.team_id)
guest.receive(royale)
assert(not guest.config.manhunt and not guest.config.team_based and not guest.config.nemesis_pairing)

-- Reconnecting after leaving and returning to the same mode must lose the old team.
assert(host.switch("pvp_teams"))
local again = host.writes[4]
guest.receive(again)
receive_pick(pick)
assert(not g.LOBBY.team_id, "stale team action survived a round trip")
g.LOBBY.team_id, g.LOBBY.roster.guest = "B", "B"
assert(host.switch("pvp_manhunt") and host.switch("pvp_teams"))
guest.snapshot(host.writes[6].data, host.writes[6].readyRevision, true)
assert(not g.LOBBY.team_id and not next(g.LOBBY.roster))

-- A promoted guest republishes the mirrored mode, then starts the new format.
guest.ready("host")
guest.mp._internal.lobby.apply_event(guest.lobby, { type = "host_changed", playerId = "guest" })
assert(g.can_start_private_game(guest.lobby))
guest.cycle(2) -- Vanilla -> Expanded
local promoted = guest.writes[1].data
assert(promoted.queue_mode == "pvp_teams" and promoted.ruleset == g.RulesetKey.EXPANDED)
assert(promoted.deck == "Blue Deck" and promoted.stake == "3")
guest.receive(guest.writes[1])
guest.cycle(1) -- Teams skips Almanac
assert(guest.config.ruleset == g.RulesetKey.SMALLWORLD)
guest.receive(guest.writes[2])
assert(guest.switch("pvp_nemesis"))
guest.receive(guest.writes[3])
assert(guest.config.nemesis_pairing and not guest.config.team_based)
guest.cycle(-1)
assert(guest.config.ruleset == g.RulesetKey.ALMANAC and not guest.switch("pvp_manhunt"))
guest.receive(guest.writes[4])
guest.cycle(-1)
guest.receive(guest.writes[5])
assert(guest.switch("pvp_manhunt"))
guest.receive(guest.writes[6])
assert(guest.config.manhunt_hunter_lives == 7 and guest.config.starting_lives == 6 and not guest.config.timer)
g.pvp_start_match()
assert(guest.actions[#guest.actions].key ~= "mpapi_start_game", "started without fresh readiness")
guest.ready("host")
g.pvp_start_match()
local start = guest.actions[#guest.actions]
assert(start.key == "mpapi_start_game" and start.params.options.queue_mode == "pvp_manhunt")
assert(start.params.readyRevision == 8)
assert(guest.lobby:get_gamemode_instance().key == "pvp_manhunt" and guest.lobby.code == "ABC123")
print("ok   private mode switching, ready reset, echoes, reconnect, promotion and start")
