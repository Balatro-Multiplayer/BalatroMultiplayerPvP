SMODS.Atlas({
	key = "b_bingbong",
	path = "b_bingbong.png",
	px = 71,
	py = 95,
})

-- Bing Bong Deck: playing cards bought from the shop or picked from a pack get a copy.
-- Shop buys and pack picks mark the card; the deck copies marked cards on playing_card_added.

PVP.BingBong = {}

local function is_playing_card(card)
	local set = card and card.ability and card.ability.set
	return set == "Default" or set == "Enhanced"
end

local function active()
	return G.GAME and G.GAME.modifiers and G.GAME.modifiers.mp_bingbong == true
end

-- Mark a card from a shop buy or pack pick.
function PVP.BingBong.mark(card)
	if active() and is_playing_card(card) then
		card.mp_bingbong_source = true
	end
end

-- Return and clear the marked cards (`cards` may hold `true` placeholders).
function PVP.BingBong.take_marked(cards)
	local marked = {}
	for _, card in ipairs(cards or {}) do
		if type(card) == "table" and card.mp_bingbong_source then
			card.mp_bingbong_source = nil
			marked[#marked + 1] = card
		end
	end
	return marked
end

-- Add a copy to the deck, like DNA. Fires playing_card_added so Hologram counts it.
function PVP.BingBong.add_copy(card)
	G.playing_card = (G.playing_card and G.playing_card + 1) or 1
	local copy = copy_card(card, nil, nil, G.playing_card)
	copy.mp_bingbong_source = nil
	copy:add_to_deck()
	G.deck.config.card_limit = G.deck.config.card_limit + 1
	table.insert(G.playing_cards, copy)
	G.deck:emplace(copy)
	playing_card_joker_effects({ copy })
	return copy
end

local buy_from_shop_ref = G.FUNCS.buy_from_shop
G.FUNCS.buy_from_shop = function(e)
	PVP.BingBong.mark(e and e.config and e.config.ref_table)
	return buy_from_shop_ref(e)
end

local use_card_ref = G.FUNCS.use_card
G.FUNCS.use_card = function(e, mute, nosave)
	local card = e and e.config and e.config.ref_table
	if card and G.pack_cards and card.area == G.pack_cards then
		PVP.BingBong.mark(card)
	end
	return use_card_ref(e, mute, nosave)
end

SMODS.Back({
	key = "bingbong",
	atlas = "b_bingbong",
	pos = { x = 0, y = 0 },
	config = { vouchers = { "v_magic_trick" } },
	mp_credits = { art = { "Acheros" }, code = { "Acheros" } },
	apply = function(self, back)
		G.GAME.modifiers.mp_bingbong = true
	end,
	calculate = function(self, back, context)
		if not context.playing_card_added then
			return
		end
		local marked = PVP.BingBong.take_marked(context.cards)
		if #marked == 0 then
			return
		end
		-- Wait until the original is fully added.
		G.E_MANAGER:add_event(Event({
			func = function()
				for _, card in ipairs(marked) do
					PVP.BingBong.add_copy(card)
				end
				return true
			end,
		}))
		return { message = localize("k_duplicated_ex") }
	end,
})
