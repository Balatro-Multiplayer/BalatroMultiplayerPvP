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
	function lobby:get_metadata() return self.meta end
	function lobby:is_game_started() return self.started end
	function lobby:set_metadata(patch) patches[#patches + 1] = patch end
	function lobby:set_ready(value) ready[#ready + 1] = { id = id, value = value } end
	function lobby:start_game(opts, done) starts[#starts + 1] = done end

	local p = {
		id = lobby.mod_id, _pvp_kind = "private", _pvp_gamemode = lobby.is_host and "pvp_nemesis" or nil,
		LOBBY = { config = {}, deck = {} }, config = { cocktail = preference },
		PVP_GAMEMODES = { pvp_nemesis = { ruleset = "ruleset_mp_expanded", gamemode = "gamemode_mp_attrition" } },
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
		PVP = p, G = { P_CENTERS = centers, FUNCS = {}, STAGE = 1, STAGES = { RUN = 2 }, E_MANAGER = { add_event = noop } },
		MPAPI = {
			Party = { KIND = "party", is_party_lobby = function() return false end },
			LobbyType = { PRIVATE = "private" }, Rulesets = {},
			GameModes = {}, get_current_lobby = function() return lobby end,
			LobbyEvent = setmetatable({}, { __index = function(_, k) return k end }),
			has_server_referee = function() return true end,
			resolve_ruleset_field = function(ruleset, key)
				if ruleset == "ruleset_mp_almanac" and key == "required_back" then return "b_mp_almanac" end
			end,
			refresh_current_view = noop, create_lobby_ui = noop, apply_default_modifiers = noop, modifiers_serialize = noop,
		},
		love = { timer = { getTime = function() return 1 end } },
		SMODS = { DrawStep = noop, Atlas = noop, Back = function(def)
			def.name, def.set = "Cocktail Deck", "Back"
			centers.b_mp_cocktail = def
		end },
		Card = {}, Back = {}, CardArea = {}, Controller = {},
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
		"lib/spotlight_cocktails.lua", "ui/lobby/options/_widgets.lua", "ui/lobby/options/cocktail.lua",
		"ui/lobby/options/screen.lua",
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
	p.RulesetKey = { ALMANAC = "ruleset_mp_almanac" }
	lobby.funcs = env.G.FUNCS
	function lobby:options()
		if not self.render then
			p.lobby_opts.state.cat = "decks"
			p.lobby_opts.open()
		end
		local controls = {}
		local function walk(node)
			local cfg = node.config or {}
			local key = cfg.button or cfg.opt_callback or cfg.text
			if key then controls[key] = cfg end
			for _, child in ipairs(node.nodes or {}) do walk(child) end
		end
		walk(self.render())
		return controls
	end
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
a.p.LOBBY.config.different_decks = true
assert(not a.p.set_private_cocktail(velvet))
a.p.LOBBY.config.different_decks = false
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
assert(not a.p.lobby.ready:is_ready("b") and not a.p.clear_private_cocktail())
a.p.pvp_start_match()
assert(#starts == 0)
local patch = deliver()
assert(patch.deck == "Cocktail Deck" and patch.cocktail_recipe.name == "Black Velvet")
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
b.p.LOBBY.config.deck_mode = "draft"
b.p.pvp_start_match()
assert(#starts == 0 and #patches == 0, "a fixed mix silently became a draft")
b.p.LOBBY.config.deck_mode = "select"
play(b, a, expected)
assert(b.p.clear_private_cocktail())
assert(deliver().cocktail_recipe == false and not a.p.cocktail_recipe() and not b.p.cocktail_recipe())
broadcast(false)
play(b, a, "b_blue")
b.p.config.cocktail = "2000H"
play(b, a, "b_red")
assert(#patches == 0 and #ready == 0)
print("Private Cocktail: two clients, readiness, rematch, promotion and clear passed")

-- Exercise the rendered Decks & Seed picker with no guest catalogue. Titles,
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
assert(#entries == 15 and entries[1].name == "Twelve’s Cocktail" and entries[3].date == nil)
assert(not a:options().mp_pvp_browse_cocktail)
for i, entry in ipairs(entries) do
	local decks = assert(expected_mixes[entry.creator])
	expected_mixes[entry.creator] = nil
	local cycle = assert(b:options().mp_pvp_browse_cocktail)
	b.funcs.mp_pvp_browse_cocktail({ cycle_config = cycle, to_key = i })
	local view = b:options()
	assert(view.mp_pvp_browse_cocktail.current_option == i and view[decks:gsub(",", " + ")])
	assert(#patches == 0 and #ready == 0, "browsing published an edit")
	local use = { config = assert(view.mp_pvp_use_cocktail) }
	a.funcs.mp_pvp_use_cocktail(use)
	assert(#patches == 0, "guest edited the mix")
	b.funcs.mp_pvp_use_cocktail(use)
	local published = deliver().cocktail_recipe
	assert(published.name == (entry.name or entry.creator) and table.concat(published.decks, ",") == decks)
	assert(not published.creator and not published.date, "catalogue data leaked into the recipe")
	local guest = a:options()
	assert(guest[decks:gsub(",", " + ")] and not guest.mp_pvp_clear_cocktail and not guest.mp_pvp_use_cocktail)
	b.funcs.mp_pvp_use_cocktail(use)
	assert(#patches == 0, "a stale control published again")
	broadcast(false)
	play(b, a, decks)
	if i == 1 then play(b, a, decks) end
end
assert(not next(expected_mixes))
b.p.LOBBY.config.deck_mode = "draft"
local view = b:options()
assert(not view.mp_pvp_browse_cocktail and view.mp_pvp_clear_cocktail)
b.funcs.mp_pvp_clear_cocktail({ config = view.mp_pvp_clear_cocktail })
assert(deliver().cocktail_recipe == false)
broadcast(false)
assert(#patches == 0 and #ready == 0)
print("Spotlight: selected and played all 15 mixes without a matching guest catalogue")
