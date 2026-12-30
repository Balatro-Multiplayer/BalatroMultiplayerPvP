-- The full-width Chaos Lab wall. Both views use the normal Lobby Options
-- toggle, permission checks, focus tracking and metadata publication.
local O = PVP.lobby_opts
local text = O.text

local function row(node, config)
	return { n = G.UIT.R, config = config or { align = "cm" }, nodes = { node } }
end

local function cell(setting, ctx)
	local forced = PVP.lobby_setting_locked(setting, ctx.policy)
	local editable = ctx.editable and not forced
	local on = PVP.lobby_setting_get(setting, ctx.config)
	local id = O.control_id(setting)
	return row({
		n = G.UIT.C,
		config = {
			id = id,
			align = "cm",
			minw = 1.94,
			maxw = 1.94,
			minh = 0.56,
			padding = 0.04,
			r = 0.09,
			colour = forced and G.C.GREY or on and G.C.PURPLE or G.C.BLACK,
			hover = true,
			collideable = true,
			shadow = editable,
			button = editable and "mp_pvp_opt_tile" or nil,
			func = "mp_pvp_opt_track_focus",
			ref_table = { key = setting.key, focus_id = id },
		},
		nodes = { text(O.label(setting), 0.28, on and G.C.WHITE or G.C.UI.TEXT_INACTIVE) },
	}, { align = "cm", padding = 0.025 })
end

function O.wall_description()
	local setting = PVP.lobby_setting(O.state.focus)
	if not setting then return { nodes = {} } end
	local config = PVP.LOBBY.config
	local value = O.value_label(setting, PVP.lobby_setting_get(setting, config))
	if PVP.lobby_setting_locked(setting, PVP.lobby_settings_policy(config.ruleset)) then
		value = value .. " · " .. localize("k_pvp_opt_forced_by") .. " " .. PVP.ruleset_display_name(config.ruleset)
	end
	return {
		nodes = {
			row(text(O.label(setting) .. "  /  " .. value, 0.38, G.C.GOLD)),
			row(text(O.description(setting, config):gsub("\n", " "), 0.34), { align = "cm", maxw = 16 }),
		},
	}
end

local function control(id, label, colour, button, ref)
	return {
		n = G.UIT.C,
		config = {
			id = id,
			align = "cm",
			padding = 0.1,
			r = 0.1,
			hover = true,
			shadow = true,
			colour = colour,
			button = button,
			ref_table = ref,
		},
		nodes = { text(label, 0.35) },
	}
end

function O.wall(ctx)
	local columns = {}
	for _, group in ipairs(PVP.WORKSHOP) do
		local title = text(localize("k_pvp_group_" .. group.key), 0.3, G.C.GOLD)
		local cells = { row(title, { align = "cm", minh = 0.48, maxw = 1.94 }) }
		for _, key in ipairs(group.items) do
			local setting = PVP.lobby_setting(key)
			if PVP.lobby_setting_visible(setting, ctx.config) then cells[#cells + 1] = cell(setting, ctx) end
		end
		columns[#columns + 1] = { n = G.UIT.C, config = { align = "tm", padding = 0.02 }, nodes = cells }
	end
	local back = { key = "mutators", focus_id = "mp_pvp_opt_cat_mutators" }
	local label = "< " .. localize("k_pvp_cat_mutators")
	local controls = {
		control("mp_pvp_workshop_back", label, G.C.RED, "mp_pvp_opt_category", back),
		{ n = G.UIT.C, config = { align = "cm", minw = 10 }, nodes = { text(localize("k_pvp_cat_workshop"), 0.45) } },
	}
	if ctx.editable then
		local clear = localize("k_pvp_workshop_clear")
		controls[#controls + 1] = control("mp_pvp_clear_workshop", clear, G.C.BLUE, "mp_pvp_opt_clear_workshop")
	end
	local grid = { align = "tm", minh = 4.7, padding = 0.03, colour = G.C.L_BLACK, r = 0.1 }
	local rows = {
		{ n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = controls },
		{ n = G.UIT.R, config = grid, nodes = columns },
		row(O.pane.node, { align = "cm", minh = 0.9 }),
	}
	return { { n = G.UIT.C, config = { align = "tm", minh = 6.4, padding = 0.06 }, nodes = rows } }
end
