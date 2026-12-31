-- Lobby create/join/start flow + lobby-access enum shared by private lobbies and
-- matchmaking (see queue.lua). All heavy lifting is in the API + PVP's run flow.

PVP.LobbyAccess = {
	PRIVATE = "private",
	PRACTICE = "practice",
	RANKED = "ranked",
	CASUAL = "casual",
	-- A Party lobby's metadata kind (pvp_api/party_lobby.lua). Its client kind stays PRIVATE.
	PARTY = MPAPI.Party.KIND,
	RANKED_PREFIX = "ranked:",
}

-- Private lobbies open on `private_ruleset` if the entry has one; everything
-- else plays `ruleset`. Only place that decides a default ruleset.
function PVP.default_ruleset(gamemode_key, kind)
	local def = PVP.PVP_GAMEMODES[gamemode_key] or PVP.PVP_GAMEMODES.pvp_nemesis
	if kind == PVP.LobbyAccess.PRIVATE and def.private_ruleset then
		return def.private_ruleset
	end
	return def.ruleset
end

-- Call when creating a lobby, before the first pvp_lobby_metadata().
-- That function keeps whatever's already in config (so a Lobby Options pick
-- survives re-broadcasts), which means a stale ruleset from the last lobby
-- sticks unless it's reset here.
function PVP.reset_ruleset_to_gamemode_default(gamemode_key, kind)
	local def = PVP.PVP_GAMEMODES[gamemode_key] or PVP.PVP_GAMEMODES.pvp_nemesis
	PVP.LOBBY.config.ruleset = PVP.default_ruleset(gamemode_key, kind)
	PVP.LOBBY.config.gamemode = def.gamemode
end

-- A Party is also private on the transport, but has no game of its own.
local function is_private_game_lobby(lobby)
	return lobby ~= nil
		and PVP._pvp_kind == PVP.LobbyAccess.PRIVATE
		and lobby.type == MPAPI.LobbyType.PRIVATE
		and not MPAPI.Party.is_party_lobby(lobby)
		and not lobby:is_game_started()
end

function PVP.can_edit_private_lobby()
	local lobby = MPAPI.get_current_lobby()
	return is_private_game_lobby(lobby) and lobby.is_host
end

-- Wait for the first snapshot; never act on controls from a replaced lobby.
function PVP.can_inspect_private_format(lobby)
	return lobby == PVP.CURRENT_LOBBY and lobby == MPAPI.get_current_lobby()
		and is_private_game_lobby(lobby) and PVP.LOBBY.config.queue_mode ~= nil
end

function PVP.can_switch_private_lobby_mode(lobby)
	return PVP.can_inspect_private_format(lobby) and lobby.is_host
		and lobby.can_reset_ready and lobby:can_reset_ready()
end

-- These are formats, not the content gamemode (Attrition for all four).
-- Small World is available as a ruleset, not as a fifth private format.
PVP.PRIVATE_LOBBY_MODES = { "pvp_nemesis", "pvp_royale", "pvp_manhunt", "pvp_teams" }

