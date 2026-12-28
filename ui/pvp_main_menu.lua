-- Private play and matchmaking are the two main paths. Practice stays available offline.

PVP.main_menu = PVP.main_menu or { buttons = {}, initialized = false }

-- Distinct teal for the Leaderboard button (matches Speed).
local _leaderboard_colour = { 0.20, 0.74, 0.72, 1 }

local function connected_button(args)
	args.button = args.button or args.id
	args.col = true
	args.enabled = MPAPI.is_connected
	return MPAPI.disableable_button(args)
end

local function set_search_action(args, searching)
	args.label = { searching and localize("b_cancel_search_cap") or localize("k_matchmaking"):upper() }
	args.button = searching and "mp_pvp_cancel_queue" or "mp_pvp_find_game"
	args.colour = searching and G.C.RED or G.C.BLUE
end

function PVP.main_menu.create_buttons()
	local M = PVP.main_menu
	if M.initialized then
		return
	end
	local b = M.buttons

	b.friends = connected_button({
		id = "mp_pvp_play_with_friends",
		label = { localize("b_pvp_play_with_friends_cap") },
		colour = G.C.GREEN,
		minw = 5.7,
		minh = 1.55,
		scale = 0.6,
	})
	b.clipboard = connected_button({
		id = "mp_pvp_join_lobby_from_clipboard",
		label = { localize("b_join_lobby_clipboard"):upper() },
		colour = G.C.PURPLE,
		minw = 5.7,
		minh = 0.6,
		scale = 0.4,
	})
	if MPAPI.list_lobbies and MPAPI.join_listed_lobby then
		b.public_lobbies = connected_button({
			id = "mp_pvp_public_lobbies",
			label = { localize("b_pvp_public_lobbies") },
			colour = G.C.BLUE,
			minw = 5.7,
			minh = 0.6,
			scale = 0.4,
		})
	end
	M.find_game_args = {
		id = "mp_pvp_find_game",
		minw = 5.7,
		minh = 1.55,
		scale = 0.6,
	}
	set_search_action(M.find_game_args, PVP._is_searching())
	b.find_game = connected_button(M.find_game_args)
	b.practice = MPAPI.disableable_button({
		id = "mp_pvp_practice",
		button = "mp_pvp_practice",
		colour = G.C.ORANGE,
		minw = 3.3,
		minh = 0.72,
		label = { localize("b_practice_cap") },
		scale = 0.45,
		col = true,
		-- Practice is fully local (MPAPI.create_local_lobby) -- no server needed.
		enabled = true,
	})
	b.leaderboard = connected_button({
		id = "mp_pvp_leaderboard",
		button = "mp_pvp_open_leaderboard",
		colour = _leaderboard_colour,
		minw = 3.3,
		minh = 0.72,
		label = { localize("b_leaderboard_cap") },
		scale = 0.45,
	})

	-- The overlay can stay open through a disconnect. Refresh its actions too.
	b.create_lobby = connected_button({
		id = "mp_pvp_create_lobby_nemesis",
		label = localize("b_create_lobby_cap"),
		colour = G.C.GREEN,
		minw = 4.5,
		minh = 1.45,
		scale = 0.6,
	})
	b.more_modes = connected_button({
		id = "mp_pvp_create_lobby",
		label = { localize("b_pvp_more_modes_cap") },
		colour = G.C.BLUE,
		minw = 4.5,
		minh = 0.65,
		scale = 0.4,
	})
	b.party = connected_button({
		id = "mp_pvp_create_lobby_party",
		label = { localize("b_pvp_matchmaking_party_cap") },
		func = "mp_pvp_party_tooltip",
		colour = HEX(PVP.MODE_COLOUR.party),
		minw = 4.5,
		minh = 0.65,
		scale = 0.4,
	})
	b.paste = connected_button({
		id = "mp_pvp_paste_lobby_code",
		button = "mp_pvp_join_lobby_from_clipboard",
		label = { localize("b_pvp_paste_join_cap") },
		colour = G.C.PURPLE,
		minw = 2.65,
		minh = 0.65,
		scale = 0.4,
	})
	b.join = connected_button({
		id = "mp_pvp_join_lobby_confirm",
		label = { localize("b_pvp_join_cap") },
		colour = G.C.RED,
		minw = 1.4,
		minh = 0.65,
		scale = 0.45,
	})
	M.initialized = true
end

PVP.update_main_menu_buttons = function()
	local M = PVP.main_menu
	for _, button in pairs(M.buttons) do
		button:update()
	end
end

-- Swap Matchmaking between search / cancel (called by queue.lua).
PVP._show_searching_state = function(searching)
	local M = PVP.main_menu
	if not M.initialized or not M.find_game_args then
		return
	end
	set_search_action(M.find_game_args, searching)
	M.buttons.find_game:update()
end

