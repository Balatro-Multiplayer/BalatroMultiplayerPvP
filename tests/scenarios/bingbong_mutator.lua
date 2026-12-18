-- Bing Bong mutator on a Red Deck run: Magic Trick is redeemed, a shop buy is copied and
-- Hologram counts both. Offline there's no lobby ruleset, so the layer gets its run-start
-- context directly, as MPAPI.ApplyBans would. Saving is disabled. Needs the Dev mod and
-- BMP_SCENARIO=MultiplayerPvP:bingbong_mutator.
local hologram, bought, shop_area
local before = {}

local function hologram_xmult()
	return hologram and hologram.ability and hologram.ability.x_mult
end

return {
	{
		run = function(S)
			-- Don't touch the player's saves.
			G.F_NO_SAVING = true
			G.SAVE_MANAGER.channel = { push = function() end }
			love.filesystem.remove = function() return true end
			S.check(MPAPI.Layers.bingbong ~= nil, "layer bingbong is registered")
			S.check(PVP.lobby_setting("bingbong") ~= nil, "Bing Bong is a lobby setting")
			S.check(PVP.lobby_setting("bingbong").cat == "mutators", "under Mutators")
			G.GAME.viewed_back = Back(G.P_CENTERS.b_red)
			G.FUNCS.start_run(nil, { stake = 1, seed = "BINGBONG" })
		end,
	},
	{
		wait = 1,
		timeout = 20,
		until_ = function()
			return G.STATE == G.STATES.BLIND_SELECT and G.blind_select ~= nil
		end,
		run = function(S)
			S.check(G.GAME.selected_back.effect.center.key == "b_red", "the run plays the Red Deck")
			S.check(G.GAME.modifiers.mp_bingbong ~= true, "off before the layer runs")
			S.check(not G.GAME.used_vouchers.v_magic_trick, "no Magic Trick before the layer runs")
			MPAPI.Layers.bingbong:calculate({ apply_bans = true })
		end,
	},
	{
		wait = 1,
		run = function(S)
			S.check(G.GAME.modifiers.mp_bingbong == true, "layer turns the effect on")
			S.check(G.GAME.used_vouchers.v_magic_trick == true, "layer redeems Magic Trick")
			S.check(G.GAME.playing_card_rate == 4, "Magic Trick applied: playing cards in shop (rate " .. tostring(G.GAME.playing_card_rate) .. ")")
			local offered = false
			for _, v in ipairs(G.GAME.current_round.voucher or {}) do
				if v == "v_magic_trick" then offered = true end
			end
			S.check(not offered, "Magic Trick not offered in the first shop")
			-- Run start again (as on a save load): no second Magic Trick.
			local count = G.GAME.starting_voucher_count
			MPAPI.Layers.bingbong:calculate({ apply_bans = true })
			S.check(G.GAME.starting_voucher_count == count, "second run start: Magic Trick not given again")
			hologram = SMODS.add_card({ key = "j_hologram" })
			G.GAME.dollars = 200
			-- Temp shop area; buy_from_shop only needs card.area.
			shop_area = CardArea(G.hand.T.x, G.hand.T.y - 3, G.CARD_W * 2, G.CARD_H, { card_limit = 2, type = "shop" })
			before.cards = #G.playing_cards
			bought = create_card("Base", shop_area, nil, nil, nil, nil, nil, "bb_test")
			create_shop_card_ui(bought, bought.ability.set, shop_area)
			bought:set_cost()
			shop_area:emplace(bought)
			G.FUNCS.buy_from_shop({ config = { ref_table = bought, id = "buy" } })
		end,
	},
	{
		wait = 1,
		timeout = 8,
		until_ = function()
			return #G.playing_cards >= before.cards + 2
		end,
		run = function(S)
			S.check(#G.playing_cards == before.cards + 2, "shop buy: 2 cards added (got " .. (#G.playing_cards - before.cards) .. ")")
			S.check(#G.deck.cards == before.cards + 2, "shop buy: both are in the deck pile")
			S.check(hologram_xmult() == 1.5, "shop buy: Hologram X1.5 (got " .. tostring(hologram_xmult()) .. ")")
			shop_area:remove()
		end,
	},
}
