SMODS.Atlas({
	key = "pizza",
	path = "j_pizza.png",
	px = 71,
	py = 95,
})

MPAPI.Joker({
	key = "pizza",
	atlas = "pizza",
	rarity = 1,
	cost = 4,
	unlocked = true,
	discovered = true,
	blueprint_compat = false,
	eternal_compat = false,
	perishable_compat = true,
	config = { extra = { discards = 2, discards_nemesis = 1 } },
	-- Shows a display-only copy on the opponent's board (framework wires add/remove_from_deck).
	phantom = true,
	loc_vars = function(self, info_queue, card)
		PVP.UTILS.add_nemesis_info(info_queue)
		return { vars = { card.ability.extra.discards, card.ability.extra.discards_nemesis } }
	end,
	-- The Nemesis ate their Pizza at the end of the PvP blind. If we are still in it, our own
	-- ante-up would take the discards off, so they wait until the round ends (overrides/game.lua).
	receive = function(self, context)
		local discards = context.data
		PVP.RLOG.record(MPAPI.OPCODE.NET_PIZZA, discards, "action:netPizza,discards:" .. tostring(discards))
		if PVP.GAME.in_pvp_blind then
			PVP.GAME.pizza_pending = PVP.GAME.pizza_pending + discards
		else
			PVP.add_pizza_discards(discards)
		end
	end,
	calculate = function(self, card, context)
		if context.mp_end_of_pvp and not context.blueprint and not PVP.is_phantom(card) then
			PVP.add_pizza_discards(card.ability.extra.discards)
			card:remove_from_deck()
			card:start_dissolve({ G.C.RED }, nil, 1.6)
			return {
				send = card.ability.extra.discards_nemesis,
				message = localize("k_eaten_ex"),
				colour = G.C.RED,
			}
		end
	end,
	mp_credits = {
		idea = { "Virtualized" },
		art = { "TheTrueRaven" },
		code = { "Virtualized" },
	},
})
