-- bash scripts/run_pair.sh pair_hostile_takeover
-- Only the host selects the Workshop effects and sells.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()
local taxes, campfire

return P.steps(
	P.connect(),
	P.lobby(PVP.GamemodeKey.PVP_NEMESIS, function(config)
		config.all_must_go = true
		config.bigger_shop = true
		config.back = G.P_CENTERS.b_mp_violet.name
		config.stake = 1
	end),
	P.sync("in_lobby"),
	P.start(),
	P.reach_blind_select(),
	{
		until_ = function()
			-- Sales before the first pairing arrives don't count for Taxes.
			return #G.jokers.cards >= 2 and PVP.current_target_id() ~= nil
		end,
		timeout = 10,
		run = function(S)
			S.check(not G.GAME.challenge and G.GAME.selected_back.effect.center.key == "b_mp_violet", "native Violet")
			S.check(G.GAME.modifiers.mp_violet and G.GAME.modifiers.extra_vouchers == 1, "one extra voucher")
			S.check(G.GAME.shop.joker_max == 3, "one extra shop card")
			S.check(#G.jokers.cards == 2, "exactly two starting Jokers")
			taxes, campfire = unpack(G.jokers.cards)
			S.check(taxes.config.center.key == "j_mp_taxes" and taxes.ability.eternal, "eternal Taxes")
			S.check(campfire.config.center.key == "j_campfire" and campfire.ability.eternal, "eternal Campfire")
		end,
	},
	P.sync("before_sale"),
	P.only("host", {
		run = function()
			local spare = add_joker("j_joker")
			G.FUNCS.sell_card({ config = { ref_table = spare } })
		end,
	}),
	{
		until_ = function()
			if P.role == "host" then return campfire.ability.x_mult > 1 and #G.jokers.cards == 2 end
			return PVP.GAME.enemy.sells_per_ante[1] == 1
		end,
		timeout = 15,
	},
	P.sync("sale_received"),
	P.jump_to_pvp(2),
	P.play_pvp_blind({
		until_ = function()
			return G.STATE == G.STATES.SELECTING_HAND
		end,
		timeout = 60,
		run = function(S)
			local extra = taxes.ability.extra
			S.check(extra.mult == (P.role == "guest" and extra.mult_gain or 0), "only the guest's Taxes grew")
			S.check((campfire.ability.x_mult > 1) == (P.role == "host"), "only the host's Campfire grew")
		end,
	}),
	P.sync("resolved", 180),
	P.snapshot("after_takeover")
)
