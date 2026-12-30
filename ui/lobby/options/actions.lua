-- Lobby Options handlers. Every change goes through the lobby settings schema
-- (lib/lobby_settings.lua), is published in the lobby metadata, and rebuilds the screen.

local O = PVP.lobby_opts

local function publish()
	local lobby = MPAPI.get_current_lobby()
	if lobby and lobby.is_host then
		return lobby:set_metadata(PVP.pvp_lobby_metadata(PVP._pvp_gamemode, PVP._pvp_kind))
	end
end

local function changed(setting)
	PVP.resolve_current_lobby_settings()
	if setting then
		O.state.focus = setting.key
	end
	publish()
	O.refresh()
end

-- The setting a widget names, when the host may change it.
local function editable_setting(key)
	local setting = key and PVP.lobby_setting(key)
	if not (setting and O.can_edit()) then
		return nil
	end
	local config = PVP.LOBBY.config
	if not PVP.lobby_setting_visible(setting, config) or PVP.lobby_setting_locked(setting, PVP.lobby_settings_policy(config.ruleset)) then
		return nil
	end
	return setting
end

-- nil releases a pin, even if the old choice happened to match today's default.
local function choose(key, value)
	local setting = editable_setting(key)
	if not setting then return end
	if value ~= nil and not (PVP.lobby_setting_accepts(setting, value) and O.value_available(setting, value)) then return end
	local choices = PVP.LOBBY.setting_choices
	choices[key] = value
	if key == "seed_mode" and value == "set" and choices.custom_seed == nil
		and not PVP.lobby_settings_policy(PVP.LOBBY.config.ruleset).custom_seed then
		-- Roll once on the host, never during resolution on each client.
		choices.custom_seed = generate_starting_seed()
	end
	O.state.focus_id = O.control_id(setting)
	changed(setting)
end

-- From create_option_cycle: args.cycle_config is the cycle's own args (widgets.lua).
G.FUNCS.mp_pvp_opt_cycle = function(args)
	local cycle = args.cycle_config
	local value = cycle.setting_values[args.to_key]
	if value ~= nil then choose(cycle.setting_key, value) end
end

G.FUNCS.mp_pvp_opt_tile = function(e)
	local setting = editable_setting(e.config.ref_table.key)
	if not setting then
		return
	end
	choose(setting.key, not PVP.lobby_setting_get(setting, PVP.LOBBY.config))
end

G.FUNCS.mp_pvp_opt_reset = function(e)
	choose(e.config.ref_table.key, nil)
end

G.FUNCS.mp_pvp_opt_restore = function()
	if not O.can_edit() then
		return
	end
	PVP.LOBBY.setting_choices = {}
	PVP.LOBBY.config.ruleset = PVP.LOBBY_STANDARD_RULESET
	changed()
end

G.FUNCS.mp_pvp_opt_clear_workshop = function()
	if not O.can_edit() then return end
	for _, setting in ipairs(PVP.LOBBY_SETTINGS) do
		if setting.cat == "workshop" then PVP.LOBBY.setting_choices[setting.key] = nil end
	end
	O.state.focus_id = "mp_pvp_clear_workshop"
	changed()
end

G.FUNCS.mp_pvp_opt_category = function(e)
	O.state.cat = e.config.ref_table.key
	O.state.focus = nil
	O.state.focus_id = O.state.cat == "workshop" and "mp_pvp_workshop_back" or e.config.ref_table.focus_id
	O.refresh()
end

-- The badge pickers and Options arrows share the same order and eligibility.
function O.format_keys(field)
	if field == "queue_mode" then return PVP.PRIVATE_LOBBY_MODES end
	if field == "ruleset" then
		local R = PVP.RulesetKey
		return { R.VANILLA, R.BALANCED, R.EXPANDED, R.ALMANAC, R.SMALLWORLD }
	end
	return {}
end

function O.format_editable(lobby, field)
	if field == "queue_mode" then return PVP.can_switch_private_lobby_mode(lobby) end
	return field == "ruleset" and PVP.can_inspect_private_format(lobby) and lobby.is_host
end

