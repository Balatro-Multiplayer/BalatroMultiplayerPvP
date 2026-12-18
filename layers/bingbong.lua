-- Bing Bong: playing cards bought from the shop or picked from a pack get a copy.
-- Start with Magic Trick. A lobby mutator; the Bing Bong Deck turns it on too.
-- Shop buys and pack picks mark the card; marked cards are copied on playing_card_added.

PVP.BingBong = {}

local MAGIC_TRICK = "v_magic_trick"

local function is_playing_card(card)
	local set = card and card.ability and card.ability.set
	return set == "Default" or set == "Enhanced"
end

local function active()
	return G.GAME and G.GAME.modifiers and G.GAME.modifiers.mp_bingbong == true
end

-- Turn the effect on for this run.
function PVP.BingBong.enable()
	G.GAME.modifiers.mp_bingbong = true
end

-- Redeem Magic Trick unless the run has it (the deck gives it; saves keep it).
function PVP.BingBong.give_magic_trick()
	if G.GAME.used_vouchers[MAGIC_TRICK] then
		return
	end
	G.GAME.used_vouchers[MAGIC_TRICK] = true
	G.GAME.starting_voucher_count = (G.GAME.starting_voucher_count or 0) + 1
	-- The first shop voucher is already rolled; don't offer what we own.
	local offers = G.GAME.current_round and G.GAME.current_round.voucher
	if type(offers) == "table" then
		for i = #offers, 1, -1 do
			if offers[i] == MAGIC_TRICK then
				if offers.spawn then
					offers.spawn[MAGIC_TRICK] = nil
				end
				table.remove(offers, i)
				G.GAME.current_round.voucher = SMODS.get_next_vouchers(offers)
			end
		end
	end
	G.E_MANAGER:add_event(Event({
		func = function()
			Card.apply_to_run(nil, G.P_CENTERS[MAGIC_TRICK])
			return true
		end,
	}))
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
	card_eval_status_text(copy, "extra", nil, nil, nil, { message = localize("k_duplicated_ex") })
	return copy
end

MPAPI.Layer("bingbong", {
	calculate = function(self, context)
		if context.apply_bans then
			PVP.BingBong.enable()
			PVP.BingBong.give_magic_trick()
		end
	end,
})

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

local calculate_context_ref = SMODS.calculate_context
function SMODS.calculate_context(context, return_table, no_resolve)
	if active() and type(context) == "table" and context.playing_card_added then
		local marked = PVP.BingBong.take_marked(context.cards)
		if #marked > 0 then
			-- Wait until the original is fully added.
			G.E_MANAGER:add_event(Event({
				func = function()
					for _, card in ipairs(marked) do
						PVP.BingBong.add_copy(card)
					end
					return true
				end,
			}))
		end
	end
	return calculate_context_ref(context, return_table, no_resolve)
end