PVP.build_pre_lobby_ui = function()
	PVP.main_menu.create_buttons()
	MPAPI.set_logo_offset(0, true)
	local b = PVP.main_menu.buttons
	-- Back from a group queue's public match without having made it home
	-- (still in a run, or the automatic return gave up): offer it here.
	local Group = MPAPI.matchmaking and MPAPI.matchmaking.group
	local pending = Group and Group.pending_return and Group.pending_return(PVP.id)
	local return_row = { n = G.UIT.R, config = { align = "cm" }, nodes = {} }
	if pending then
		return_row = { n = G.UIT.R, config = { align = "cm", padding = 0.1 }, nodes = {
			UIBox_button({
				id = "mp_pvp_group_return",
				button = "mp_pvp_group_return",
				label = { localize("b_group_return_to_lobby") .. " " .. tostring(pending.home_code) },
				colour = G.C.GREEN,
				minw = 5,
				minh = 0.8,
				scale = 0.5,
			}),
		} }
	end
	return {
		n = G.UIT.ROOT,
		config = { align = "cm", colour = G.C.CLEAR },
		nodes = {
			{
				n = G.UIT.C,
				config = { align = "bm" },
				nodes = {
					return_row,
					{
						n = G.UIT.R,
						config = { align = "cm", padding = 0.1, r = 0.1, emboss = 0.1, colour = G.C.L_BLACK, mid = true },
						nodes = {
							b.friends.node,
							b.find_game.node,
							{
								n = G.UIT.C,
								config = { align = "cm", padding = 0.05 },
								nodes = {
									{ n = G.UIT.R, config = { align = "cm" }, nodes = { b.practice.node } },
									{ n = G.UIT.R, config = { align = "cm" }, nodes = { b.leaderboard.node } },
								},
							},
						},
					},
					{ n = G.UIT.R, config = { align = "cl", padding = 0.1 }, nodes = {
						b.clipboard.node, b.public_lobbies and b.public_lobbies.node,
					} },
				},
			},
		},
	}
end

-- Servers without metadata_ready can only set the mode at creation.
G.FUNCS.mp_pvp_create_lobby = function()
	G.FUNCS.exit_overlay_menu()
	MPAPI.pages.show("pvp_game_select", { intent = "create_lobby" })
end

G.FUNCS.mp_pvp_create_lobby_nemesis = function()
	G.FUNCS.exit_overlay_menu()
	PVP.pvp_create_private_lobby(PVP.GamemodeKey.PVP_NEMESIS)
end

G.FUNCS.mp_pvp_create_lobby_royale = function()
	G.FUNCS.exit_overlay_menu()
	PVP.pvp_create_private_lobby("pvp_royale")
end

G.FUNCS.mp_pvp_create_lobby_manhunt = function()
	G.FUNCS.exit_overlay_menu()
	PVP.pvp_create_private_lobby("pvp_manhunt")
end

G.FUNCS.mp_pvp_create_lobby_teams = function()
	G.FUNCS.exit_overlay_menu()
	PVP.pvp_create_private_lobby("pvp_teams")
end

G.FUNCS.mp_pvp_create_lobby_party = function()
	G.FUNCS.exit_overlay_menu()
	PVP.pvp_create_party_lobby()
end

-- UIBox_button forwards func but not tooltip fields. Attach once per build,
-- including when the connection changes while Friends is open.
G.FUNCS.mp_pvp_party_tooltip = function(e)
	local group = MPAPI.matchmaking.group
	e.config.on_demand_tooltip = { text = {
		localize("k_pvp_party_1") .. " " .. localize("k_pvp_party_2"),
		localize("k_pvp_party_3"),
		localize("b_players") .. ": " .. group.MIN_SIZE .. "-" .. group.MAX_SIZE,
	} }
	e.config.func = nil
end

-- ── Play with Friends ──────────────────────────────────────────────────────
-- Keep the input's actual ref_table: the node returned by get_UIE_by_ID is a
-- wrapper, not the node create_text_input writes to.
local lobby_code = { text = "" }
local CODE_LENGTH = 6

G.FUNCS.mp_pvp_play_with_friends = function()
	PVP.main_menu.create_buttons()
	local b = PVP.main_menu.buttons
	local ui = PVP.UI.UTILS
	local function caption(text, scale)
		return ui.create_row({ align = "cm", padding = 0.05 }, {
			ui.create_text_node(text, { scale = scale, colour = G.C.UI.TEXT_LIGHT, shadow = true }),
		})
	end

	lobby_code.text = ""
	local code_input = create_text_input({
		id = "mp_pvp_lobby_code_input",
		ref_table = lobby_code,
		ref_value = "text",
		prompt_text = localize("k_lobby_code_cap"),
		max_length = CODE_LENGTH,
		all_caps = true,
		w = 4,
		h = 0.6,
	})

	local host = ui.create_column({ align = "cm", padding = 0.1 }, {
		ui.create_row({ align = "cm" }, { b.create_lobby.node }),
		ui.create_row({ align = "cm" }, { b.more_modes.node }),
		ui.create_row({ align = "cm" }, { b.party.node }),
	})
	local join = ui.create_column({ align = "cm", padding = 0.15, r = 0.2, colour = G.C.BLACK }, {
		caption(localize("k_join_lobby_cap"), 0.5),
		ui.create_row({ align = "cm" }, { code_input }),
		ui.create_row({ align = "cm", padding = 0.1 }, { b.paste.node, b.join.node }),
	})
	G.FUNCS.overlay_menu({
		definition = create_UIBox_generic_options({
			snap_back = true,
			contents = {
				caption(localize("b_pvp_play_with_friends_cap"), 0.65),
				ui.create_row({ align = "cm", padding = 0.2 }, { host, join }),
			},
		}),
	})