function O.format_compatible(lobby, field, key)
	local config = PVP.LOBBY.config
	return PVP.private_format_compatible(lobby,
		field == "queue_mode" and key or config.queue_mode,
		field == "ruleset" and key or config.ruleset)
end

-- A full lap without an alternative (e.g. Almanac) means no arrows.
function O.next_format(lobby, field, dir)
	if not O.format_editable(lobby, field) then return end
	local keys = O.format_keys(field)
	local current = PVP.LOBBY.config[field]
	for i, key in ipairs(keys) do
		if key == current then
			for step = 1, #keys - 1 do
				local candidate = keys[(i - 1 + dir * step) % #keys + 1]
				if O.format_compatible(lobby, field, candidate) then return candidate end
			end
		end
	end
end

local function select_format(lobby, field, key)
	if not key or key == PVP.LOBBY.config[field] then return false end
	if field == "queue_mode" then
		-- Only a game mode change requests the atomic readiness reset.
		return PVP.set_private_lobby_mode(key)
	end
	for _, ruleset in ipairs(O.format_keys("ruleset")) do
		if key == ruleset and O.format_compatible(lobby, field, key) then
			PVP.LOBBY.config.ruleset = key
			PVP.resolve_current_lobby_settings()
			if publish() == false then
				PVP.mirror_lobby_metadata(lobby)
				return false
			end
			return true
		end
	end
	return false
end

G.FUNCS.mp_pvp_format_picker = function(e)
	local ref = e.config.ref_table
	if PVP.can_inspect_private_format(ref.lobby) and #O.format_keys(ref.field) > 0 then
		O.open_picker(ref.field)
	end
end

G.FUNCS.mp_pvp_opt_format = function(e)
	local ref = e.config.ref_table
	local lobby, field = ref.lobby, ref.field
	if not O.format_editable(lobby, field) then return end
	local key = ref.dir and O.next_format(lobby, field, ref.dir) or ref.key
	if not select_format(lobby, field, key) then return end
	if ref.dir then
		O.state.focus_id = e.config.id
		O.refresh()
	else
		G.FUNCS.exit_overlay_menu()
	end
end

-- Hover or controller focus on a row or tile points the description pane at it.
G.FUNCS.mp_pvp_opt_track_focus = function(e)
	local ref = e.config.ref_table
	local active = false
	for _, node in ipairs(G.CONTROLLER.collision_list or {}) do
		if node == e then
			active = true
			break
		end
	end
	if not active then
		local target = G.CONTROLLER.focused and G.CONTROLLER.focused.target
		while target do
			if target == e then
				active = true
				break
			end
			target = target.parent
		end
	end
	if e.UIT == G.UIT.R then
		e.config.colour = O.state.focus == ref.key and G.C.L_BLACK or G.C.CLEAR
	end
	if active and O.state.focus ~= ref.key then
		O.state.focus = ref.key
		O.refresh_pane()
	end
	if active and G.CONTROLLER.HID.controller then
		O.state.focus_id = ref.focus_id
	end
end

G.FUNCS.mp_pvp_seed_overlay = function()
	if not editable_setting("custom_seed") then
		return
	end
	local lobby = MPAPI.get_current_lobby()
	local current = PVP.LOBBY.config.custom_seed
	PVP.LOBBY.temp_seed = (current and current ~= "random") and current or ""
	G.FUNCS.overlay_menu({
		definition = create_UIBox_generic_options({
			back_func = "mp_pvp_lobby_options",
			contents = { { n = G.UIT.R, config = { align = "cm", padding = 0.1 }, nodes = {
				create_text_input({
					max_length = 8,
					all_caps = true,
					ref_table = PVP.LOBBY,
					ref_value = "temp_seed",
					prompt_text = localize("k_enter_seed"),
					keyboard_offset = 4,
					callback = function()
						local seed = PVP.LOBBY.temp_seed
						if MPAPI.get_current_lobby() == lobby and seed and seed ~= "" then choose("custom_seed", seed) end
					end,
				}),
				{ n = G.UIT.T, config = { text = localize("k_enter_to_save"), scale = 0.3, colour = G.C.UI.TEXT_LIGHT } },
			} } },
		}),
	})
end
