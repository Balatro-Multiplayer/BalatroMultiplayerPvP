return function(engine, SHOOT)
	local rd, M, D, R = engine.read, engine.mod, engine.dump, engine.resources
	-- art ----------------------------------------------------------------
	local function img(p)
		return love.image.newImageData(love.filesystem.newFileData(rd(p), "x.png"))
	end
	local BASE = img(R .. "resources/textures/2x/Enhancers.png")
	local MP = img(M .. "assets/2x/decks.png")
	local gm = rd(D .. "game.lua")
	for k, body in gm:gmatch("(b_%w+)%s*=%s*(%b{})") do
		local n = body:match('name = "([^"]+)"')
		local x, y = body:match("pos%s*=%s*{x=(%d+),%s*y=(%d+)}")
		if n and x then
			G.P_CENTERS[k] =
				{ key = k, name = n, pos = { x = tonumber(x), y = tonumber(y) }, img = BASE, set = "Back", order = 1 }
		end
	end
	local mpl = dofile(M .. "localization/en-us.lua")
	for f in io.lines(os.getenv("DECK_FILES")) do
		local s = rd(f)
		local k = s:match('key = "(%w+)"')
		local x, y = s:match("pos = { x = (%d+), y = (%d+) }")
		if k and x then
			local L = mpl.descriptions.Back["b_mp_" .. k]
			G.P_CENTERS["b_mp_" .. k] = {
				key = "b_mp_" .. k,
				name = L and L.name or k,
				pos = { x = tonumber(x), y = tonumber(y) },
				img = MP,
				set = "Back",
				mod = { id = "MultiplayerPvP" },
				order = 1,
			}
		end
	end
	do
		local h = G.P_CENTERS.b_mp_heidelberg or { key = "b_mp_heidelberg", name = "Heidelberg Deck", set = "Back" }
		h.img = img(M .. "assets/2x/b_heidelberg.png")
		h.pos = { x = 0, y = 0 }
		G.P_CENTERS.b_mp_heidelberg = h
	end
	G.ASSET_ATLAS = setmetatable({}, {
		__index = function()
			return { px = 66, py = 66, image = {
				getDimensions = function()
					return 1, 1
				end,
			} }
		end,
	})
	Sprite = Moveable:extend()
	function Sprite:init(x, y, w, h, a, p)
		Moveable.init(self, x, y, w, h)
		self.pos = p
		self.isicon = true
	end
	Card = Moveable:extend()
	function Card:init(x, y, w, h, _, c)
		Moveable.init(self, x, y, w, h)
		self.config = { center = c }
		self.facing = "front"
		self.children = {}
		self.T.scale = 0.95
		self.VT.scale = 0.95
	end
	function Card:set_card_area(a)
		self.area = a
	end
	function Card:hard_set_T()
		Moveable.hard_set_T(self, self.T.x, self.T.y, self.T.w, self.T.h)
	end
	-- mod ----------------------------------------------------------------
	local gl = dofile(R .. "localization/en-us.lua").misc.dictionary
	localize = function(a, b)
		if type(a) == "table" then return (G.P_CENTERS[a.key] or { name = a.key }).name end
		return mpl.misc.dictionary[a] or gl[a] or a
	end
	local lob = {
		is_host = true,
		code = "A",
		mod_id = "p",
		type = "private",
		meta = { kind = "private", queue_mode = "pvp_nemesis", deck_mode = "select", ruleset = "ruleset_mp_expanded" },
		get_metadata = function(s)
			return s.meta
		end,
		is_game_started = function() end,
		get_players = function()
			return {}
		end,
		set_metadata = function(s, t)
			for k, v in pairs(t) do
				s.meta[k] = v
			end
		end,
	}
	MPAPI = {
		Party = { KIND = "party", is_party_lobby = function() return false end },
		LobbyType = { PRIVATE = "private" },
		LobbyFlow = {},
		resolve_ruleset_field = function() return nil end,
		Rulesets = {},
		Gamemodes = {},
		GameModes = {},
		get_current_lobby = function()
			return lob
		end,
		has_server_referee = function()
			return true
		end,
		ui_element = function(b)
			return {
				node = nil,
				as_overlay = function()
					SHOWN = b
				end,
				update = function() end,
			}
		end,
	}
	PVP = {
		id = "p",
		_pvp_kind = "private",
		_pvp_gamemode = "pvp_nemesis",
		LOBBY = { config = {}, deck = {}, setting_choices = {} },
		lobby = { current_mode_parts = function() return {} end },
		UTILS = {
			skip_increment_mode = function()
				return "unmatched"
			end,
		},
		UI = { UTILS = {} },
		RulesetKey = { ALMANAC = "ruleset_mp_almanac" },
		LobbyAccess = { PRIVATE = "private" },
		GamemodeKey = {},
		PVP_GAMEMODES = { pvp_nemesis = {} },
		reset_ready_state = function() end,
		cocktail_recipe = function() return lob.meta.cocktail_recipe end,
		compute_verified_lobby = function() end,
		MatchmakingPolicy = { cocktail_recipe = function() end },
		validate_cocktail_recipe = function(r)
			return r
		end,
		ruleset_display_name = function()
			return "Expanded"
		end,
		lobby_mode_parts = function()
			return {}
		end,
		config = {},
	}
	for _, f in ipairs({
		"lib/lobby_settings",
		"lib/spotlight_cocktails",
		"ui/lobby/options/_widgets",
		"ui/lobby/options/actions",
		"ui/lobby/options/cocktail",
		"ui/lobby/options/screen",
		"ui/lobby/options/workshop",
	}) do
		dofile(M .. f .. ".lua")
	end
	dofile(M .. "pvp_api/flow.lua")
	PVP.LOBBY.config = { ruleset = "ruleset_mp_expanded", back = "Red Deck" }
	PVP.resolve_current_lobby_settings()
	local O = PVP.lobby_opts
	O.build_pane_ref = O.build_pane
	local function options(name, category)
		O.state.cat = category or "decks"
		O.state.focus = "deck_mode"
		O.open()
		local b = SHOWN
		local pane = category == "workshop" and O.wall_description() or O.build_pane()
		O.pane = { node = { n = G.UIT.C, config = { align = "tl" }, nodes = pane.nodes } }
		SHOOT(name, b())
	end
	options("workshop", "workshop")
	options("1_select")
	assert(PVP.set_private_cocktail({ name = "Twelve's Cocktail", decks = { "b_zodiac", "b_painted", "b_mp_gradient" } }))
	options("2_spotlight")
	-- The original Spotlight picker predates the gallery.
	if not G.FUNCS.mp_pvp_cocktail_gallery then
		print("No gallery in this checkout; rendered the inline picker only.")
		return
	end
	G.FUNCS.mp_pvp_cocktail_gallery({ config = { ref_table = { back_func = "mp_pvp_lobby_options" } } })
	SHOOT("3_gallery", SHOWN())

	lob.is_host = false
	PVP.LOBBY.is_host = false
	options("4_guest")
	lob.is_host = true
	PVP.LOBBY.is_host = true
	PVP.set_private_cocktail({
		name = "AthurSamuraiRitterKönig",
		decks = { "b_mp_indigo", "b_mp_violet", "b_erratic" },
	})
	PVP.LOBBY.setting_choices.seed_mode = "set"
	PVP.resolve_current_lobby_settings()
	options("5_long")
	local all = PVP.spotlight_cocktails
	PVP.spotlight_cocktails = function()
		local t = all()
		for i = 1, 3 do
			table.insert(t, 1, t[3])
		end
		return t
	end
	G.FUNCS.mp_pvp_cocktail_gallery({ config = { ref_table = { back_func = "mp_pvp_lobby_options" } } })
	SHOOT("6_paged", SHOWN())
end
