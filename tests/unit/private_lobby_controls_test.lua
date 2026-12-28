-- MPAPI_DIR=/path/to/BalatroMultiplayerAPI luajit tests/unit/private_lobby_controls_test.lua
-- Exercise the rendered controls, including MPAPI's pending metadata and UI
-- element swaps. Stand in for Balatro's renderer, event queue and controller.
local api = (os.getenv("MPAPI_DIR") or "../BalatroMultiplayerAPI") .. "/"
local function noop() end
local events, writes = {}, {}
local lobby
G = {
	FUNCS = {}, C = { UI = {} }, UIT = { R = "row", C = "column", T = "text", ROOT = "root", O = "object" },
	CONTROLLER = { HID = { controller = true }, focused = {}, snap_to = function(self, args) self.focused.target = args.node end },
	E_MANAGER = { add_event = function(_, event) events[#events + 1] = event.func end },
	localization = dofile("localization/en-us.lua"),
}
local function flush()
	for _, fn in ipairs(events) do assert(fn()) end
	events = {}
end
function localize(key) return assert(G.localization.misc.dictionary[key], key) end
function Event(args) return args end
function create_option_cycle(args) return { config = args } end
function create_UIBox_generic_options(args)
	return { n = G.UIT.ROOT, nodes = { args.contents[1], { config = {
		id = "overlay_menu_back_button", button = args.back_func or "exit_overlay_menu",
	} } } }
end
local function find(node, id)
	if node.config and node.config.id == id then return node end
	for _, child in ipairs(node.children or node.nodes or {}) do
		local match = find(child, id)
		if match then return match end
	end
end
function G.FUNCS.overlay_menu(args)
	local box = args.definition
	box.get_UIE_by_ID, box.recalculate = find, noop
	function box:set_parent_child(child, parent) table.insert(parent.children, child) end
	G.OVERLAY_MENU = box
end
G.FUNCS.exit_overlay_menu = function() G.OVERLAY_MENU = nil end
remove_all, HEX, mix_colours = noop, noop, noop
SMODS = { Atlas = noop }
PVP = {
	LOBBY = { config = {}, deck = {} }, lobby = {}, SETUP = { apply_results = noop },
	MatchmakingPolicy = { cocktail_recipe = noop }, compute_verified_lobby = noop, reset_ready_state = noop,
}
MPAPI = {
	_internal = {}, ActionType = { obj_buffer = {} }, GameModes = {}, GameMode = noop,
	on_winner_declared = noop, apply_default_modifiers = noop,
	modifiers_serialize = noop, get_current_lobby = function() return lobby end,
	networking = { nakama_lobby = { ClientOp = {}, send = function(_, data)
		writes[#writes + 1] = data
		return true
	end } },
}
for _, path in ipairs({ "domain/lobby_type", "api/lobby/state", "api/matchmaking/group/party", "api/ui_element" }) do
	dofile(api .. path .. ".lua")
end
for _, path in ipairs({
	"lib/lobby_settings", "rulesets/_rulesets", "pvp_api/gamemodes", "pvp_api/flow", "pvp_api/lobby_bridge",
	"ui/main_menu/_mode_chips", "ui/lobby/mode_banner", "ui/lobby/options/_widgets",
	"ui/lobby/options/actions", "ui/lobby/options/screen", "ui/lobby/code",
}) do dofile(path .. ".lua") end
PVP.mode_chip_sprite = noop
local R, O = PVP.RulesetKey, PVP.lobby_opts
lobby = MPAPI._internal.lobby.create_object({
	is_host = true, metadata = { kind = "private", queue_mode = "pvp_nemesis", ruleset = R.EXPANDED, setting_choices = {} },
})
lobby.server_features = { metadata_ready = 1 }
lobby._game.ready.guest = true
PVP.CURRENT_LOBBY, PVP._pvp_kind = lobby, "private"
PVP.mirror_lobby_metadata(lobby)
local function control(id)
	return assert(find(G.OVERLAY_MENU or PVP.lobby.build_mode_banner(lobby), id), id)
end
local function click(id)
	local node = control(id)
	G.CONTROLLER.focused.target = node
	G.FUNCS[assert(node.config.button, id)](node)
	flush()
end
local mode, rules, back = "pvp_lobby_mode_gamemode", "pvp_lobby_mode_ruleset", "overlay_menu_back_button"
local teams, almanac = "mp_pvp_pick_pvp_teams", "mp_pvp_pick_" .. R.ALMANAC
local prev_mode, next_mode = "mp_pvp_queue_mode_prev", "mp_pvp_queue_mode_next"
local prev_rule, next_rule = "mp_pvp_ruleset_prev", "mp_pvp_ruleset_next"

assert(localize("k_pvp_gamemode_nemesis") == "Head-to-Head")
assert(control(mode).config.on_demand_tooltip and control(rules).config.on_demand_tooltip)
click(mode)
assert(control("mp_pvp_pick_pvp_nemesis").config.focus_args.snap_to)
assert(not control("mp_pvp_pick_pvp_nemesis").config.button)
local stale = control(teams)
click(back)
assert(not G.OVERLAY_MENU and #writes == 0)

-- A guest can inspect every option. Promotion updates an open picker without
-- stealing focus. A stale host callback still checks the current permissions.
lobby.is_host = false
click(mode)
assert(not control(teams).config.button and control(teams).config.focus_args)
G.FUNCS.mp_pvp_opt_format(stale)
assert(#writes == 0)
G.CONTROLLER.focused.target = control(teams)
lobby.is_host = true
O.refresh()
flush()
assert(G.CONTROLLER.focused.target == control(teams))
assert(lobby:is_player_ready("guest"))
click(teams)
assert(not G.OVERLAY_MENU and #writes == 1 and writes[1].resetReady)
assert(not lobby:is_player_ready("guest"))
assert(PVP.LOBBY.config.team_based and lobby:get_metadata().queue_mode == "pvp_nemesis")

-- Stay on the new selection even before the first echo. Both arrows wrap,
-- rebuild conditional settings, and retain focus after the old nodes go away.
G.FUNCS.mp_pvp_lobby_options()
assert(control(mode).config.on_demand_tooltip.text[1] == localize("k_pvp_gamemode_teams_desc"))
click(next_mode)
assert(G.CONTROLLER.focused.target == control(next_mode) and PVP.LOBBY.config.nemesis_pairing)
click(prev_mode)
assert(PVP.LOBBY.config.team_based)
click(prev_mode)
assert(PVP.LOBBY.config.manhunt and control("mp_pvp_set_manhunt_hunter_lives"))
click(next_mode)
assert(not find(G.OVERLAY_MENU, "mp_pvp_set_manhunt_hunter_lives"))
click(next_rule)
assert(PVP.LOBBY.config.ruleset == R.SMALLWORLD and not writes[#writes].resetReady)
assert(G.CONTROLLER.focused.target == control(next_rule))
click(prev_rule)
click(back)
click(rules)
assert(not control(almanac).config.button)
click(back)
click(mode)
click("mp_pvp_pick_pvp_nemesis")
click(rules)
local old_choice = control(almanac)
lobby._players = { a = {}, b = {}, c = {} }
G.FUNCS.mp_pvp_opt_format(old_choice)
assert(PVP.LOBBY.config.ruleset == R.EXPANDED)
O.refresh()
flush()
assert(not control(almanac).config.button)
lobby._players.c = nil
O.refresh()
flush()
click(almanac)
assert(not G.OVERLAY_MENU and PVP.LOBBY.config.ruleset == R.ALMANAC and not writes[#writes].resetReady)
click(mode)
assert(not control(teams).config.button)
click(back)
G.FUNCS.mp_pvp_lobby_options()
assert(not find(G.OVERLAY_MENU, next_mode))
click(prev_rule)
assert(control(next_mode))
G.CONTROLLER.focused.target = control(next_mode)
lobby.is_host = false
O.refresh()
flush()
assert(not find(G.OVERLAY_MENU, next_mode) and G.CONTROLLER.focused.target == control(mode))
lobby.is_host = true
click(back)

-- Omit unsafe mode edits on old servers without disabling ordinary rulesets.
local count = #writes
lobby.server_features = {}
click(mode)
assert(not control(teams).config.button)
G.FUNCS.mp_pvp_opt_format(stale)
click(back)
G.FUNCS.mp_pvp_lobby_options()
assert(not find(G.OVERLAY_MENU, prev_mode) and control(prev_rule))
click(back)
local send = MPAPI.networking.nakama_lobby.send
MPAPI.networking.nakama_lobby.send = function() return false end
click(rules)
click("mp_pvp_pick_" .. R.VANILLA)
assert(G.OVERLAY_MENU and PVP.LOBBY.config.ruleset == R.EXPANDED)
click(back)
MPAPI.networking.nakama_lobby.send = send
lobby.is_host = false
G.FUNCS.mp_pvp_lobby_options()
assert(not find(G.OVERLAY_MENU, next_rule) and not find(G.OVERLAY_MENU, next_mode))
click(back)
lobby.is_host = true
lobby.server_features.metadata_ready = 1
for _, kind in ipairs({ "practice", "ranked", "casual" }) do
	PVP._pvp_kind = kind
	assert(not control(mode).config.button and not control(rules).config.button)
end
PVP._pvp_kind = "private"
MPAPI.Party.created = lobby
assert(not control(mode).config.button)
MPAPI.Party.created = nil
lobby._game.started = {}
G.FUNCS.mp_pvp_opt_format(stale)
lobby._game.started = nil
PVP.CURRENT_LOBBY = {}
G.FUNCS.mp_pvp_opt_format(old_choice)
assert(#writes == count)
print("ok   private lobby pickers, header controls, focus and permissions")

-- A listing is a host metadata edit, never a queue or a Ready reset.
dofile("ui/lobby/listing.lua")
PVP.CURRENT_LOBBY = lobby
lobby._metadata_writes = {}
lobby._game.ready.guest = true
PVP.mirror_lobby_metadata(lobby)
local toggle, up, down = "mp_pvp_toggle_listing", "mp_pvp_limit_up", "mp_pvp_limit_down"
local function listing_control(id)
	return find(PVP.lobby.build_listing_controls(lobby), id)
end
local old_toggle = listing_control(toggle)
G.FUNCS[toggle](old_toggle)
assert(#writes == count, "old server")
lobby.server_features.lobby_listing = 1
lobby.is_host = false
assert(not listing_control(toggle).config.button)
G.FUNCS[toggle](old_toggle)
assert(#writes == count, "host migrated")
lobby.is_host = true
G.FUNCS[toggle](listing_control(toggle))
assert(lobby:get_metadata(true).listed and lobby:get_metadata(true).player_limit == 2)
assert(not writes[#writes].resetReady and lobby:is_player_ready("guest"))
G.FUNCS[up](listing_control(up))
assert(lobby:get_metadata(true).player_limit == 3)
local old_down = listing_control(down)
lobby._players.c = {}
G.FUNCS[down](old_down)
assert(lobby:get_metadata(true).player_limit == 3 and not listing_control(down))
assert(PVP.listing_limit(lobby, "pvp_nemesis", R.EXPANDED) == 3)
assert(PVP.set_private_lobby_mode("pvp_manhunt"))
assert(writes[#writes].metadata.player_limit == 8 and writes[#writes].resetReady)
lobby._players.c = nil
assert(PVP.set_private_lobby_mode("pvp_nemesis"))
assert(lobby:get_metadata(true).player_limit == 2)
G.FUNCS[up](listing_control(up))
click(rules)
click(almanac)
assert(lobby:get_metadata(true).player_limit == 2 and not listing_control(up))
G.FUNCS[toggle](listing_control(toggle))
assert(not lobby:get_metadata(true).listed and not listing_control(down))
print("ok   listing permissions, limits, mode transitions and Almanac")

-- Inspect 24 Workshop-style switches and five lobbies with the real
-- settings resolver, overlay rebuilds and controller callbacks.
dofile("ui/main_menu/public_lobbies.lua")
local choices, listings = {}, {}
for i = 1, 24 do
	local key = "test_effect_" .. i
	G.localization.misc.dictionary["k_pvp_set_" .. key] = "Effect " .. i
	PVP.LOBBY_SETTINGS[#PVP.LOBBY_SETTINGS + 1] = { key = key, default = false, values = { false, true } }
	choices[key] = true
end
local lookup = PVP.lobby_setting
PVP.lobby_setting = function(key) return choices[key] or lookup(key) end
G.P_CENTER_POOLS = { Stake = { { key = "stake_white" } } }
G.P_CENTERS = { b_red = { set = "Back" } }
PVP.UTILS = { get_deck_key_from_name = function(name) if name == "Red Deck" then return "b_red" end end }
local translate = localize
function localize(key)
	if type(key) == "table" then return key.key end
	return translate(key)
end
local hunt = PVP.listing_preview({
	queue_mode = "pvp_manhunt", ruleset = R.EXPANDED,
	setting_choices = { deck_mode = "draft", manhunt_hunter_lives = 9, starting_lives = 10, seed_mode = "set" },
})
assert(hunt.title == "Manhunt · Expanded" and hunt.subtitle == "Draft · Hunter Lives: 9")
assert(#hunt.lines == 3 and hunt.lines[3] == "Seed: Set", "hidden lives and seed text must not be listed")
local summary = { queue_mode = "pvp_nemesis", ruleset = R.EXPANDED, deck = "Red Deck", stake = 1, setting_choices = choices }
local preview = PVP.listing_preview(summary)
assert(preview.title == "Head-to-Head · Expanded" and preview.subtitle == "b_red · stake_white · Lives: 4")
assert(#preview.lines == 24 and preview.lines[24] == "Effect 24: On")
assert(PVP.LOBBY.config.ruleset == R.ALMANAC and not PVP.LOBBY.config.test_effect_1)
assert(not PVP.listing_preview({ queue_mode = "unknown", ruleset = R.EXPANDED }))
assert(not PVP.listing_preview({ queue_mode = "pvp_nemesis", ruleset = "unknown" }))
for i = 1, 5 do
	listings[i] = { matchId = tostring(i), revision = 2, summary = summary, playerCount = 1, maxPlayers = 2 }
end
local reply, joined
MPAPI.is_connected = function() return true end
MPAPI.list_lobbies = function(_, cb) reply = cb end
MPAPI.get_current_lobby = noop
PVP.pvp_join_listing = function(row) joined = row end
G.FUNCS.mp_pvp_public_lobbies()
reply(nil, listings)
flush()
assert(G.CONTROLLER.focused.target == control("listing_details_1") and not find(G.OVERLAY_MENU, "listing_join_5"))
click("listing_next")
click("listing_details_5")
click("listing_next")
click("listing_next")
assert(G.CONTROLLER.focused.target == control("listing_next"))
click(back)
assert(G.CONTROLLER.focused.target == control("listing_details_5"))
click("listing_join_5")
assert(joined == listings[5] and not G.OVERLAY_MENU)
G.FUNCS.mp_pvp_public_lobbies()
reply({}, nil)
flush()
click("listing_refresh")
reply(nil, {})
flush()
assert(not find(G.OVERLAY_MENU, "listing_details_1"))
click("listing_refresh")
click(back)
reply(nil, listings)
flush()
assert(not G.OVERLAY_MENU, "a late reply reopened the menu")
print("ok   paged listings and Workshop settings, focus, refresh and late replies")
