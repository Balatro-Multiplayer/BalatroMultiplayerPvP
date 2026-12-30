-- luajit tests/unit/lobby_settings_flow_test.lua
-- Real settings handlers, rulesets, layer composition, metadata writer and guest mirror.
-- Stub the UI refresh and transport; deliver snapshots explicitly to model host migration.
local api = (os.getenv("MPAPI_DIR") or "../BalatroMultiplayerAPI") .. "/"
local noop = function() end
local lobby = { type = "private", is_host = true, is_game_started = function() return false end }
function lobby:get_players() return { { id = "host" } } end
local metadata, sends = {}, 0
function lobby:set_metadata(patch) metadata, sends = patch, sends + 1 end
function lobby:get_metadata() return metadata end
MPAPI = {
	Rulesets = {}, LobbyType = { PRIVATE = "private" }, get_current_lobby = function() return lobby end,
	Party = { KIND = "party", is_party_lobby = function() return false end },
	has_server_referee = function() return false end,
}
G = { FUNCS = {} }
PVP = {
	LayerKey = { SANDBOX = "sandbox", MULTIPLAYER_CONTENT = "multiplayer_content" },
	GamemodeKey = { PVP_NEMESIS = "pvp_nemesis" },
	PVP_GAMEMODES = { pvp_nemesis = { ruleset = "ruleset_mp_expanded", gamemode = "gamemode_mp_attrition" } },
	MatchmakingPolicy = { cocktail_recipe = noop }, compute_verified_lobby = function() return false end,
}
dofile(api .. "api/layers/registry.lua")
dofile(api .. "api/layers/fields.lua")
dofile(api .. "api/layers/modifiers.lua")
MPAPI.Ruleset = function(init)
	MPAPI.Rulesets[init.key] = MPAPI.resolve_layers(init)
	return { inject = noop }
end
dofile("rulesets/_rulesets.lua")
for _, name in ipairs({ "balanced", "expanded", "expanded_draft", "multiplayer_content", "pvp_timer", "majorleague", "sandbox" }) do
	MPAPI.Layer(name, {})
end
for _, name in ipairs({ "vanilla", "expanded", "sandbox", "minorleague", "majorleague", "traditional" }) do
	dofile("rulesets/" .. name .. ".lua")
end
dofile("layers/almanac.lua")
dofile("rulesets/zz_almanac.lua")
MPAPI.Layer("more_lives", { lobby_settings = { starting_lives = { default = 6 } } })
PVP.Ruleset({ key = "balanced", layers = { "more_lives" } })
dofile("lib/lobby_settings.lua")
dofile("pvp_api/flow.lua")
dofile("pvp_api/setup.lua")
dofile("pvp_api/lobby_bridge.lua")
dofile("ui/lobby/options/_widgets.lua")
dofile("ui/lobby/options/actions.lua")
dofile("ui/lobby/options/screen.lua")
dofile("ui/lobby/options/workshop.lua")
PVP.lobby_opts.refresh = noop
local F, R = G.FUNCS, PVP.RulesetKey
local function fresh()
	PVP.CURRENT_LOBBY = lobby
	PVP.LOBBY = { config = { ruleset = R.EXPANDED, queue_mode = "pvp_nemesis" }, deck = {}, setting_choices = {} }
	PVP.resolve_current_lobby_settings()
end
local function set(key, value)
	F.mp_pvp_opt_cycle({ cycle_config = { setting_key = key, setting_values = { value } }, to_key = 1 })
end
local function switch(dir)
	for _ = 1, math.abs(dir) do
		F.mp_pvp_opt_format({ config = { ref_table = { lobby = lobby, field = "ruleset", dir = dir < 0 and -1 or 1 } } })
	end
end
local function reset(key)
	F.mp_pvp_opt_reset({ config = { ref_table = { key = key } } })
end

PVP._pvp_kind, PVP._pvp_gamemode = "private", "pvp_nemesis"
-- A completed Almanac match leaves its drafted back in the lobby. Switching
-- rulesets must clear it even for a guest whose Different Decks pick is local.
fresh()
PVP.LOBBY.code = "ABCDE"
set("deck_mode", "different")
switch(1)
assert(metadata.ruleset == R.ALMANAC and metadata.shared_pvp_rules and not metadata.different_decks)
PVP.LOBBY.config.back, PVP.LOBBY.deck.back = "b_mp_almanac", "b_mp_almanac"
switch(-1)
assert(metadata.ruleset == R.EXPANDED and not metadata.shared_pvp_rules and metadata.different_decks)
assert(metadata.deck == "Red Deck" and PVP.LOBBY.deck.back == "Red Deck", "host kept the Almanac back")
lobby.is_host = false
PVP.LOBBY.deck.back = "b_mp_almanac"
PVP.mirror_lobby_metadata(lobby)
assert(PVP.LOBBY.deck.back == "Red Deck", "guest kept the Almanac back")
lobby.is_host = true

