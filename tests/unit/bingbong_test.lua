-- Bing Bong Deck (objects/decks/DD_bingbong.lua): shop buys and pack picks are copied once.
-- Run from the repo root: luajit tests/unit/bingbong_deck_test.lua
local failures = 0
local function check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end

local back_def
SMODS = {
	Atlas = function() end,
	Back = function(def)
		back_def = def
	end,
}
PVP = {}
localize = function(key)
	return key
end

-- Events queue until flush().
local queue = {}
Event = function(def)
	return def
end
local function flush()
	while #queue > 0 do
		local ev = table.remove(queue, 1)
		ev.func()
	end
end

local function new_area()
	local area = { cards = {}, config = { card_limit = 52 } }
	function area:emplace(card)
		self.cards[#self.cards + 1] = card
		card.area = self
	end
	function area:remove_card(card)
		for i, c in ipairs(self.cards) do
			if c == card then
				table.remove(self.cards, i)
			end
		end
		card.area = nil
	end
	return area
end

local next_id = 0
local function new_card(set, rank)
	next_id = next_id + 1
	return {
		id = next_id,
		rank = rank,
		ability = { set = set },
		add_to_deck = function() end,
	}
end

copy_card = function(card, _, _, playing_card)
	local copy = new_card(card.ability.set, card.rank)
	copy.playing_card = playing_card
	copy.mp_bingbong_source = card.mp_bingbong_source -- copy_card may carry the mark
	copy.copy_of = card.id
	return copy
end

-- Counts added cards like Hologram, then runs the deck.
local hologram, messages = 0, 0
playing_card_joker_effects = function(cards)
	local context = { playing_card_added = true, cards = cards }
	for _, c in ipairs(cards) do
		if type(c) == "table" then
			hologram = hologram + 1
		end
	end
	local ret = back_def.calculate(back_def, {}, context)
	if ret and ret.message then
		messages = messages + 1
	end
end

-- Stripped-down vanilla buy_from_shop and use_card.
local function vanilla_buy(e)
	local c1 = e.config.ref_table
	queue[#queue + 1] = Event({
		func = function()
			c1.area:remove_card(c1)
			if c1.ability.set == "Default" or c1.ability.set == "Enhanced" then
				G.playing_card = (G.playing_card or 0) + 1
				G.deck:emplace(c1)
				c1.playing_card = G.playing_card
				playing_card_joker_effects({ c1 })
				table.insert(G.playing_cards, c1)
			end
			return true
		end,
	})
end
local function vanilla_use(e)
	local card = e.config.ref_table
	card.area:remove_card(card)
	if card.ability.set == "Default" or card.ability.set == "Enhanced" then
		G.playing_card = (G.playing_card or 0) + 1
		G.deck:emplace(card)
		card.playing_card = G.playing_card
		playing_card_joker_effects({ card })
		table.insert(G.playing_cards, card)
	end
end

local function reset(deck_on)
	G = {
		GAME = { modifiers = {} },
		FUNCS = { buy_from_shop = vanilla_buy, use_card = vanilla_use },
		E_MANAGER = {
			add_event = function(_, ev)
				queue[#queue + 1] = ev
			end,
		},
		deck = new_area(),
		shop_jokers = new_area(),
		pack_cards = new_area(),
		playing_cards = {},
		playing_card = 0,
	}
	queue, hologram, messages = {}, 0, 0
	dofile("objects/decks/DD_bingbong.lua")
	if deck_on then
		back_def.apply(back_def, {})
	end
end

local function button(card)
	return { config = { ref_table = card } }
end

-- Shop buy.
reset(true)
check("starts with Magic Trick", back_def.config.vouchers[1], "v_magic_trick")
local bought = new_card("Default", "K")
G.shop_jokers:emplace(bought)
G.FUNCS.buy_from_shop(button(bought))
flush()
check("shop: two cards in the deck", #G.deck.cards, 2)
check("shop: both in G.playing_cards", #G.playing_cards, 2)
check("shop: the second is a copy", G.deck.cards[2].copy_of, bought.id)
check("shop: copy has its own playing_card id", G.deck.cards[2].playing_card ~= bought.playing_card, true)
check("shop: deck limit grew by the copy", G.deck.config.card_limit, 53)
check("shop: hologram counted both", hologram, 2)
check("shop: one Duplicated message", messages, 1)
check("shop: no mark left", bought.mp_bingbong_source == nil and G.deck.cards[2].mp_bingbong_source == nil, true)

-- Standard pack pick.
reset(true)
local picked = new_card("Enhanced", "A")
G.pack_cards:emplace(picked)
G.FUNCS.use_card(button(picked))
flush()
check("pack: two cards in the deck", #G.deck.cards, 2)
check("pack: hologram counted both", hologram, 2)

-- Jokers and consumables: ignored.
reset(true)
local joker = new_card("Joker")
G.shop_jokers:emplace(joker)
G.FUNCS.buy_from_shop(button(joker))
local tarot = new_card("Tarot")
G.pack_cards:emplace(tarot)
G.FUNCS.use_card(button(tarot))
flush()
check("non-playing cards: nothing added", #G.deck.cards, 0)
check("non-playing cards: not marked", joker.mp_bingbong_source == nil and tarot.mp_bingbong_source == nil, true)

-- Other sources: not copied.
reset(true)
local other = new_card("Default", "2")
G.deck:emplace(other)
playing_card_joker_effects({ other, true })
flush()
check("other source: not copied", #G.deck.cards, 1)
check("other source: no message", messages, 0)

-- Other deck: no copies.
reset(false)
local plain = new_card("Default", "Q")
G.shop_jokers:emplace(plain)
G.FUNCS.buy_from_shop(button(plain))
flush()
check("other deck: not copied", #G.deck.cards, 1)

if failures > 0 then
	os.exit(1)
end
