-- luajit tests/unit/private_cocktail_test.lua
-- Two independent PvP clients; deliver the server's shallow metadata merge,
-- Ready broadcasts and game events explicitly so we can delay them.
local api = (os.getenv("MPAPI_DIR") or "../BalatroMultiplayerAPI") .. "/"
local function noop() end
local players = { { id = "a" }, { id = "b" } }
local patches, ready, starts = {}, {}, {}
local function client(id, preference, snapshot)
	local lobby = {
		is_host = id == "a", player_id = id, code = "ABCDE", type = "private", mod_id = "MultiplayerPvP",
		meta = {}, events = {},
	}
	function lobby:on(event, fn) self.events[event] = fn end
	function lobby:get_players() return players end
	function lobby:get_metadata(include_pending)
		if not (include_pending and self.is_host) then return self.meta end
		local merged = {}
		for k, v in pairs(self.meta) do merged[k] = v end
		for _, patch in ipairs(patches) do
			for k, v in pairs(patch) do merged[k] = v end
		end
		return merged
	end
	function lobby:can_reset_ready() return self.is_host end
	function lobby:set_gamemode_instance() end
	function lobby:is_game_started() return self.started end
	function lobby:set_metadata(patch)
		if self.offline then return false end
		patches[#patches + 1] = patch
		return true
	end
	function lobby:set_ready(value) ready[#ready + 1] = { id = id, value = value } end
	function lobby:start_game(opts, done) starts[#starts + 1] = done end

	local p = {
		id = lobby.mod_id, _pvp_kind = "private", _pvp_gamemode = lobby.is_host and "pvp_nemesis" or nil,
		LOBBY = { config = { back = "Red Deck" }, deck = {}, setting_choices = {}, is_host = lobby.is_host }, config = { cocktail = preference },
		RulesetKey = { ALMANAC = "ruleset_mp_almanac" }, DECK = { MAX_STAKE = 0 },
		PVP_GAMEMODES = {
			pvp_nemesis = { ruleset = "ruleset_mp_expanded", gamemode = "gamemode_mp_attrition" },
			pvp_royale = { ruleset = "ruleset_mp_expanded", gamemode = "gamemode_mp_attrition" },
		},
		UI = { UTILS = { overlay_message = noop } }, UTILS = { version_mismatches = function() return {} end },
		_pvp_action_helpers = { A = noop, relay = noop, note_host = noop },
		reset_game_states = noop, refresh_verified_lobby = noop, compute_verified_lobby = noop,
		reconcile_round = noop, referee_reset = noop, is_layer_active = noop,
	}
	local centers = {
		b_red = { order = 1, set = "Back", config = {} },
		b_blue = { order = 2, set = "Back", config = { hands = 1 } },
		b_black = { order = 3, set = "Back", config = { joker_slot = 1 } },
		b_abandoned = { order = 4, set = "Back", config = { no_faces = true } },
		b_mp_almanac = { set = "Back" }, j_test = { set = "Joker" },
		b_other = { set = "Back", mod = { id = "Other" } },
	}
	for i, key in ipairs({
		"b_zodiac", "b_painted", "b_mp_gradient", "b_yellow", "b_anaglyph", "b_plasma",
		"b_erratic", "b_checkered", "b_green", "b_mp_violet", "b_magic", "b_mp_orange",
		"b_mp_indigo", "b_mp_heidelberg",
	}) do
		centers[key] = { order = i + 4, set = "Back", config = {}, mod = key:match("^b_mp_") and p or nil }
	end
	local dictionary = dofile("localization/en-us.lua").misc.dictionary
	local env = setmetatable({
		PVP = p, G = { P_CENTERS = centers, FUNCS = { start_run = noop, exit_overlay_menu = noop }, CARD_W = 2, CARD_H = 3, STAGE = 1, STAGES = { RUN = 2 }, E_MANAGER = { add_event = noop } },
		MPAPI = {
			Party = { KIND = "party", is_party_lobby = function() return false end }, LobbyType = { PRIVATE = "private" },
			Rulesets = { ruleset_mp_almanac = { lobby_settings = { deck_mode = { locked = "select" } } } },
			GameModes = {}, get_current_lobby = function() return lobby end,
			LobbyEvent = setmetatable({}, { __index = function(_, k) return k end }),
			has_server_referee = function() return true end,
			resolve_ruleset_field = noop,
			refresh_current_view = noop, create_lobby_ui = noop, apply_default_modifiers = noop, modifiers_serialize = noop,
		},
		love = { timer = { getTime = function() return 1 end } },
		SMODS = { DrawStep = noop, Atlas = noop, Back = function(def)
			def.name, def.set = "Cocktail Deck", "Back"
			centers.b_mp_cocktail = def
		end },
		Back = {}, Controller = {}, mix_colours = noop,
		Card = setmetatable({}, { __call = function(_, _, _, _, _, _, center)
			return { center = center, states = { drag = {} }, hard_set_T = noop }
		end }),
		CardArea = setmetatable({}, { __call = function()
			return { cards = {}, align_cards = noop, emplace = function(self, card) self.cards[#self.cards + 1] = card end }
		end }),
		localize = function(key)
			if type(key) == "table" then return key.key end
			return assert(dictionary[key], key)
		end,
		create_option_cycle = function(args) return { config = args } end,
		create_UIBox_generic_options = function(args) return { nodes = args.contents } end,
		Event = noop, pseudoshuffle = noop, pseudoseed = noop, generate_starting_seed = noop,
	}, { __index = _G })
	for _, file in ipairs({
		api .. "api/lobby_flow.lua", "lib/_random.lua", "lib/lobby_settings.lua", "lib/matchmaking_policy.lua",
		"lib/spotlight_cocktails.lua", "ui/lobby/options/_widgets.lua", "ui/lobby/options/actions.lua",
		"ui/lobby/options/cocktail.lua", "ui/lobby/options/screen.lua", "overrides/run_start.lua",
		"objects/decks/ZZ_cocktail.lua", "pvp_api/flow.lua", "pvp_api/setup.lua", "pvp_api/lobby_bridge.lua",
		"pvp_api/actions/run_lifecycle.lua", "ui/lobby/_ready.lua",
	}) do
		assert(loadfile(file, "t", env))()
	end
	env.G.C = { UI = {} }
	env.G.UIT = { R = "row", C = "column", T = "text", B = "box" }
	env.MPAPI.ui_element = function(build)
		return { as_overlay = function() lobby.render = build end }
	end
	p.lobby.current_mode_parts = function() return {} end
	lobby.funcs = env.G.FUNCS
	-- What the open screen shows: controls and texts by key, and each drawn mix with its tile.
	function lobby:view()
		local controls = { mixes = {} }
		local function walk(node, button)
			local cfg = node.config or {}
			local key = cfg.button or cfg.opt_callback or cfg.text
			if key then controls[key] = cfg end
			button = cfg.button and cfg or button
			if cfg.object and cfg.object.cards then
				local keys = {}
				for i, card in ipairs(cfg.object.cards) do
					for k, center in pairs(centers) do
						if center == card.center then keys[i] = k end
					end
					assert(card.states.drag.can == false)
				end
				controls.mixes[#controls.mixes + 1] = { decks = table.concat(keys, ","), tile = button, cards = cfg.object.cards }
			end
			for _, child in pairs(node.nodes or {}) do walk(child, button) end
		end
		walk(self.render())
		return controls
	end
	function lobby:options()
		p.lobby_opts.state.cat = "decks"
		p.lobby_opts.open()
		return self:view()
	end
	function lobby:deck_mode(value)
		self.funcs.mp_pvp_opt_cycle({ cycle_config = { setting_key = "deck_mode", setting_values = { value } }, to_key = 1 })
	end
	env.G.FUNCS.mp_pvp_lobby_options = function() p.lobby_opts.open() end
	p.SETUP.continue = noop
	p.dispatch_action = function(action)
		assert(action == "startGame" and p.LOBBY.config.back == "Cocktail Deck")
		env.G.GAME = { pseudorandom = {}, modifiers = {}, selected_back = { effect = { config = {} } } }
		centers.b_mp_cocktail:apply()
		lobby.played = table.concat(env.G.GAME.modifiers.mp_cocktail, ",")
	end
	p.setup_lobby_mirror(lobby)
	lobby.meta = snapshot or {}
	lobby.events.CONNECTED()
	lobby.p, lobby.toggle = p, env.G.FUNCS.mp_pvp_toggle_ready
	return lobby
end

local a, b = client("a", "2000H"), client("b", "0200S")
local function deliver()
	local patch = assert(table.remove(patches, 1))
	for _, l in ipairs({ a, b }) do
		for k, v in pairs(patch) do l.meta[k] = v end
		l.events.METADATA_CHANGED(l.meta)
		l.events.METADATA_CHANGED(l.meta) -- Nakama sends METADATA and metadata_changed.
	end
	return patch
end
local function broadcast(expected)
	local event = assert(table.remove(ready, 1))
	assert(event.value == expected)
	for _, l in ipairs({ a, b }) do l.events.PLAYER_READY_CHANGED(event.id, event.value) end
end
local function play(host, guest, expected)
	guest.toggle()
	broadcast(true)
	assert(host.p.lobby.ready:is_ready(guest.player_id))
	host.p.pvp_start_match()
	assert(#starts == 1)
	assert(not host.p.clear_private_cocktail(), "edit raced an unconfirmed start")
	if host.meta.private_cocktail.fixed then
		assert(#patches == 0, "fixed start rerolled")
	else
		deliver()
	end
	for _, l in ipairs({ host, guest }) do
		l.started = true
		l.events.GAME_STARTED({ seed = "TEST" })
		assert(l.played == expected, l.player_id .. " applied " .. tostring(l.played))
	end
	table.remove(starts, 1)()
	assert(not host.p.clear_private_cocktail(), "edit during a game")
	deliver() -- run_lifecycle republishes the played deck.
	host.started, guest.started = false, false
end

a:set_metadata(a.p.pvp_lobby_metadata("pvp_nemesis", "private"))
deliver()
local velvet = { name = "Black Velvet", decks = { "b_abandoned", "b_blue", "b_black" } }
local expected = table.concat(velvet.decks, ",")
assert(not b.p.set_private_cocktail(velvet))
for _, kind in ipairs({ "casual", "ranked", "practice" }) do
	a.p._pvp_kind = kind
	assert(not a.p.set_private_cocktail(velvet))
end
a.p._pvp_kind = "private"
a.meta.kind = "party"
assert(not a.p.set_private_cocktail(velvet))
a.meta.kind = "private"
a.p.LOBBY.config.ruleset = "ruleset_mp_almanac"
assert(not a.p.set_private_cocktail(velvet))
a.p.LOBBY.config.ruleset = a.meta.ruleset
b.toggle()
broadcast(true)
for _, bad in ipairs({
	false, {}, { decks = {} }, { decks = { "b_red", "b_red" } }, { decks = { "b_missing" } },
	{ decks = { "b_mp_cocktail" } }, { decks = { "j_test" } }, { decks = { "b_mp_almanac" } }, { decks = { "b_other" } },
	{ decks = { "b_red", "b_blue", "b_black", "b_abandoned" } }, { decks = { "b_blue", [3] = "b_black" } },
	{ decks = { "b_blue", extra = true } }, { name = " ", decks = { "b_red" } }, { random = true, decks = { "b_blue" } },
}) do
	local ok, err = a.p.set_private_cocktail(bad)
	assert(not ok and err and #patches == 0 and a.p.lobby.ready:is_ready("b"))
end
assert(a.p.set_private_cocktail(velvet))
velvet.decks[1] = "b_red"
assert(not a.p.lobby.ready:is_ready("b"))
a.p.pvp_start_match()
assert(#starts == 0)
local patch = deliver()
assert(patch.deck == "Cocktail Deck" and patch.cocktail_recipe.name == "Black Velvet" and patch.deck_mode == "spotlight")
assert(not b.p.lobby.local_ready and #ready == 1)
a.events.PLAYER_READY_CHANGED("b", true) -- stale Ready crossing the edit
a.p.pvp_start_match()
assert(not a.p.lobby.ready:is_ready("b") and #starts == 0)
broadcast(false)
assert(not a.p.set_private_cocktail({ decks = { "b_missing" } }) and #patches == 0)
assert(not b.p.clear_private_cocktail())
play(a, b, expected)
play(a, b, expected)

-- A fresh joiner promoted before playing must be able to republish the pick.
b = client("b", "0200S", b.meta)
assert(b.p.cocktail_recipe().name == "Black Velvet" and #ready == 0)
a.is_host, b.is_host = false, true
a.events.HOST_CHANGED("b")
b.events.HOST_CHANGED("b")
b:set_metadata(b.p.pvp_lobby_metadata(b.p._pvp_gamemode, "private"))
assert(deliver().deck == "Cocktail Deck" and b.meta.queue_mode == "pvp_nemesis")
play(b, a, expected)
assert(b.p.clear_private_cocktail())
local cleared = deliver()
assert(cleared.cocktail_recipe == false and cleared.deck_mode == "select" and not a.p.cocktail_recipe() and not b.p.cocktail_recipe())
-- Spotlight gives back the deck it replaced; pick the Cocktail Deck for its ordinary rolls.
assert(cleared.deck == "Red Deck" and b.p.LOBBY.deck.back == "Red Deck")
broadcast(false)
b.funcs.start_run(nil, { deck = { name = "Cocktail Deck" }, stake = 1 })
assert(deliver().private_cocktail == nil)
play(b, a, "b_blue")
b.p.config.cocktail = "2000H"
play(b, a, "b_red")
assert(#patches == 0 and #ready == 0)
print("Private Cocktail: two clients, readiness, rematch, promotion and clear passed")

-- Exercise the rendered Deck Mode and gallery with no guest catalogue. Titles,
-- credits and dates aren't keys: gameplay always uses the ordered backs.
local expected_mixes = {
	["Twelve"] = "b_zodiac,b_painted,b_mp_gradient",
	["Bacon"] = "b_yellow,b_anaglyph,b_plasma",
	["Bean"] = "b_abandoned,b_erratic,b_checkered",
	["foggy"] = "b_green,b_plasma,b_mp_violet",
	["MasFlowers"] = "b_magic,b_painted,b_mp_orange",
	["StarToad1"] = "b_anaglyph,b_erratic,b_black",
	["AthurSamuraiRitterKönig"] = "b_mp_indigo,b_mp_violet,b_erratic",
	["JBlade"] = "b_red,b_blue,b_mp_orange",
	["oathkeep"] = "b_yellow,b_zodiac,b_mp_violet",
	["KozakBoris"] = "b_red,b_black,b_checkered",
	["BlockAttack"] = "b_painted,b_mp_violet,b_mp_orange",
	["ian"] = "b_abandoned,b_erratic,b_mp_indigo",
	["Fantom"] = "b_magic,b_abandoned,b_mp_orange",
	["Jake Balatro"] = "b_magic,b_mp_violet,b_mp_indigo",
	["Virtualized"] = "b_magic,b_zodiac,b_mp_heidelberg",
}
a.p.spotlight_cocktails = function() error("guest consulted its catalogue") end
local entries = b.p.spotlight_cocktails()
assert(#entries == 15 and entries[1].name == "Twelve's Cocktail" and entries[3].date == nil)

-- Deck Mode: Spotlight starts on the latest one and draws it for both players.
a.meta.private_cocktail, b.meta.private_cocktail = nil, nil
assert(#b:options().mixes == 0 and not b:view().mp_pvp_cocktail_gallery)
a:deck_mode("spotlight")
assert(#patches == 0, "guest changed the Deck Mode")
b:deck_mode("spotlight")
assert(b:options().mixes[1].decks == expected_mixes.Twelve, "the host waits for the echo")
deliver()
broadcast(false)
assert(a:options().mixes[1].decks == expected_mixes.Twelve and a:view()["Twelve's Cocktail"])
assert(not a:view().mp_pvp_cocktail_gallery)

local function gallery()
	b:options()
	b.funcs.mp_pvp_cocktail_gallery({ config = b:view().mp_pvp_cocktail_gallery })
	return b:view()
end
for i = #entries, 1, -1 do
	local entry = entries[i]
	local decks = assert(expected_mixes[entry.creator])
	expected_mixes[entry.creator] = nil
	local mix = gallery().mixes[i]
	assert(mix.decks == decks and mix.tile.button == "mp_pvp_pick_cocktail")
	a.funcs.mp_pvp_pick_cocktail({ config = mix.tile })
	assert(#patches == 0 and #ready == 0, "guest edited the mix")
	-- The cards sit on the tile, so they take its clicks.
	if i % 2 == 0 then mix.cards[1]:click() else b.funcs.mp_pvp_pick_cocktail({ config = mix.tile }) end
	local published = deliver().cocktail_recipe
	assert(published.name == (entry.name or entry.creator) and table.concat(published.decks, ",") == decks)
	assert(not published.creator and not published.date, "catalogue data leaked into the recipe")
	assert(b:view().mixes[1].decks == decks and a:options().mixes[1].decks == decks)
	broadcast(false)
	b.funcs.mp_pvp_pick_cocktail({ config = gallery().mixes[i].tile })
	assert(#patches == 0, "picking the current mix published it again")
	play(b, a, decks)
	if i == 1 then play(b, a, decks) end
end
assert(not next(expected_mixes))

-- Another Deck Mode ends it, going back finds it, and quick changes settle on the last.
b.funcs.mp_pvp_pick_cocktail({ config = gallery().mixes[5].tile })
deliver()
broadcast(false)
b:deck_mode("draft")
b:deck_mode("spotlight")
b:deck_mode("select")
b:deck_mode("spotlight")
b.p.pvp_start_match()
assert(#starts == 0 and #patches == 4)
for _ = 1, 4 do deliver() end
for _ = 1, 4 do broadcast(false) end
assert(b.meta.deck_mode == "spotlight" and b.meta.cocktail_recipe.name == "MasFlowers")
play(b, a, "b_magic,b_painted,b_mp_orange")

-- An edit that can't be sent leaves the lobby as it was.
b.offline = true
assert(not b.p.set_private_cocktail(velvet) and not b.p.clear_private_cocktail())
b:deck_mode("draft")
b.offline = false
assert(#patches == 0 and not b._pvp_cocktail_change and b.p.LOBBY.config.deck_mode == "spotlight")
assert(b:options().mixes[1].decks == "b_magic,b_painted,b_mp_orange")

-- A new game mode resets Ready on the server, which then refuses an Unready sent before
-- it. The edit doesn't wait for that one, and the mix carries over.
b.funcs.mp_pvp_pick_cocktail({ config = gallery().mixes[6].tile })
deliver()
assert(b._pvp_cocktail_change and b.p.set_private_lobby_mode("pvp_royale"))
table.remove(ready, 1)
patch = deliver()
assert(patch.queue_mode == "pvp_royale" and patch.deck_mode == "spotlight" and patch.private_cocktail == nil)
play(b, a, "b_anaglyph,b_erratic,b_black")

-- The run setup screen: a new stake keeps the mix, a new deck ends it.
b.funcs.start_run(nil, { deck = { name = "Cocktail Deck" }, stake = 3 })
patch = deliver()
assert(patch.stake == "3" and patch.deck_mode == "spotlight" and patch.private_cocktail == nil and #ready == 0)
b.funcs.start_run(nil, { deck = { name = "Blue Deck" }, stake = 3 })
patch = deliver()
assert(patch.deck == "Blue Deck" and patch.deck_mode == "select" and patch.cocktail_recipe == false)
broadcast(false)

-- A ruleset with its own deck ends it too.
b:deck_mode("spotlight")
deliver()
broadcast(false)
b.p.LOBBY.config.ruleset = "ruleset_mp_almanac"
b.p.resolve_current_lobby_settings()
b.p.publish_lobby_settings()
patch = deliver()
assert(patch.deck_mode == "select" and patch.private_cocktail.fixed == false and patch.deck == "Blue Deck")
broadcast(false)
assert(not b.p.set_private_cocktail(velvet) and #patches == 0 and #ready == 0)
print("Spotlight: selected and played all 15 mixes without a matching guest catalogue")
