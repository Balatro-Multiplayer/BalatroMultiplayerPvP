-- Discovery is separate from the game's rules. Use the same host permissions
-- as the format plates and recheck them when a stale control is pressed.
local function control(lobby, label, action, colour)
	local enabled = lobby.is_host and action
	return {
		n = G.UIT.C,
		config = {
			align = "cm", padding = 0.08, r = 0.1, colour = colour, maxw = 3.6,
			button = enabled or nil, id = action, ref_table = { lobby = lobby },
			hover = true, shadow = enabled and true or nil, focus_args = enabled and { nav = "wide" } or nil,
			on_demand_tooltip = { text = { localize("k_pvp_listing_tip") } },
		},
		nodes = { { n = G.UIT.T, config = { text = label, scale = 0.35, colour = G.C.UI.TEXT_LIGHT } } },
	}
end

function PVP.lobby.build_listing_controls(lobby)
	local meta = lobby:get_metadata(true)
	local listed = meta.listed == true
	local label = localize("k_pvp_listing") .. ": " .. localize(listed and "k_pvp_opt_on" or "k_pvp_opt_off")
	local rows = { { n = G.UIT.R, config = { align = "cm" }, nodes = {
		control(lobby, label, "mp_pvp_toggle_listing", listed and G.C.GREEN or G.C.BLUE),
	} } }
	if listed then
		local nodes = {}
		local editable = lobby.is_host and meta.ruleset ~= PVP.RulesetKey.ALMANAC
		if editable and meta.player_limit > math.max(2, #lobby:get_players()) then
			nodes[#nodes + 1] = control(lobby, "<", "mp_pvp_limit_down", G.C.BLUE)
		end
		nodes[#nodes + 1] = control(lobby, localize("k_pvp_listing_limit") .. ": " .. meta.player_limit, nil, G.C.BLACK)
		if editable and meta.player_limit < lobby.max_players then
			nodes[#nodes + 1] = control(lobby, ">", "mp_pvp_limit_up", G.C.BLUE)
		end
		rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.04 }, nodes = nodes }
	end
	return { n = G.UIT.C, config = { align = "cm", padding = 0.04 }, nodes = rows }
end

local function edit(e, delta)
	local lobby = e.config.ref_table.lobby
	if not PVP.can_inspect_private_format(lobby) or not lobby.is_host or lobby.group_queue
		or (lobby.server_features or {}).lobby_listing ~= 1 then return end
	local meta = lobby:get_metadata(true)
	if delta then
		if not meta.listed or meta.ruleset == PVP.RulesetKey.ALMANAC then return end
		-- Never wrap a decrement at two into an invitation for fourteen more.
		local limit = meta.player_limit + delta
		if limit < math.max(2, #lobby:get_players()) or limit > lobby.max_players then return end
		lobby:set_metadata({ player_limit = limit })
	elseif meta.listed then
		lobby:set_metadata({ listed = false })
	elseif PVP.private_format_compatible(lobby, meta.queue_mode, meta.ruleset) then
		lobby:set_metadata({ listed = true, player_limit = PVP.listing_limit(lobby, meta.queue_mode, meta.ruleset) })
	end
end

G.FUNCS.mp_pvp_toggle_listing = function(e) edit(e) end
G.FUNCS.mp_pvp_limit_down = function(e) edit(e, -1) end
G.FUNCS.mp_pvp_limit_up = function(e) edit(e, 1) end