fresh()
set("the_order", true) -- Explicitly choose even though it's the base default.
switch(-2)
assert(metadata.ruleset == R.VANILLA and metadata.the_order == false and metadata.setting_choices.the_order == true)
local before = sends
set("the_order", true)
reset("the_order")
assert(sends == before, "locked setting accepted a write")

-- A guest joins while the lock is active, then takes over. No local history.
fresh()
lobby.is_host = false
PVP.mirror_lobby_metadata(lobby)
assert(PVP.LOBBY.config.the_order == false and PVP.LOBBY.setting_choices.the_order == true)
set("starting_lives", 10)
assert(sends == before, "guest wrote settings")
lobby.is_host = true
switch(2)
assert(metadata.ruleset == R.EXPANDED and metadata.the_order == true, "masked choice lost across migration")
set("the_order", false)
switch(-2)
switch(2)
assert(metadata.the_order == false, "an explicit false is not absence")

switch(-1)
assert(metadata.ruleset == R.BALANCED and metadata.starting_lives == 6, "layer default")
set("starting_lives", 6)
switch(1)
assert(metadata.starting_lives == 6, "selecting the default is still a choice")
reset("starting_lives")
assert(metadata.starting_lives == 4 and metadata.setting_choices.starting_lives == nil)
switch(-1)
assert(metadata.starting_lives == 6, "reset must follow future defaults")
before = sends
set("starting_lives", 17)
set("deck_mode", "draft")
set("custom_seed", "HIDDEN")
assert(sends == before, "invalid, unavailable or hidden choice was accepted")
F.mp_pvp_opt_restore()
assert(metadata.ruleset == R.EXPANDED and next(metadata.setting_choices) == nil and metadata.the_order == true)

-- A seed is rolled once, not again on each mirror. Submitting an open editor
-- must recheck editability (the host can change while it is on screen).
generate_starting_seed = function() return "TESTSEED" end
set("seed_mode", "set")
assert(metadata.custom_seed == "TESTSEED")
PVP.mirror_lobby_metadata(lobby)
assert(PVP.LOBBY.config.custom_seed == "TESTSEED")
local submit
G.UIT, G.C = { R = 1, T = 2 }, { UI = {} }
localize = function(key) return key end
create_text_input = function(args) submit = args.callback; return {} end
create_UIBox_generic_options, F.overlay_menu = noop, noop
F.mp_pvp_seed_overlay()
PVP.LOBBY.temp_seed = "EDITED"
before, lobby.is_host = sends, false
submit()
assert(sends == before and PVP.LOBBY.config.custom_seed == "TESTSEED")
lobby.is_host = true
submit()
assert(metadata.custom_seed == "EDITED")
F.mp_pvp_opt_restore()

-- Check an empty override snapshot actually clears old choices on another client.
PVP.LOBBY.setting_choices = { the_order = false }
PVP.mirror_lobby_metadata(lobby)
assert(next(PVP.LOBBY.setting_choices) == nil and PVP.LOBBY.config.the_order == true)

-- Casual's vote and Ranked's metadata must resolve the same league settings.
metadata = { kind = "casual", ruleset = R.EXPANDED }
lobby._game = { setup = { results = { ruleset = { option = "majorleague" } } } }
PVP.mirror_lobby_metadata(lobby)
assert(PVP.LOBBY.config.timer_base_seconds == 180 and PVP.LOBBY.config.preview_disabled and not PVP.LOBBY.config.the_order)
lobby._game = nil
metadata = { kind = "ranked", ruleset = "ruleset_mp_minorleague" }
PVP.mirror_lobby_metadata(lobby)
assert(PVP.LOBBY.config.timer_forgiveness == 1 and PVP.LOBBY.config.timer_base_seconds == 210 and PVP.LOBBY.config.the_order)
metadata.ruleset = R.EXPANDED
PVP.mirror_lobby_metadata(lobby)
assert(PVP.LOBBY.config.timer_forgiveness == 0 and PVP.LOBBY.config.timer_base_seconds == 150)

-- False is a valid default or lock, but an ambiguous or mistyped declaration isn't.
for _, policy in ipairs({
	{ the_order = { locked = false, default = true } }, { timer = {} },
	{ timer = { default = true, enabled = false } },
	{ starting_lives = { default = "4" } }, { unknown = { locked = true } },
}) do
	assert(not pcall(PVP.resolve_lobby_settings, {}, {}, policy))
