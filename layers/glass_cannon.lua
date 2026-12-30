local GLASS_CANNON_XMULT = 4

MPAPI.Layer("glass_cannon", {
	calculate = PVP.on_run_start("glass_cannon", function()
		local resets = G.GAME.round_resets
		resets.hands = math.max(1, resets.hands - 2)
	end),
})

-- final_scoring_step called after jokers to let the deck rebalance chips/mult
-- (it's where Plasma does its math)
-- so scale the mult on top.
local _back_trigger_effect = Back.trigger_effect
function Back:trigger_effect(args)
	local nu_chip, nu_mult = _back_trigger_effect(self, args)
	if args and args.context == "final_scoring_step" and PVP.is_layer_active("glass_cannon") then
		local base_mult = nu_mult or args.mult
		return nu_chip, base_mult * GLASS_CANNON_XMULT
	end
	return nu_chip, nu_mult
end
