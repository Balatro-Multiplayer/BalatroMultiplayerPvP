-- The private lobby's "what are we playing" banner, above the lobby controls: the
-- gamemode and the ruleset, each with its chip and colour from the Create Lobby
-- pillars (ui/main_menu/_mode_chips.lua). Every player sees it; it follows a
-- Lobby Options ruleset change because METADATA_CHANGED rebuilds the view
-- (pvp_api/lobby_bridge.lua).

-- gamemode key -> its name and its MODE_COLOUR / MODE_CHIP_ROW key. Small World
-- and Experimental are absent: their ruleset is the mode, so the banner names it once.
local GAMEMODES = {
	pvp_nemesis = { name_key = "k_pvp_gamemode_nemesis", style = "nemesis" },
	pvp_royale = { name_key = "k_pvp_gamemode_royale", style = "royale" },
	pvp_manhunt = { name_key = "k_pvp_gamemode_manhunt", style = "manhunt" },
	pvp_teams = { name_key = "k_pvp_gamemode_teams", style = "teams" },
}
for _, gamemode in pairs(GAMEMODES) do
	gamemode.desc_key = gamemode.name_key .. "_desc"
end

-- ruleset key -> its MODE_COLOUR / MODE_CHIP_ROW key (nil: no art, a plain plate).
local RULESET_STYLES = {
	ruleset_mp_vanilla = "vanilla",
	ruleset_mp_balanced = "balanced",
	ruleset_mp_expanded = "expanded",
	ruleset_mp_majorleague = "mlba",
	ruleset_mp_smallworld = "smallworld",
}

-- What the banner shows, as plain data: one part per thing to name, in order.
-- A part is { caption_key, name_key + desc_key | ruleset_key, style }. An unknown
-- gamemode (nil before the host's metadata arrives) is left out rather than guessed.
function PVP.lobby_mode_parts(queue_mode, ruleset_key)
	local parts = {}
	local gamemode = queue_mode and GAMEMODES[queue_mode]
	if gamemode then
		parts[#parts + 1] = { caption_key = "k_pvp_lobby_gamemode_caption", name_key = gamemode.name_key, desc_key = gamemode.desc_key, style = gamemode.style }
	end
	if ruleset_key then
		parts[#parts + 1] = { caption_key = "k_pvp_lobby_ruleset_caption", ruleset_key = ruleset_key, style = RULESET_STYLES[ruleset_key] }
	end
	return parts
end

-- A description as tooltip lines: one per line of text, a blank line kept as a
-- spacer, and nil when there is nothing to say.
function PVP.lobby_mode_tooltip_lines(text)
	if type(text) ~= "string" or text:match("^%s*$") then
		return nil
	end
	local lines = {}
	for line in (text:gsub("%s+$", "") .. "\n"):gmatch("(.-)\n") do
		lines[#lines + 1] = line == "" and " " or line
	end
	return lines
end

local function part_tooltip(part)
	local text = part.desc_key and localize(part.desc_key) or PVP.ruleset_description(part.ruleset_key)
	local lines = PVP.lobby_mode_tooltip_lines(text)
	return lines and { text = lines } or nil
end

local function part_node(part, picker)
	local colour = part.style and PVP.MODE_COLOUR[part.style] and HEX(PVP.MODE_COLOUR[part.style]) or G.C.UI.TEXT_INACTIVE
	local name = part.name_key and localize(part.name_key) or PVP.ruleset_display_name(part.ruleset_key) or part.ruleset_key
	local nodes = {}
	local chip_row = part.style and PVP.MODE_CHIP_ROW[part.style]
	if chip_row then
		nodes[#nodes + 1] = { n = G.UIT.C, config = { align = "cm" }, nodes = {
			{ n = G.UIT.O, config = { object = PVP.mode_chip_sprite(chip_row, 0.8) } },
		} }
	end
	local labels = {}
	if not picker then
		labels[1] = { n = G.UIT.R, config = { align = "cm", maxw = 2.5 }, nodes = {
			{ n = G.UIT.T, config = { text = localize(part.caption_key), scale = 0.3, colour = G.C.UI.TEXT_LIGHT } },
		} }
	end
	labels[#labels + 1] = { n = G.UIT.R, config = { align = "cm", maxw = picker and 5 or 2.5 }, nodes = {
		{ n = G.UIT.T, config = { text = name, scale = 0.5, colour = G.C.UI.TEXT_LIGHT, shadow = true } },
	} }
	nodes[#nodes + 1] = { n = G.UIT.C, config = { align = "cm", padding = 0.05 }, nodes = labels }
	return {
		n = G.UIT.C,
		config = {
			align = "cm",
			padding = 0.08,
			r = 0.1,
			minw = 3,
			colour = mix_colours(colour, G.C.BLACK, 0.3),
			outline = 1.2,
			outline_colour = colour,
			on_demand_tooltip = part_tooltip(part),
			id = part.name_key and "pvp_lobby_mode_gamemode" or "pvp_lobby_mode_ruleset",
		},
		nodes = nodes,
	}
end

-- One plate, also the Lobby Options header's (ui/lobby/options/screen.lua).
PVP.lobby.build_mode_plate = part_node

-- Include the host's pending writes, just like the settings mirror. Before the
-- first snapshot only the host knows which mode this lobby was created with.
function PVP.lobby.current_mode_parts(lobby)
	local queue_mode = (lobby:get_metadata(true) or {}).queue_mode or (lobby.is_host and PVP._pvp_gamemode) or nil
	return PVP.lobby_mode_parts(queue_mode, PVP.LOBBY.config.ruleset)
end

function PVP.lobby.build_mode_banner(lobby)
	local parts = PVP.lobby.current_mode_parts(lobby)
	if #parts == 0 then
		return nil
	end
	local nodes = {}
	for _, part in ipairs(parts) do
		local plate = part_node(part)
		if PVP.can_inspect_private_format(lobby) then
			local config = plate.config
			config.button = "mp_pvp_format_picker"
			config.ref_table = { lobby = lobby, field = part.ruleset_key and "ruleset" or "queue_mode" }
			config.hover, config.shadow = true, true
			plate.nodes[#plate.nodes + 1] = { n = G.UIT.C, config = { align = "cm" }, nodes = {
				{ n = G.UIT.T, config = { text = ">", scale = 0.45, colour = G.C.UI.TEXT_LIGHT } },
			} }
		end
		nodes[#nodes + 1] = plate
	end
	return { n = G.UIT.R, config = { align = "cm", padding = 0.1 }, nodes = nodes }
end
