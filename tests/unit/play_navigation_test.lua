-- MPAPI_DIR=/path/to/BalatroMultiplayerAPI luajit tests/unit/play_navigation_test.lua
-- Exercise the menu definitions and callbacks without a renderer or a server.
local api = (os.getenv("MPAPI_DIR") or "../BalatroMultiplayerAPI") .. "/"
local connected, clipboard, overlay, page, intent, joined, created
local reads, joins, notice = 0, 0
local function noop() end
Game = {}
SMODS = { Atlas = noop }
HEX = tostring
mix_colours = noop
G = {
	FUNCS = {},
	C = { UI = {} },
	UIT = { ROOT = "root", R = "row", C = "column", T = "text" },
}
PVP = { UI = {}, LOBBY = { config = {} }, setup_lobby_mirror = noop }
MPAPI = {
	is_connected = function() return connected end,
	list_lobbies = noop,
	join_listed_lobby = function(_, row)
		joined = row
		return {}
	end,
	set_logo_offset = noop,
	GameModes = {},
	GameMode = noop,
	on_winner_declared = noop,
	LobbyEvent = { CONNECTED = "connected" },
	matchmaking = { guard_queued = function() return false end },
	pages = { show = function(key, params)
		page, intent = key, params and params.intent
	end },
	create_lobby = function()
		created = { on = noop }
		return created
	end,
	join_lobby = function(_, code)
		joins = joins + 1
		joined = code
		return {}
	end,
}
love = { system = { getClipboardText = function()
	reads = reads + 1
	return clipboard
end } }
function attention_text(args) notice = args.text end
local strings = dofile("localization/en-us.lua").misc
local shared = dofile(api .. "localization/en-us.lua").misc.dictionary
function localize(key)
	if type(key) == "table" then
		return (assert(strings.v_dictionary[key.key], key.key):gsub("#1#", key.vars[1]))
	end
	return assert(strings.dictionary[key] or shared[key], key)
end

function UIBox_button(args)
	return { nodes = { { config = args } } }
end
function create_text_input(args)
	return { config = args }
end
function create_UIBox_generic_options(args)
	return { nodes = args.contents, back = args.back_func or "exit_overlay_menu" }
end
G.FUNCS.overlay_menu = function(args) overlay = args.definition end
G.FUNCS.exit_overlay_menu = function() overlay = nil end

dofile(api .. "lib/util.lua")
dofile(api .. "lib/ui.lua")
dofile(api .. "api/ui_element.lua")
dofile(api .. "api/ui_pillar_row.lua")
dofile(api .. "api/matchmaking/group/eligibility.lua")
dofile(api .. "api/matchmaking/group/party.lua")
dofile("lib/lobby_settings.lua")
dofile("rulesets/_rulesets.lua")
dofile("pvp_api/gamemodes.lua")
dofile("pvp_api/flow.lua")
dofile("pvp_api/party_lobby.lua")
dofile("pvp_api/queue.lua")
dofile("ui/node_builders.lua")
dofile("ui/main_menu/_mode_chips.lua")
PVP.mode_chip_sprite = noop
dofile("ui/main_menu/game_select.lua")
dofile("ui/pvp_main_menu.lua")

local function control(id)
	local found
	MPAPI.walk_nodes(overlay or PVP.build_pre_lobby_ui(), function(_, config)
		if config.id == id or config.button == id then found = config end
	end)
	return assert(found, id)
end
local function press(id)
	local config = control(id)
	G.FUNCS[config.button]({ config = config })
end

