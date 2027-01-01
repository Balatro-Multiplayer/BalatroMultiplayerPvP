-- A scene supplies game state and exercises the real UI builders.
-- Stub the world around the screen, not the screen itself.
local function setup(engine)
	local api = os.getenv("MPAPI_DIR") .. "/"
	local mod = engine.mod
	local base = dofile(engine.resources .. "localization/en-us.lua").misc.dictionary
	local shared = dofile(api .. "localization/en-us.lua").misc.dictionary
	local strings = dofile(mod .. "localization/en-us.lua").misc
	function localize(key)
		return (assert(strings.dictionary[key] or shared[key] or base[key], key))
	end

	Game = {}
	G.CONTROLLER.text_input_hook = false
	MPAPI = {
		is_connected = function()
			return true
		end,
		set_logo_offset = function() end,
	}
	PVP = {}
	dofile(api .. "lib/util.lua")
	dofile(api .. "lib/ui.lua")
	dofile(api .. "api/ui_element.lua")
	dofile(mod .. "ui/pvp_main_menu.lua")
	engine.load_functions("button_callbacks", { "G.FUNCS.flash = function(", "G.FUNCS.text_input = function(" })
	local scene = {}
	G.FUNCS.overlay_menu = function(args)
		scene.overlay = args.definition
	end
	return scene
end

return function(engine, render)
	local scene = setup(engine)
	local menu = render("play-menu", PVP.build_pre_lobby_ui())

	-- Open the dialog through the same button a player would use.
	local join = assert(menu:get_UIE_by_ID("mp_pvp_join_lobby_by_code"), "Missing By Code button")
	G.FUNCS[join.config.button](join)

	local dialog = render("join-by-code", assert(scene.overlay, "Join dialog did not open"))
	assert(dialog:get_UIE_by_ID("mp_pvp_lobby_code_input"), "Missing lobby code input")
	assert(dialog:get_UIE_by_ID("mp_pvp_join_lobby_confirm"), "Missing Join Lobby button")
end
