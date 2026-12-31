-- The Lobby Options screen: the gamemode and ruleset in the header with the count of
-- settings changed from standard, the categories down the left, the focused category's
-- rows (or mutator tiles) in the middle, and the focused setting's description on the
-- right. Every player can open it in a private lobby; only the host can change it.
-- Built from the lobby settings schema (lib/lobby_settings.lua) and rebuilt in place on
-- every change, the host's own or a mirrored one (pvp_api/lobby_bridge.lua).

local O = PVP.lobby_opts
local text = O.text

local TILES_PER_ROW = 3

function O.visible_settings(cat, config)
	local list = {}
	for _, setting in ipairs(PVP.LOBBY_SETTINGS) do
		if O.in_category(setting, cat) and PVP.lobby_setting_visible(setting, config) then
			list[#list + 1] = setting
		end
	end
	return list
end

local function category(key)
	for _, cat in ipairs(PVP.LOBBY_SETTING_CATEGORIES) do
		if cat.key == key then
			return cat
		end
	end
end

-- Keeps the shown category and the focused setting pointing at something on screen.
function O.ensure_focus()
	if not category(O.state.cat) then
		O.state.cat = PVP.LOBBY_SETTING_CATEGORIES[1].key
	end
	local rows = O.visible_settings(O.state.cat, PVP.LOBBY.config)
	for _, setting in ipairs(rows) do
		if setting.key == O.state.focus then
			return
		end
	end
	O.state.focus = rows[1] and rows[1].key or nil
end

local function format_arrow(lobby, field, dir, plate_id)
	return {
		n = G.UIT.C,
		config = {
			id = "mp_pvp_" .. field .. (dir < 0 and "_prev" or "_next"),
			align = "cm",
			minw = 0.45,
			minh = 0.85,
			r = 0.1,
			colour = G.C.RED,
			hover = true,
			shadow = true,
			button = "mp_pvp_opt_format",
			ref_table = { lobby = lobby, field = field, dir = dir, plate_id = plate_id },
		},
		nodes = { text(dir < 0 and "<" or ">", 0.5) },
	}
end

local function mode_plates()
	local lobby = MPAPI.get_current_lobby()
	local nodes = {}
	if not lobby then return nodes end
	for _, part in ipairs(PVP.lobby.current_mode_parts(lobby)) do
		local plate = PVP.lobby.build_mode_plate(part)
		local field = part.ruleset_key and "ruleset" or "queue_mode"
		if O.next_format(lobby, field, 1) then
			nodes[#nodes + 1] = format_arrow(lobby, field, -1, plate.config.id)
			nodes[#nodes + 1] = plate
			nodes[#nodes + 1] = format_arrow(lobby, field, 1, plate.config.id)
		else
			plate.config.force_focus = true
			nodes[#nodes + 1] = plate
		end
	end
	return nodes
end

local function verdict(ctx)
	local count = #ctx.changed
	local plate
	if count == 0 then
		plate = { n = G.UIT.C, config = { align = "cm", minh = 0.75, padding = 0.12, r = 0.1, colour = G.C.GREEN, emboss = 0.05 }, nodes = {
			text(localize("k_pvp_opt_standard"), 0.5),
		} }
	else
		plate = { n = G.UIT.C, config = { align = "cm", minh = 0.75, padding = 0.12, r = 0.1, colour = G.C.BLACK, outline = 1, outline_colour = G.C.GOLD }, nodes = {
			text(tostring(count) .. " " .. localize("k_pvp_opt_changed"), 0.5, G.C.GOLD),
		} }
	end
	local nodes = { plate }
	if ctx.editable and (ctx.ruleset_changed or next(ctx.choices)) then
		nodes[#nodes + 1] = {
			n = G.UIT.C,
			config = { align = "cm", minh = 0.75, padding = 0.12, r = 0.1, colour = G.C.BLUE, hover = true, shadow = true, button = "mp_pvp_opt_restore" },
			nodes = { text(localize("k_pvp_opt_restore"), 0.45) },
		}
	end
	return nodes
end

local function header(ctx)
	return { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
		{ n = G.UIT.C, config = { align = "cl", minw = 10 }, nodes = {
			{ n = G.UIT.R, config = { align = "cl", padding = 0.08 }, nodes = mode_plates() },
		} },
		{ n = G.UIT.C, config = { align = "cr", minw = 6.4 }, nodes = {
			{ n = G.UIT.R, config = { align = "cr", padding = 0.1 }, nodes = verdict(ctx) },
		} },
	} }
end

local function rail(ctx)
	local rows = {}
	for _, cat in ipairs(PVP.LOBBY_SETTING_CATEGORIES) do
		rows[#rows + 1] = O.category_button(cat, ctx)
	end
	return { n = G.UIT.C, config = { align = "tm", padding = 0.08 }, nodes = rows }
end

local function list(ctx)
	local cat = category(O.state.cat)
	local settings = O.visible_settings(cat.key, ctx.config)
	local rows = {}
	if #settings == 0 then
		rows[1] = { n = G.UIT.R, config = { align = "cm", padding = 0.3 }, nodes = {
			text(localize("k_pvp_opt_empty"), 0.4, G.C.UI.TEXT_INACTIVE, { shadow = false }),
		} }
	elseif cat.layout == "tiles" then
		local row
		for i, setting in ipairs(settings) do
			if (i - 1) % TILES_PER_ROW == 0 then
				row = { n = G.UIT.R, config = { align = "cm", padding = 0.12 }, nodes = {} }
				rows[#rows + 1] = row
			end
			row.nodes[#row.nodes + 1] = O.setting_tile(setting, ctx)
		end
	else
		for _, setting in ipairs(settings) do
			rows[#rows + 1] = O.setting_row(setting, ctx)
			if setting.key == "deck_mode" then
				rows[#rows + 1] = O.cocktail_panel(ctx)
			end
		end
	end
	return { n = G.UIT.C, config = { align = "tm", minw = 9.2, minh = 6.4, r = 0.1, padding = 0.1, colour = G.C.BLACK }, nodes = rows }
end

local function pane()
	return { n = G.UIT.C, config = { align = "tl", minw = 4.8, maxw = 4.8, minh = 6.4, r = 0.1, padding = 0.15, colour = G.C.BLACK }, nodes = {
		{ n = G.UIT.R, config = { align = "tl" }, nodes = { O.pane.node } },
	} }
end

local function build_screen()
	local ctx = O.context()
	local workshop = category(O.state.cat).layout == "wall"
	return create_UIBox_generic_options({
		contents = {
			{ n = G.UIT.C, config = { align = "cm" }, nodes = {
				header(ctx),
				{ n = G.UIT.R, config = { align = "tm", padding = 0.1 }, nodes = workshop and O.wall(ctx) or { rail(ctx), list(ctx), pane() } },
				{ n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = {
					text(localize(workshop and "k_pvp_workshop_footer" or "k_pvp_opt_footer"), 0.3, G.C.UI.TEXT_INACTIVE, { shadow = false }),
				} },
			} },
		},
	})
end

function O.open()
	O.picker_field = nil
	O.ensure_focus()
	O.pane = MPAPI.ui_element(function()
		if O.state.cat == "workshop" then return O.wall_description() end
		return O.build_pane()
	end)
	O.screen = MPAPI.ui_element(build_screen)
	O.screen:as_overlay()
end

-- A badge goes straight to one list, not through Lobby Options. Keep every
-- choice focusable for its tooltip, including on a guest's read-only screen.
local function build_picker()
	local field, lobby = O.picker_field, MPAPI.get_current_lobby()
	local mode = field == "queue_mode"
	local title = mode and "k_pvp_lobby_gamemode_caption" or "k_pvp_lobby_ruleset_caption"
	local rows = {
		{ n = G.UIT.R, config = { align = "cm", padding = 0.1 }, nodes = { text(localize(title), 0.6) } },
	}
	local editable = O.format_editable(lobby, field)
	local hint
	if not editable then
		hint = lobby and lobby.is_host and mode and "k_pvp_mode_need_server" or "k_pvp_format_host_only"
	end
	for _, key in ipairs(O.format_keys(field)) do
		local part = PVP.lobby_mode_parts(mode and key or nil, not mode and key or nil)[1]
		local plate = PVP.lobby.build_mode_plate(part, true)
		local config = plate.config
		local current = key == PVP.LOBBY.config[field]
		local compatible = lobby and O.format_compatible(lobby, field, key)
		config.id = "mp_pvp_pick_" .. key
		config.minw = 7
		config.hover = true
		config.focus_args = { nav = "wide", snap_to = current }
		if current then
			config.outline_colour = G.C.GOLD
			plate.nodes[#plate.nodes + 1] = { n = G.UIT.C, config = { align = "cm", padding = 0.1 }, nodes = {
				text(localize("k_pvp_format_selected"), 0.35, G.C.GOLD),
			} }
		elseif editable and compatible then
			config.button = "mp_pvp_opt_format"
			config.ref_table = { lobby = lobby, field = field, key = key }
			config.shadow = true
		elseif not compatible then
			config.colour, config.outline_colour = G.C.BLACK, G.C.UI.TEXT_INACTIVE
			hint = hint or "k_pvp_format_almanac"
		end
		rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.07 }, nodes = { plate } }
	end
	if hint then
		rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.1, maxw = 9 }, nodes = {
			text(localize(hint), 0.35),
		} }
	end
	return create_UIBox_generic_options({
		contents = { { n = G.UIT.C, config = { align = "cm" }, nodes = rows } },
	})
end

function O.open_picker(field)
	O.picker_field = field
	O.screen = MPAPI.ui_element(build_picker)
	O.screen:as_overlay()
end

function O.is_open()
	return (G.OVERLAY_MENU and G.OVERLAY_MENU ~= true and O.screen and G.OVERLAY_MENU:get_UIE_by_ID(O.screen:get_id())) and true or false
end

-- A controller keeps its place across a rebuild.
local function snap_focus(id, fallback)
	if id and G.CONTROLLER.HID.controller and G.OVERLAY_MENU then
		local node = G.OVERLAY_MENU:get_UIE_by_ID(id)
		if not node and fallback then node = G.OVERLAY_MENU:get_UIE_by_ID(fallback) end
		if node then
			G.CONTROLLER:snap_to({ node = node })
		end
	end
end

-- Next frame, never inside the click or cycle that asked: those nodes are about to go.
local function later(fn)
	G.E_MANAGER:add_event(Event({
		blocking = false,
		blockable = false,
		func = function()
			fn()
			return true
		end,
	}))
end
O.later = later

function O.refresh()
	if not O.is_open() then
		return
	end
	local screen = O.screen
	later(function()
		if screen == O.screen and O.is_open() then
			local target = G.CONTROLLER.focused and G.CONTROLLER.focused.target
			local config = target and target.config or {}
			local focus_id = config.id or (not O.picker_field and O.state.focus_id)
			-- On host transfer the arrows disappear, but the plate stays.
			local fallback = config.ref_table and config.ref_table.plate_id
			if not O.picker_field then O.ensure_focus() end
			O.screen:update()
			snap_focus(focus_id, fallback)
		end
	end)
end

function O.refresh_pane()
	later(function()
		if not O.picker_field and O.is_open() then
			O.pane:update()
		end
	end)
end
