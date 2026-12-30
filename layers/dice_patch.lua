-- Keep the vanilla keys and card effects; only the odds change.
MPAPI.Layer("dice_patch", {
	reworked_jokers = { "j_oops", "j_8_ball", "j_space" },
	reworked_enhancements = { "m_lucky" },
})

for _, key in ipairs({ "j_8_ball", "j_space" }) do
	MPAPI.ReworkCenter(key, {
		layers = "dice_patch",
		config = { extra = 3 },
	})
end

MPAPI.ReworkCenter("j_oops", {
	layers = "dice_patch",
	config = { extra = 1.75 },
	loc_key = "j_mp_oops_dice_patch",
	loc_vars = function(self, info_queue, card)
		return { vars = { card.ability.extra } }
	end,
	-- Vanilla still doubles the legacy probability table. SMODS cancels
	-- that factor when calculating listed odds, so adjust the table here
	-- rather than applying a second multiplier in mod_probability.
	add_to_deck = function(self, card)
		for key, value in pairs(G.GAME.probabilities) do
			G.GAME.probabilities[key] = value * card.ability.extra / 2
		end
	end,
	remove_from_deck = function(self, card)
		for key, value in pairs(G.GAME.probabilities) do
			G.GAME.probabilities[key] = value * 2 / card.ability.extra
		end
	end,
})

MPAPI.ReworkCenter("m_lucky", {
	layers = "dice_patch",
	config = { mult = 20, p_dollars = 20, pvp_money_odds = 10 },
})

-- Lucky hard-codes 15 in both the payout roll and the tooltip. Route both
-- through the same reworked denominator before other probability modifiers.
local probability_vars_ref = SMODS.get_probability_vars
function SMODS.get_probability_vars(trigger_obj, numerator, denominator, identifier, from_roll, no_mod)
	if identifier == "lucky_money" and not no_mod and PVP.is_layer_active("dice_patch") then
		denominator = G.P_CENTERS.m_lucky.config.pvp_money_odds or denominator
	end
	return probability_vars_ref(trigger_obj, numerator, denominator, identifier, from_roll, no_mod)
end