local function picker_buttons()
	local picker = PVP.build_game_select_ui(intent)
	local buttons = {}
	MPAPI.walk_nodes(picker.definition, function(_, config)
		if config.button then buttons[#buttons + 1] = config.button end
	end)
	picker:dispose()
	return buttons
end

assert(not control("mp_pvp_play_with_friends").button)
assert(not control("mp_pvp_join_lobby_from_clipboard").button)
assert(not control("mp_pvp_public_lobbies").button)
assert(not control("mp_pvp_find_game").button)
assert(not control("mp_pvp_leaderboard").button)
press("mp_pvp_practice")
assert(page == "pvp_game_select" and intent == "practice")
local practice = picker_buttons()
assert(#practice == 4 and practice[1] == "mp_pvp_practice_balanced" and practice[4] == "mp_pvp_practice_smallworld")

connected = true
PVP.update_main_menu_buttons()
assert(control("mp_pvp_leaderboard").button == "mp_pvp_open_leaderboard")
MPAPI.matchmaking.group.pending_return = function() return { home_code = "ABCDEF" } end
assert(control("mp_pvp_group_return").label[1]:find("ABCDEF"))
MPAPI.matchmaking.group.pending_return = nil
press("mp_pvp_find_game")
assert(page == "pvp_find_game")
PVP._show_searching(true)
press("mp_pvp_cancel_queue")
assert(not PVP._is_searching() and control("mp_pvp_find_game").label[1] == "MATCHMAKING")

press("mp_pvp_play_with_friends")
G.FUNCS[overlay.back]()
assert(not overlay and not created and not joined)

-- Quick create still passes through the queue guard, including its replay.
local resume
MPAPI.matchmaking.guard_queued = function(action)
	resume = action
	return true
end
press("mp_pvp_play_with_friends")
press("mp_pvp_create_lobby_nemesis")
assert(not overlay and not created and resume)
MPAPI.matchmaking.guard_queued = function() return false end
resume()
assert(created and PVP._pvp_kind == PVP.LobbyAccess.PRIVATE)
assert(PVP._pvp_gamemode == "pvp_nemesis" and PVP.LOBBY.config.ruleset == PVP.RulesetKey.EXPANDED)

press("mp_pvp_play_with_friends")
assert(control("mp_pvp_create_lobby").label[1] == "MORE MODES")
press("mp_pvp_create_lobby")
assert(not overlay and page == "pvp_game_select" and intent == "create_lobby")
local modes = picker_buttons()
assert(#modes == 4)
for i, mode in ipairs(PVP.PRIVATE_LOBBY_MODES) do
	G.FUNCS[modes[i]]()
	assert(PVP._pvp_gamemode == mode)
end

press("mp_pvp_play_with_friends")
local party = control("mp_pvp_create_lobby_party")
assert(party.label[1] == "MATCHMAKING PARTY")
G.FUNCS[party.func]({ config = party })
assert(party.on_demand_tooltip.text[1]:find("Queue together") and not party.func)
assert(party.on_demand_tooltip.text[2] == localize("k_pvp_party_3"))
local group = MPAPI.matchmaking.group
assert(party.on_demand_tooltip.text[3]:find(group.MIN_SIZE .. "-" .. group.MAX_SIZE, 1, true))
created = nil
press("mp_pvp_create_lobby_party")
assert(not overlay and created and MPAPI.Party.created == created and not PVP._pvp_gamemode)

press("mp_pvp_play_with_friends")
local input = control("mp_pvp_lobby_code_input")
assert(input.all_caps and input.max_length == 6)
press("mp_pvp_join_lobby_confirm")
assert(overlay and not joined)
assert(control("mp_pvp_paste_lobby_code").label[1] == "PASTE & JOIN")
assert(reads == 0, "building the menu must not read the clipboard")
input.ref_table[input.ref_value] = "DEF"
for _, invalid in ipairs({ "", "abcd", "not a code", "ABC!23", "ABC0IO" }) do
	clipboard, notice = invalid, nil
	press("mp_pvp_paste_lobby_code")
	assert(notice and overlay and not joined and input.ref_table[input.ref_value] == "DEF")
end
connected = false
local before = reads
press("mp_pvp_paste_lobby_code")
assert(overlay and not joined and reads == before)
connected = true
clipboard = " abc123\n"
press("mp_pvp_paste_lobby_code")
assert(not overlay and joined == "ABC123" and joins == 1 and reads == before + 1)

-- The main-menu shortcut goes through the queue guard with the original code.
MPAPI.matchmaking.guard_queued = function(action)
	resume = action
	return true
end
clipboard = "xy z45"
press("mp_pvp_join_lobby_from_clipboard")
assert(not overlay and joins == 1 and reads == before + 2)
MPAPI.matchmaking.guard_queued = function() return false end
clipboard = "ABC123"
resume()
assert(joined == "XYZ45" and joins == 2 and reads == before + 2)

assert(control("mp_pvp_public_lobbies").label[1] == "PUBLIC LOBBIES")
local listing = { matchId = "m", revision = 2 }
MPAPI.matchmaking.guard_queued = function(action) resume = action return true end
PVP.pvp_join_listing(listing)
assert(joined == "XYZ45")
MPAPI.matchmaking.guard_queued = function() return false end
resume()
assert(joined == listing and PVP._pvp_kind == PVP.LobbyAccess.PRIVATE)

G.FUNCS.mp_pvp_join_lobby_by_code()
input = control("mp_pvp_lobby_code_input")
assert(input.ref_table[input.ref_value] == "")
input.ref_table[input.ref_value] = "DEF456"
press("mp_pvp_join_lobby_confirm")
assert(not overlay and joined == "DEF456")
G.FUNCS.mp_pvp_join_lobby_from_clipboard()
assert(joined == "ABC123" and joins == 4 and reads == before + 3)
print("ok   Play navigation")
