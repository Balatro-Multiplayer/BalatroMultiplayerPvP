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