end

-- TAB+J opens the same input; TAB+V still joins immediately.
G.FUNCS.mp_pvp_join_lobby_by_code = G.FUNCS.mp_pvp_play_with_friends

G.FUNCS.mp_pvp_join_lobby_confirm = function()
	local text = lobby_code.text:gsub("%s", "")
	if #text > 0 and MPAPI.is_connected() then
		G.FUNCS.exit_overlay_menu()
		PVP.pvp_join_lobby(text)
	end
end

-- Both buttons and TAB+V read once, on demand. Only send a plausible code
-- (Nakama lobby/rpc.ts: five or six characters, excluding I, O and zero).
G.FUNCS.mp_pvp_join_lobby_from_clipboard = function()
	if not MPAPI.is_connected() then return end
	local code = (love.system.getClipboardText and love.system.getClipboardText()) or ""
	code = code:gsub("%s", ""):upper()
	if #code < 5 or #code > CODE_LENGTH or not code:match("^[A-HJ-NP-Z1-9]+$") then
		attention_text({
			text = localize("k_pvp_no_clipboard_code"), scale = 0.5, hold = 1.5,
			major = G.ROOM_ATTACH, offset = { x = 0, y = -3.5 },
		})
		return
	end
	G.FUNCS.exit_overlay_menu()
	PVP.pvp_join_lobby(code)
end

-- ── Practice overlay ─────────────────────────────────────────────────────────
-- Ruleset picker, not a gamemode picker: Royale/Nemesis both resolve to the same
-- ruleset_mp_vanilla + gamemode_mp_attrition as plain Vanilla and have no distinguishing
-- mechanic with a single practice player (see PVP._start_practice's header comment), so
-- they're intentionally not offered here.
-- Pillar page: ui/main_menu/game_select.lua; each pillar presses the per-mode handler below,
-- which opens the run setup screen (deck, stake, seed) for that ruleset.
G.FUNCS.mp_pvp_practice = function()
	MPAPI.pages.show("pvp_game_select", { intent = "practice" })
end

G.FUNCS.mp_pvp_practice_balanced = function()
	PVP.open_practice_setup(PVP.RulesetKey.BALANCED)
end

G.FUNCS.mp_pvp_practice_expanded = function()
	PVP.open_practice_setup(PVP.RulesetKey.EXPANDED)
end

G.FUNCS.mp_pvp_practice_vanilla = function()
	PVP.open_practice_setup(PVP.RulesetKey.VANILLA)
end

G.FUNCS.mp_pvp_practice_smallworld = function()
	PVP.open_practice_setup(PVP.RulesetKey.SMALLWORLD)
end

-- ── Replay/Spectate overlay ───────────────────────────────────────────────
-- §22.2/§22.3: a small picker routing to the two list screens
-- (ui/replay/replay_browser.lua, ui/replay/spectate_browser.lua), same
-- overlay style as the Practice/Create Lobby pickers above.
G.FUNCS.mp_pvp_open_replay_menu = function()
	G.FUNCS.overlay_menu({
		definition = create_UIBox_generic_options({
			contents = {
				{ n = G.UIT.R, config = { align = "cm", padding = 0.1 }, nodes = {
					{ n = G.UIT.T, config = { text = "Replay / Spectate", scale = 0.6, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
				} },
				{
					n = G.UIT.R,
					config = { align = "cm", padding = 0.1 },
					nodes = {
						{ n = G.UIT.C, config = { align = "cm", padding = 0.08 }, nodes = {
							UIBox_button({ button = "mp_pvp_open_replay_browser_from_menu", label = { "My", "Replays" }, colour = G.C.BLUE, minw = 2.5, minh = 2.0, scale = 0.5, col = true }),
						} },
						{ n = G.UIT.C, config = { align = "cm", padding = 0.08 }, nodes = {
							UIBox_button({ button = "mp_pvp_open_spectate_browser_from_menu", label = { "Spectate" }, colour = G.C.PURPLE, minw = 2.5, minh = 2.0, scale = 0.5, col = true }),
						} },
					},
				},
			},
		}),
	})
end

G.FUNCS.mp_pvp_open_replay_browser_from_menu = function()
	G.FUNCS.exit_overlay_menu()
	G.FUNCS.mp_pvp_open_replay_browser()
end

G.FUNCS.mp_pvp_open_spectate_browser_from_menu = function()
	G.FUNCS.exit_overlay_menu()
	G.FUNCS.mp_pvp_open_spectate_browser()
end