end
-- Render the deck picker and its settings from the same lobby, before and after a ruleset change.
local dictionary = dofile("localization/en-us.lua").misc.dictionary
localize = function(key) return dictionary[key] or key end
local button, cycle, opened
MPAPI.Party.kind_known = function() return true end
MPAPI.Party.is_party_lobby = function() return false end
MPAPI.disableable_button = function(args) button = args; return { node = {} } end
create_option_cycle = function(args) cycle = args; return {} end
F.setup_run = function() opened = true end
SMODS = { stake_from_index = noop }
PVP.UTILS = { get_deck_key_from_name = noop }
PVP.is_matchmaking = function() return false end
PVP.lobby = { ref = lobby, buttons = setmetatable({}, { __index = function() return { node = {} } end }) }
dofile("ui/lobby/code.lua")
dofile("ui/lobby/controls.lua")
local O = PVP.lobby_opts
local function deck_pane()
	PVP.lobby.build_controls()
	O.state.focus = "deck_mode"
	O.setting_row(PVP.lobby_setting("deck_mode"), O.context())
	local texts = {}
	for _, row in ipairs(O.build_pane().nodes) do
		for _, node in ipairs(row.nodes or {}) do
			texts[#texts + 1] = node.config.text
		end
	end
	return table.concat(texts, "\n")
end
fresh()
PVP.LOBBY.deck.back = "Blue Deck"
switch(1)
for _, host in ipairs({ true, false }) do
	lobby.is_host = host
	local pane = deck_pane()
	assert(table.concat(button.label, "/") == "Almanac/Stake Draft" and not button.enabled())
	F.lobby_choose_deck()
	assert(not opened and PVP.LOBBY.deck.back == "Blue Deck")
	assert(#cycle.options == 1 and cycle.options[1] == "Fixed" and cycle.setting_values[1] == "select")
	assert(pane:find(dictionary.k_pvp_set_deck_mode_desc_almanac, 1, true))
	assert(pane:find("Locked by  \nAlmanac", 1, true) and not pane:find(dictionary.k_pvp_opt_need_server_referee, 1, true))
end
lobby.is_host = true
switch(-1)
local pane = deck_pane()
assert(button.label[1] == "Blue Deck" and button.enabled() and cycle.options[1] == "Select")
assert(pane:find(dictionary.k_pvp_set_deck_mode_desc, 1, true) and pane:find(dictionary.k_pvp_opt_need_server_referee, 1, true))
F.lobby_choose_deck()
assert(opened)
PVP.LOBBY.config.deck_mode = PVP.DeckMode.DRAFT
PVP.lobby.build_controls()
assert(table.concat(button.label, "/") == "Deck/Draft" and not button.enabled())

-- Pick in reverse order, then join as a guest with no local history.
fresh()
set("starting_lives", 6)
O.state.cat, O.pane = "workshop", { node = {} }
local function wall()
	O.ensure_focus()
	local cells = {}
	local function collect(nodes)
		for _, node in ipairs(nodes or {}) do
			local cfg = node.config or {}
			if cfg.id and cfg.id:find("^mp_pvp_wall_") then cells[cfg.ref_table.key] = node end
			collect(node.nodes)
		end
	end
	collect(O.wall(O.context()))
	return cells
end
local cells = wall()
assert(cells.all_must_go.config.button == "mp_pvp_opt_tile" and not cells.smallerworld)
F.mp_pvp_opt_tile(cells.all_must_go)
F.mp_pvp_opt_tile(cells.dice_patch)
F.mp_pvp_opt_tile(cells.bingbong)
F.mp_pvp_opt_tile(cells.bigger_shop)
assert(O.wall_description().nodes[2].nodes[1].config.text == dictionary.k_pvp_set_bigger_shop_desc)
local picks = "bigger_shop,bingbong,dice_patch,all_must_go"
PVP.mirror_lobby_metadata(lobby)
assert(MPAPI.modifiers_serialize() == picks)
fresh()
lobby.is_host = false
PVP.mirror_lobby_metadata(lobby)
assert(MPAPI.modifiers_serialize() == picks and not wall().all_must_go.config.button)
assert(PVP.LOBBY.config.bingbong and O.in_category(PVP.lobby_setting("bingbong"), "mutators"))
before = sends
F.mp_pvp_opt_tile(cells.all_must_go)
F.mp_pvp_opt_clear_workshop()
assert(sends == before and PVP.LOBBY.config.all_must_go)

-- Inherited effects are locked, never duplicated. A promoted guest can
-- reset just the Workshop without losing the host's other settings.
lobby.is_host = true
MPAPI.Layer("smallworld", {})
dofile("rulesets/smallworld.lua")
switch(2)
PVP.mirror_lobby_metadata(lobby)
assert(PVP.LOBBY.config.smallworld and not wall().smallworld.config.button and wall().smallerworld)
assert(MPAPI.modifiers_serialize() == picks)
F.mp_pvp_opt_clear_workshop()
PVP.mirror_lobby_metadata(lobby)
assert(metadata.starting_lives == 6 and metadata.smallworld and MPAPI.modifiers_serialize() == "")
metadata = { kind = "practice", ruleset = R.EXPANDED, modifier_layers = picks }
PVP.mirror_lobby_metadata(lobby)
assert(MPAPI.modifiers_serialize() == picks, "recorded chain overrides practice defaults")
metadata = { kind = "ranked", ruleset = R.EXPANDED }
PVP.mirror_lobby_metadata(lobby)
assert(MPAPI.modifiers_serialize() == "", "no Workshop modifiers in matchmaking")
print("Lobby settings flow passed")