-- A listing limits new seats, not the underlying game's capacity. Never
-- evict a friend when advertising an existing lobby or changing its mode.
local listing_defaults = { pvp_nemesis = 2, pvp_royale = 16, pvp_manhunt = 8, pvp_teams = 4 }
function PVP.listing_limit(lobby, mode, ruleset)
	if ruleset == PVP.RulesetKey.ALMANAC then return 2 end
	return math.min(lobby.max_players, math.max(#lobby:get_players(), listing_defaults[mode] or lobby.max_players))
end

-- Shared by the pickers, metadata writes and match start. A lone host can
-- configure Almanac; the general start gate already requires an opponent.
function PVP.private_format_compatible(lobby, mode, ruleset)
	if ruleset ~= PVP.RulesetKey.ALMANAC then return true end
	if #lobby:get_players() > 2 then return false, "k_almanac_two_players" end
	if mode ~= PVP.GamemodeKey.PVP_NEMESIS then return false, "k_almanac_nemesis_required" end
	return true
end

-- Change the existing game in place, keeping the ruleset, deck and host's
-- pinned settings. The metadata echo follows the same path on every client.
function PVP.set_private_lobby_mode(mode)
	local lobby = MPAPI.get_current_lobby()
	local config = PVP.LOBBY.config
	if not PVP.can_switch_private_lobby_mode(lobby) or mode == config.queue_mode then return false end
	if not PVP.private_format_compatible(lobby, mode, config.ruleset) then return false end
	for _, key in ipairs(PVP.PRIVATE_LOBBY_MODES) do
		if mode == key then
			local meta = PVP.pvp_lobby_metadata(mode, PVP.LobbyAccess.PRIVATE)
			-- This pin belongs to the old format, not a future Manhunt.
			if config.manhunt then
				meta.setting_choices.manhunt_hunter_lives = nil
				PVP.resolve_lobby_settings(meta, meta.setting_choices, PVP.lobby_settings_policy(meta.ruleset))
			end
			if not lobby:set_metadata(meta, { reset_ready = true }) then return false end
			-- Everyone is unready on the server now, so no Cocktail edit waits for an
			-- Unready, which the server would refuse as older than this change.
			lobby._pvp_cocktail_change = nil
			PVP.mirror_lobby_metadata(lobby)
			return true
		end
	end
	return false
end

-- Host-authored shared lobby metadata. `gamemode`/`ruleset` are MPAPI's own content
-- keys (e.g. "gamemode_mp_attrition" / "ruleset_mp_balanced") so MPAPI.ApplyBans/
-- MPAPI.get_active_gamemode() resolve directly to the banned_*-bearing object, no
-- translation needed. `queue_mode` carries the separate API/queue/bridge key (e.g.
-- "pvp_nemesis") that the matchmaking taxonomy, ban_pick draft, and per-lobby
-- MPAPI.GameModes[...] instance (forfeit handling) still need.
--
-- ruleset/gamemode prefer the ALREADY-current PVP.LOBBY.config value over the
-- gamemode key's own default -- see PVP.reset_ruleset_to_gamemode_default above.
function PVP.pvp_lobby_metadata(gamemode_key, kind)
	local def = PVP.PVP_GAMEMODES[gamemode_key] or PVP.PVP_GAMEMODES.pvp_nemesis
	kind = kind or PVP.LobbyAccess.PRIVATE
	local meta = {
		cocktail_recipe = PVP.MatchmakingPolicy.cocktail_recipe(kind),
		gamemode = PVP.LOBBY.config.gamemode or def.gamemode,
		ruleset = PVP.LOBBY.config.ruleset or PVP.default_ruleset(gamemode_key, kind),
		queue_mode = gamemode_key,
		kind = kind,
		deck = PVP.LOBBY.config.back or "Red Deck",
		stake = tostring(PVP.LOBBY.config.stake or 1),
		starting_lives = PVP.LOBBY.config.starting_lives or 4,
		pvp_start_round = PVP.LOBBY.config.pvp_start_round or 2,
		manhunt_hunter_lives = PVP.LOBBY.config.manhunt_hunter_lives or 7,
		trap_cards = PVP.LOBBY.config.trap_cards == true,
	}
	-- A ruleset field, not a host setting: Almanac's layer turns it on (layers/almanac.lua).
	local ruleset_def = MPAPI.Rulesets and MPAPI.Rulesets[meta.ruleset]
	meta.shared_pvp_rules = (ruleset_def and ruleset_def.shared_pvp_rules) == true
	if kind == PVP.LobbyAccess.PRIVATE then
		-- Keep intent as well as effective values: a promoted guest must be able to
		-- release a lock without guessing what the previous host had picked.
		meta.setting_choices = {}
		for key, value in pairs(PVP.LOBBY.setting_choices or {}) do meta.setting_choices[key] = value end
		for _, key in ipairs(PVP.PRIVATE_OPTION_KEYS) do
			if meta[key] == nil then
				meta[key] = PVP.LOBBY.config[key]
			end
		end
		meta.deck_mode = PVP.LOBBY.config.deck_mode or PVP.DeckMode.SELECT
		meta.verified_lobby = PVP.compute_verified_lobby()
		local lobby = MPAPI.get_current_lobby and MPAPI.get_current_lobby()
		local before = lobby and lobby:get_metadata(true)
		if before and before.listed and (before.queue_mode ~= meta.queue_mode or
			(before.ruleset == PVP.RulesetKey.ALMANAC) ~= (meta.ruleset == PVP.RulesetKey.ALMANAC)) then
			meta.player_limit = PVP.listing_limit(lobby, meta.queue_mode, meta.ruleset)
		end
	end
	return meta
end

-- How a private lobby picks its deck: the host chooses one, the players run the Draft,
-- or everyone plays the Spotlight Cocktail the host picked.
PVP.DeckMode = { SELECT = "select", DRAFT = "draft", SPOTLIGHT = "spotlight" }

-- Lobby config fields a private lobby's host can set, carried in the lobby metadata:
-- every key the lobby settings schema writes (lib/lobby_settings.lua).
PVP.PRIVATE_OPTION_KEYS = PVP.lobby_settings_config_keys()

-- The lobby's fixed Cocktail as last written: { fixed, revision, mix, back }. The host
-- reads its own unechoed edit. `mix` outlives leaving Spotlight, so going back finds the
-- same Cocktail; `back` is the deck Spotlight replaced.
local function cocktail_policy(lobby)
	return (lobby:get_metadata(true) or {}).private_cocktail or { revision = 0 }
end

-- The Cocktail every player plays in Spotlight; nil in the other Deck Modes. A normal
-- private roll also leaves a cocktail_recipe in the metadata, but that is a past result.
function PVP.spotlight_mix()
	local lobby = MPAPI.get_current_lobby()
	local policy = lobby and cocktail_policy(lobby)
	return policy and policy.fixed and policy.mix or nil
end

-- Deck Mode decides whether the mix is fixed. Returns the metadata that brings the mix in
-- line with it, or nil when nothing moves. `mix` replaces the current one.
local function cocktail_patch(lobby, mix)
	local config, old = PVP.LOBBY.config, cocktail_policy(lobby)
	local on = config.deck_mode == PVP.DeckMode.SPOTLIGHT
	if on == (old.fixed == true) and not mix then return nil end
	if PVP._pvp_kind ~= PVP.LobbyAccess.PRIVATE or not MPAPI.has_server_referee(lobby) then return nil end

	local cocktail = G.P_CENTERS.b_mp_cocktail.name
	local new = { fixed = on, revision = old.revision + 1, mix = mix or old.mix }
	if on then
		if not new.mix then
			local latest = PVP.spotlight_cocktails()[1]
			new.mix = { name = latest.name or latest.creator, decks = latest.decks }
		end
		new.back = old.fixed and old.back or config.back
		config.back = cocktail
	elseif config.back == cocktail and old.back then
		config.back = old.back
	end
	return { private_cocktail = new, cocktail_recipe = on and new.mix or false }
end

-- Host: publish the lobby's settings, and the fixed Cocktail when Deck Mode moved it.
-- One write, so no client sees one without the other. When it can't be sent, returns
-- false and puts the lobby's settings back.
function PVP.publish_lobby_settings(mix)
	local lobby = MPAPI.get_current_lobby()
	if not (lobby and lobby.is_host) then return false end
	local patch = cocktail_patch(lobby, mix)
	local meta = PVP.pvp_lobby_metadata(PVP._pvp_gamemode, PVP._pvp_kind)
	for key, value in pairs(patch or {}) do meta[key] = value end
	if lobby:set_metadata(meta) == false then
		PVP.mirror_lobby_metadata(lobby)
		return false
	end
	if patch then
		-- Not the server's atomic Ready reset: that one marks a mode change, which also
		-- drops everyone's team. Don't accept an old Ready while this patch and the
		-- guests' Unready cross.
		lobby._pvp_cocktail_change = { revision = patch.private_cocktail.revision }
		PVP.reset_ready_state()
	end
	return true
end

-- Whether the host can pick a Spotlight Cocktail now, else false and why not.
function PVP.can_pick_cocktail()
	local lobby = MPAPI.get_current_lobby()
	if not (lobby and lobby.is_host and lobby.mod_id == PVP.id and lobby.code and MPAPI.has_server_referee(lobby)) then
		return false, "Only the host of a connected PvP lobby can change its Cocktail."
	end
	-- Require the host-authored lobby kind to agree before writing.
	if not PVP.can_edit_private_lobby() or (lobby:get_metadata(true) or {}).kind ~= PVP.LobbyAccess.PRIVATE
		or lobby.group_queue or lobby._pvp_start_pending then
		return false, "Only the host of an idle private PvP lobby can change its Cocktail."
	end
	if PVP.lobby_setting_locked(PVP.lobby_setting("deck_mode"), PVP.lobby_settings_policy(PVP.LOBBY.config.ruleset)) then
		return false, "This ruleset picks its own deck."
	end
	return true
end

local function choose_deck_mode(mode, mix)
	PVP.LOBBY.setting_choices.deck_mode = mode
	PVP.resolve_current_lobby_settings()
	if PVP.publish_lobby_settings(mix) then return true end
	return false, "The lobby is not connected."
end

-- Host: publish the deck and stake picked in the run setup screen. Another deck ends
-- Spotlight; the Cocktail Deck keeps it, so the stake can change under the same mix.
function PVP.publish_deck_pick()
	local config = PVP.LOBBY.config
	if config.deck_mode == PVP.DeckMode.SPOTLIGHT and config.back ~= G.P_CENTERS.b_mp_cocktail.name then
		choose_deck_mode(PVP.DeckMode.SELECT)
	else
		PVP.publish_lobby_settings()
	end
end

function PVP.set_private_cocktail(recipe)
	local mix, err = PVP.validate_cocktail_recipe(recipe, true)
	if not mix then return false, err end
	local ok, reason = PVP.can_pick_cocktail()
	if not ok then return false, reason end
	return choose_deck_mode(PVP.DeckMode.SPOTLIGHT, mix)
end

function PVP.clear_private_cocktail()
	local ok, reason = PVP.can_pick_cocktail()
	if not ok then return false, reason end
	if PVP.LOBBY.config.deck_mode ~= PVP.DeckMode.SPOTLIGHT then return true end
	return choose_deck_mode(PVP.DeckMode.SELECT)
end

function PVP.pvp_create_private_lobby(gamemode_key)
	gamemode_key = gamemode_key or PVP.GamemodeKey.PVP_NEMESIS
	-- Reject an unregistered gamemode key up front instead of silently
	-- degrading: PVP.reset_ruleset_to_gamemode_default/pvp_lobby_metadata
	-- both quietly fall back to the nemesis ruleset's config for an
	-- unknown key, but PVP._pvp_gamemode itself keeps the bogus literal
	-- string -- so round.lua's reset_blinds (PVP.Gamemodes[gamemode_key])
	-- never finds a match and the nemesis/PvP boss blind mechanism never
	-- engages for the whole match, with no error shown to either player.
	-- Confirmed live with "pvp_standard" (not a real key -- valid ones are
	-- pvp_nemesis/smallworld/royale/manhunt/teams/experimental): the match
	-- proceeded normally through a full ante with
	-- zero PvP scoring/lives, indistinguishable from a working match until
	-- someone noticed nothing PvP-shaped ever happened.
	if not PVP.PVP_GAMEMODES[gamemode_key] then
		sendWarnMessage("pvp_create_private_lobby: unknown gamemode key '" .. tostring(gamemode_key) .. "'", "MULTIPLAYER")
		return
	end
	-- Block creating a lobby while in matchmaking. The replay re-enters THIS
	-- function (not MPAPI.create_lobby) so "Leave Queue & Continue" runs the full
	-- setup -- setup_lobby_mirror + the CONNECTED UI transition below. Replaying
	-- the API primitive would allocate the lobby server-side but leave the client
	-- stranded on the menu.
	if MPAPI.matchmaking.guard_queued(function() return PVP.pvp_create_private_lobby(gamemode_key) end) then
		return
	end
	local gm = MPAPI.GameModes[gamemode_key]
	local max_p = (gm and gm.get_max_players and gm:get_max_players(MPAPI.LobbyType and MPAPI.LobbyType.PRIVATE or "private")) or 2
	local lobby = MPAPI.create_lobby(PVP.id, { max_players = max_p })
	if not lobby then
		sendWarnMessage("pvp_create_private_lobby: failed to create lobby", "MULTIPLAYER")
		return
	end
	PVP._pvp_kind = PVP.LobbyAccess.PRIVATE
	PVP._pvp_gamemode = gamemode_key
	PVP.reset_ruleset_to_gamemode_default(gamemode_key, PVP.LobbyAccess.PRIVATE)
	PVP.setup_lobby_mirror(lobby)
	PVP.set_lobby_exit_page(lobby, "pvp_main_menu")
	lobby:on(MPAPI.LobbyEvent.CONNECTED, function()
		if lobby.is_host then
			lobby:set_metadata(PVP.pvp_lobby_metadata(gamemode_key, PVP.LobbyAccess.PRIVATE))
		end
		if love and love.system and love.system.setClipboardText then
			pcall(love.system.setClipboardText, lobby.code)
		end
		MPAPI.refresh_current_view()
	end)
end

-- (Ready system + lobby button handlers live in ui/pvp_lobby.lua.)

-- "Leave Queue & Continue" must replay the whole join, including the mirror.
local function join_private(join, target)
	if MPAPI.matchmaking.guard_queued(function() return join_private(join, target) end) then return end
	local lobby = join(PVP.id, target)
	if not lobby then
		sendWarnMessage("pvp_join_lobby: failed to join", "MULTIPLAYER")
		return
	end
	PVP._pvp_kind = PVP.LobbyAccess.PRIVATE
	PVP.setup_lobby_mirror(lobby)
	PVP.set_lobby_exit_page(lobby, "pvp_main_menu")
end

function PVP.pvp_join_lobby(code)
	if not code or code == "" then return end
	join_private(MPAPI.join_lobby, (tostring(code):gsub("%s", "")))
end

function PVP.pvp_join_listing(listing)
	join_private(MPAPI.join_listed_lobby, listing)
end

-- Where the player lands when `lobby` closes, also after a run it closed during
-- (MPAPI.set_lobby_exit_page): instead of the PvP main menu, or Balatro's own
-- menu after a run. With an MPAPI that has no exit pages, nothing changes.
function PVP.set_lobby_exit_page(lobby, page, params)
	if lobby and MPAPI.set_lobby_exit_page then
		MPAPI.set_lobby_exit_page(lobby, page, params)
	end
end

-- Host-only: attach a per-run gamemode instance (for forfeit handling + the API's
-- inert blind hooks) then trigger PVP's run-start, which broadcasts pvp_start_game.
function PVP.pvp_start_match()
	local lobby = MPAPI.get_current_lobby()
	if not lobby or not lobby.is_host then
		return
	end
	if #lobby:get_players() < 2 then
		PVP.UI.UTILS.overlay_message("Waiting for an opponent...")
		return
	end
	if PVP._pvp_kind == PVP.LobbyAccess.PRIVATE and not PVP.can_start_private_game(lobby) then return end
	local meta = lobby:get_metadata() or {}
	local queue_mode = meta.queue_mode or PVP._pvp_gamemode or PVP.GamemodeKey.PVP_NEMESIS
	local ruleset = PVP.LOBBY.config.ruleset
	local compatible, reason = PVP.private_format_compatible(lobby, queue_mode, ruleset)
	if not compatible then
		PVP.UI.UTILS.overlay_message(localize(reason))
		return
	end
	if ruleset == PVP.RulesetKey.ALMANAC then
		if
			not PVP.SHARED_RULES.supported(lobby)
			or not (lobby.server_features and lobby.server_features.almanac_draft == 1)
		then
			PVP.UI.UTILS.overlay_message(localize("k_almanac_server_required"))
			return
		end
		local stake_keys = {}
		for i, stake in ipairs(G.P_CENTER_POOLS.Stake or {}) do
			stake_keys[i] = stake.key
		end
		local supported = pcall(PVP.DRAFT.almanac_board, stake_keys, {
			max_stake = PVP.DECK.MAX_STAKE,
			rng = function()
				return 1
			end, -- Validate the catalogue without consuming the draft RNG.
		})
		if not supported then
			PVP.UI.UTILS.overlay_message(localize("k_almanac_stakes_required"))
			return
		end
	end
	local mismatches = PVP.UTILS.version_mismatches()
	if #mismatches > 0 then
		PVP.UI.UTILS.overlay_message(PVP.VersionGate.message(mismatches[1]))
		return
	end
	local private = PVP._pvp_kind == PVP.LobbyAccess.PRIVATE
	local fixed = private and meta.private_cocktail and meta.private_cocktail.fixed
	if private and lobby._pvp_cocktail_change then
		PVP.UI.UTILS.overlay_message("Waiting for players to receive the Cocktail change.")
		return
	end
	if fixed then
		local mix, err = PVP.validate_cocktail_recipe(meta.cocktail_recipe, true)
		if not mix then
			PVP.UI.UTILS.overlay_message(err)
			return
		end
	end
	local gm_def = MPAPI.GameModes[queue_mode]
	if gm_def and gm_def.new_instance then
		lobby:set_gamemode_instance(gm_def:new_instance())
	end
	-- A fixed mix is already published. Otherwise roll the host's preferences
	-- fresh each game; false clears the last roll if the host picks no decks.
	if private and not fixed then
		lobby:set_metadata({ cocktail_recipe = PVP.roll_cocktail_recipe() or false })
	end
	-- A Ranked or Casual lobby set to a random Cocktail rolls a new one for each
	-- game after its first (lib/matchmaking_policy.lua).
	local next_recipe = PVP.MatchmakingPolicy.next_game_cocktail(PVP._pvp_kind)
	if next_recipe then
		lobby:set_metadata({ cocktail_recipe = next_recipe })
	end
	if MPAPI.has_server_referee(lobby) then
		-- The server checks who's ready and picks the seed; everyone starts off
		-- GAME_STARTED (pvp_api/lobby_bridge.lua), where referee_reset runs host-side.
		if private then lobby._pvp_start_pending = true end
		lobby:start_game({
			stake = tonumber(PVP.LOBBY.deck.stake or PVP.LOBBY.config.stake or 1),
			options = { queue_mode = queue_mode },
		}, function(err)
			lobby._pvp_start_pending = nil
			if err and PVP.VersionGate.is_server_refusal(err) then
				PVP.UI.UTILS.overlay_message(PVP.VersionGate.refused_message())
			elseif err then
				PVP.UI.UTILS.overlay_message(localize({ type = "variable", key = "k_start_refused", vars = { tostring(err) } }))
			end
		end)
		return
	end
	-- referee_reset runs host-side inside the pvp_start_game handler (loopback).
	PVP.ACTIONS.start_game()
end

-- The single leave-lobby path (the legacy G.FUNCS.lobby_leave was folded in here).
-- Leaves the API lobby, ends the PvP session (lib/session.lua; also reached through
-- the lobby's own teardown, which for a server lobby lands only once the leave
-- round-trip returns) and returns to the menu. Callers: the lobby view, the
-- shortcuts menu, the end screen, and the join-failure bailout.
function PVP.pvp_leave_lobby()
	local lobby = MPAPI.get_current_lobby()
	if lobby then
		-- Mid-match leave: send the roster before the leave completes, so the
		-- others still see this player's jokers on their end screen. The leave
		-- waits for the roster to be relayed: it would otherwise reach the
		-- server first and the roster would be dropped.
		if G.STAGE == G.STAGES.RUN and PVP._match_players and PVP.GAME and PVP.GAME.lives then
			PVP.report_roster_result(function()
				lobby:leave()
			end)
		else
			lobby:leave()
		end
	end
	PVP.end_session()
	PVP._version_mismatch_shown = false
	if G.STATE ~= G.STATES.MENU then
		G.STATE = G.STATES.MENU
	end
	if PVP.UI and PVP.UI.update_connection_status then
		PVP.UI.update_connection_status()
	end
end

-- Create-lobby click (main menu) opens the gamemode picker; its buttons call
-- PVP.pvp_create_private_lobby(...) directly. Handler defined in
-- ui/pvp_main_menu.lua, colocated with its overlay (join/ready/start/leave
-- handlers live in the menu + lobby UI files the same way).
