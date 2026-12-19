local blind_states_to_skip = {
	["Hidden"] = true,
	["Defeated"] = true,
	["Skipped"] = true,
}
local blind_states_path = { "Small", "Big", "Boss" }

-- The blind being played, or the next one to play. Not G.GAME.blind_on_deck: that
-- only moves on when blind select is built, so in the shop it is still the last blind.
function PVP.UTILS.next_blind_slot()
	for _, blind_type in ipairs(blind_states_path) do
		local state = G.GAME.round_resets.blind_states[blind_type]
		if state and not blind_states_to_skip[state] then return blind_type end
	end
	return "Small"
end

function PVP.UTILS.get_blind_to_display(blind)
	if blind then return blind end
	if not G.GAME then return "bl_small" end
	return G.GAME.round_resets.blind_choices[PVP.UTILS.next_blind_slot()] or "bl_small"
end
