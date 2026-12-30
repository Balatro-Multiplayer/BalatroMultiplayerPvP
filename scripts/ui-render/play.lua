return function(engine, shoot)
	local api = os.getenv("MPAPI_DIR") .. "/"
	local mod = engine.mod
	local base = dofile(engine.resources .. "localization/en-us.lua").misc.dictionary
	local shared = dofile(api .. "localization/en-us.lua").misc.dictionary
	local strings = dofile(mod .. "localization/en-us.lua").misc
	function localize(key)
		if type(key) == "table" then
			return (assert(strings.v_dictionary[key.key], key.key):gsub("#1#", key.vars[1]))
		end
		return (assert(strings.dictionary[key] or shared[key] or base[key], key))
	end

	Game = {}
	G.CONTROLLER.text_input_hook = false
	MPAPI = {
		is_connected = function()
			return true
		end,
		set_logo_offset = function() end,
		matchmaking = { group = { MIN_SIZE = 2, MAX_SIZE = 8 } },
		list_lobbies = function() end,
		join_listed_lobby = function() end,
	}
	PVP = {
		UI = {},
		MODE_COLOUR = { party = "EFC03C" },
		GamemodeKey = { PVP_NEMESIS = "pvp_nemesis" },
		LobbyAccess = { PRIVATE = "private" },
		_is_searching = function()
			return false
		end,
		default_ruleset = function()
			return "ruleset_mp_expanded"
		end,
		ruleset_display_name = function()
			return "Expanded"
		end,
	}
	dofile(api .. "lib/util.lua")
	dofile(api .. "lib/ui.lua")
	dofile(api .. "api/ui_element.lua")
	dofile(mod .. "ui/node_builders.lua")
	dofile(mod .. "ui/pvp_main_menu.lua")
	engine.load_functions("button_callbacks", { "G.FUNCS.flash = function(", "G.FUNCS.text_input = function(" })
	local overlay
	G.FUNCS.overlay_menu = function(args)
		overlay = args.definition
	end
	local menu = shoot("play-menu", PVP.build_pre_lobby_ui())
	assert(menu:get_UIE_by_ID("mp_pvp_play_with_friends"), "Missing Friends button")
	assert(menu:get_UIE_by_ID("mp_pvp_public_lobbies"), "Missing Public Lobbies button")
	G.FUNCS.mp_pvp_play_with_friends()
	local friends = shoot("play-with-friends", assert(overlay))
	assert(friends:get_UIE_by_ID("mp_pvp_lobby_code_input"), "Missing lobby code input")
end
