SMODS.Atlas({
	key = "lets_go_gambling",
	path = "j_lets_go_gambling.png",
	px = 71,
	py = 95,
})

MPAPI.Joker({
	key = "lets_go_gambling",
	atlas = "lets_go_gambling",
	rarity = 2,
	cost = 6,
	unlocked = true,
	discovered = true,
	blueprint_compat = true,
	eternal_compat = true,
	perishable_compat = true,
	config = { extra = { odds = 4, xmult = 4, dollars = 10, nemesis_odds = 4, nemesis_dollars = 10 } },
	-- Shows a display-only copy on the opponent's board (framework wires add/remove_from_deck).
	phantom = true,
	-- Opponent receives the "misfire": their showcase copy juices up and they lose dollars
	-- (was action_lets_go_gambling_nemesis).
	receive = function(self, context)
		local copy = PVP.UTILS.get_phantom_joker("j_mp_lets_go_gambling")
		if copy then copy:juice_up() end
		ease_dollars(copy and copy.ability and copy.ability.extra and copy.ability.extra.nemesis_dollars or 5)
	end,
	loc_vars = function(self, info_queue, card)
		local numerator, denominator =
			SMODS.get_probability_vars(card, 1, card.ability.extra.odds, "j_mp_lets_go_gambling")
		local nem_numerator, nem_denominator =
			SMODS.get_probability_vars(card, 1, card.ability.extra.nemesis_odds, "j_mp_lets_go_gambling_misfire")
		return {
			vars = {
				numerator,
				denominator,
				card.ability.extra.xmult,
				card.ability.extra.dollars,
				nem_numerator,
				nem_denominator,
				card.ability.extra.nemesis_dollars,
			},
		}
	end,
	calculate = function(self, card, context)
		if
			context.cardarea == G.jokers
			and context.joker_main
			and not PVP.is_phantom(card)
		then
			local returns = nil
			local money_hit = SMODS.pseudorandom_probability(card, "j_mp_lets_go_gambling", 1, card.ability.extra.odds)
			local xmult_hit = money_hit
			if PVP.is_pvp_boss() then
				-- Keyed by hands left so both players' last hands match, even with different hand counts.
				xmult_hit = SMODS.pseudorandom_probability(
					card,
					"j_mp_lets_go_gambling_xmult"
						.. PVP.order_round_based(true)
						.. "_"
						.. G.GAME.current_round.hands_left,
					1,
					card.ability.extra.odds,
					"j_mp_lets_go_gambling"
				)
			end
			if money_hit or xmult_hit then
				returns = {}
				returns.x_mult = xmult_hit and card.ability.extra.xmult or nil
				returns.dollars = money_hit and card.ability.extra.dollars or nil
			end
			if
				PVP.is_pvp_boss()
				and SMODS.pseudorandom_probability(
					card,
					"j_mp_lets_go_gambling_misfire",
					1,
					card.ability.extra.nemesis_odds
				)
			then
				returns = returns or {}
				returns.send = true
				returns.message = localize("k_oops_ex")
			end
			return returns
		end
	end,
	mp_credits = {
		idea = { "Dr. Monty" },
		art = { "Carter" },
		code = { "Virtualized" },
	},
})
