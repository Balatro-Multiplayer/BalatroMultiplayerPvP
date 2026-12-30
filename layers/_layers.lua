PVP.LayerKey = {
	MULTIPLAYER_CONTENT = "multiplayer_content",
	SANDBOX = "sandbox",
}

MPAPI.register_mod_isolation(PVP.id, function()
	return false
end)

-- ----------------------------------------------------------------------------
-- Modifier layers
-- ----------------------------------------------------------------------------
-- MPAPI.MODIFIERS/add_modifier/etc. already exist (identical shape, same "not
-- materialized onto the ruleset" design) -- delegate rather than keep a second
-- copy. modifiers_parse is called from networking/action_handlers.lua and
-- apply_default_modifiers from pvp_api/lobby_bridge.lua's mirror_metadata.
PVP.modifiers_parse = MPAPI.modifiers_parse

PVP.is_layer_active = MPAPI.is_layer_active
PVP.is_any_layer_active = MPAPI.is_any_layer_active

-- apply_bans also runs when a save is loaded. Remember one-shot setup in the
-- saved run, not on the layer (which lives across rematches).
function PVP.on_run_start(key, setup)
	return function(self, context)
		if not context.apply_bans then return end
		G.GAME.mp_layer_setup = G.GAME.mp_layer_setup or {}
		if G.GAME.mp_layer_setup[key] then return end
		G.GAME.mp_layer_setup[key] = true
		setup(self)
	end
end

-- Match the challenge's creation order, including intentional duplicates.
function PVP.grant_starting_jokers(jokers)
	for i, spec in ipairs(jokers) do
		G.E_MANAGER:add_event(Event({
			func = function()
				local card = add_joker(spec.id, spec.edition, i ~= 1)
				if spec.eternal then card:set_eternal(true) end
				if spec.pinned then card.pinned = true end
				if spec.rental then card:set_rental(true) end
				return true
			end,
		}))
	end
end
