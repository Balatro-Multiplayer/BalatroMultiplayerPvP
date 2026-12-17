-- Bing Bong Deck in a real run: shop buy and pack pick get copied, Hologram counts both,
-- other adds don't. Saving is disabled. Needs the Dev mod and
-- BMP_SCENARIO=MultiplayerPvP:bingbong_deck.
local hologram, bought, picked, shop_area
local before = {}

local function hologram_xmult()
	return hologram and hologram.ability and hologram.ability.x_mult
end

local function same_card_count(card)
	local n = 0
	for _, c in ipairs(G.playing_cards) do
		if c.base.id == card.base.id and c.base.suit == card.base.suit and c.config.center == card.config.center then
			n = n + 1
		end
	end
	return n
end

local function shop_card(area, card)
	create_shop_card_ui(card, card.ability.set, area)
	card:set_cost()
	area:emplace(card)
	return card
end

return {
	{
		run = function(S)
			-- Don't touch the player's saves.
			G.F_NO_SAVING = true
			G.SAVE_MANAGER.channel = { push = function() end }
			love.filesystem.remove = function() return true end
			S.check(G.P_CENTERS.b_mp_bingbong ~= nil, "deck b_mp_bingbong is registered")
			G.GAME.viewed_back = Back(G.P_CENTERS.b_mp_bingbong)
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
			S.check(G.GAME.selected_back.effect.center.key == "b_mp_bingbong", "the run plays the Bing Bong Deck")
			S.check(G.GAME.modifiers.mp_bingbong == true, "deck modifier is set")
			S.check(G.GAME.used_vouchers.v_magic_trick == true, "starts with Magic Trick")
			S.check(#G.playing_cards == 52, "starts with 52 cards (got " .. #G.playing_cards .. ")")
			hologram = SMODS.add_card({ key = "j_hologram" })
			S.check(hologram_xmult() == 1, "Hologram starts at X1 (got " .. tostring(hologram_xmult()) .. ")")
			G.GAME.dollars = 200
			-- Temp shop area; buy_from_shop only needs card.area.
			shop_area = CardArea(G.hand.T.x, G.hand.T.y - 3, G.CARD_W * 2, G.CARD_H, { card_limit = 2, type = "shop" })
			before.cards, before.limit = #G.playing_cards, G.deck.config.card_limit
			bought = shop_card(shop_area, create_card("Base", shop_area, nil, nil, nil, nil, nil, "bb_test"))
			S.check(bought.ability.set == "Default", "a playing card is in the shop")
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
			S.check(same_card_count(bought) >= 2, "shop buy: the new card is a copy of the bought one")
			S.check(G.deck.config.card_limit == before.limit + 2, "shop buy: deck size shows +2 (" .. before.limit .. " -> " .. G.deck.config.card_limit .. ")")
			S.check(hologram_xmult() == 1.5, "shop buy: Hologram X1.5 (got " .. tostring(hologram_xmult()) .. ")")
			before.cards, before.limit = #G.playing_cards, G.deck.config.card_limit
			shop_area:remove()
			shop_area = nil
			-- Open it like the Standard Tag does.
			local pack = Card(G.play.T.x + G.play.T.w / 2 - G.CARD_W * 1.27 / 2, G.play.T.y + G.play.T.h / 2 - G.CARD_H * 1.27 / 2, G.CARD_W * 1.27, G.CARD_H * 1.27, G.P_CARDS.empty, G.P_CENTERS.p_standard_normal_1, { bypass_discovery_center = true, bypass_discovery_ui = true })
			pack.cost = 0
			pack.from_tag = true
			G.FUNCS.use_card({ config = { ref_table = pack } })
			pack:start_materialize()
		end,
	},
	{
		wait = 1,
		timeout = 15,
		until_ = function()
			return G.pack_cards ~= nil and #G.pack_cards.cards > 0 and G.STATE ~= G.STATES.SHOP
		end,
		run = function(S)
			picked = G.pack_cards.cards[1]
			S.check(picked.ability.set == "Default" or picked.ability.set == "Enhanced", "Standard Pack holds playing cards")
			G.FUNCS.use_card({ config = { ref_table = picked } })
		end,
	},
	{
		wait = 1,
		timeout = 10,
		until_ = function()
			return #G.playing_cards >= before.cards + 2
		end,
		run = function(S)
			S.check(#G.playing_cards == before.cards + 2, "pack pick: 2 cards added (got " .. (#G.playing_cards - before.cards) .. ")")
			S.check(same_card_count(picked) >= 2, "pack pick: the new card is a copy of the picked one")
			S.check(hologram_xmult() == 2, "pack pick: Hologram X2 (got " .. tostring(hologram_xmult()) .. ")")
			before.cards = #G.playing_cards
			-- Added another way (DNA, Certificate): no copy.
			local other = create_playing_card({ front = G.P_CARDS.S_A, center = G.P_CENTERS.c_base }, G.deck)
			playing_card_joker_effects({ other })
		end,
	},
	{
		wait = 2,
		run = function(S)
			S.check(#G.playing_cards == before.cards + 1, "other source: 1 card, not copied (got " .. (#G.playing_cards - before.cards) .. ")")
			S.check(hologram_xmult() == 2.25, "other source: Hologram X2.25 (got " .. tostring(hologram_xmult()) .. ")")
		end,
	},
}
