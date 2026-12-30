-- luajit tests/test_hostile_takeover.lua ../BalatroMultiplayerAPI
-- Use the real ruleset and modifier dispatch, stubbing only the game boundary.
local H = dofile("tests/support/harness.lua")
local check = H.check
for _, path in ipairs({ "domain/ban_category", "api/gamemode/winner", "api/context/dispatch", "api/ruleset/bans" }) do
	dofile(arg[1] .. "/" .. path .. ".lua")
end

local challenge, violet
SMODS.Challenge = function(def)
	challenge = def
end
SMODS.Back = function(def)
	violet = def
end
SMODS.change_voucher_limit = function(delta)
	G.GAME.modifiers.extra_vouchers = (G.GAME.modifiers.extra_vouchers or 0) + delta
end
Card = { set_cost = function() end }
dofile("layers/starting_jokers.lua")
dofile("layers/shop_mutators.lua")
dofile("objects/decks/00_violet.lua")

local events = {}
Event = function(event)
	return event
end
G.E_MANAGER = {
	add_event = function(_, event)
		events[#events + 1] = event
	end,
}
local function flush()
	for _, event in ipairs(events) do
		assert(event.func())
	end
	events = {}
end

function add_joker(id, edition, silent)
	local card = { id = id, edition = edition, silent = silent }
	function card:set_eternal(value)
		self.eternal = value
	end
	function card:set_rental(value)
		self.rental = value
	end
	table.insert(G.jokers.cards, card)
	return card
end

function change_shop_size(delta)
	G.GAME.shop.joker_max = G.GAME.shop.joker_max + delta
end

local function fresh_run(ruleset)
	H.start_run(ruleset or "expanded", "lobby")
	G.GAME = { banned_keys = {}, modifiers = {}, shop = { joker_max = 2 } }
	G.jokers = { cards = {} }
end

H.section("Violet + All Must Go + Bigger Shop, without a challenge or Cocktail", function()
	local function modifiers()
		MPAPI.add_modifier("all_must_go")
		MPAPI.add_modifier("bigger_shop")
	end
	fresh_run()
	violet:apply()
	modifiers()
	MPAPI.calculate_context({ ante_change = true })
	check(#events == 0 and G.GAME.shop.joker_max == 2, "not a setup context")
	MPAPI.ApplyBans()
	MPAPI.ApplyBans()
	flush()
	local cards = G.jokers.cards
	check(#cards == 2, "one pair even if setup repeats before the events run")
	check(cards[1].id == "j_mp_taxes" and cards[1].eternal, "eternal Taxes first")
	check(cards[2].id == "j_campfire" and cards[2].eternal, "eternal Campfire second")
	check(G.GAME.modifiers.mp_violet and G.GAME.modifiers.extra_vouchers == 1, "Violet stays active")
	check(G.GAME.shop.joker_max == 3, "one extra shop card")

	-- Reload with the saved GAME but a newly initialized lobby and modifier list.
	H.start_run("expanded", "lobby")
	modifiers()
	MPAPI.ApplyBans()
	flush()
	check(#cards == 2 and G.GAME.shop.joker_max == 3, "no second grant on reload")

	PVP.Ruleset({ key = "test_baked", layers = { "all_must_go", "bigger_shop" } })
	fresh_run("test_baked")
	MPAPI.ApplyBans()
	flush()
	check(#G.jokers.cards == 2 and G.GAME.shop.joker_max == 3, "new run with the layers baked in")

	fresh_run()
	MPAPI.ApplyBans()
	flush()
	check(#G.jokers.cards == 0 and G.GAME.shop.joker_max == 2, "plain Expanded gets neither effect")
end)

H.section("Native challenges share their inventory and never grant it twice", function()
	for _, key in ipairs({ "all_must_go", "divination", "psychosis", "skip_off", "twin_towers" }) do
		fresh_run()
		dofile("objects/challenges/" .. key .. ".lua")
		check(challenge.key == key and challenge:unlocked(), key .. " is available")
		check(challenge.jokers == MPAPI.Layers[key].jokers, "one shared definition for " .. key)
		G.GAME.challenge = "c_mp_" .. key
		MPAPI.add_modifier(key)
		MPAPI.ApplyBans()
		check(#events == 0, "the layer must not queue the native inventory again")
	end
end)

H.section("Different starting layers stack, even with pool bans", function()
	fresh_run()
	dofile("layers/ban_mutators.lua")
	G.P_CENTERS.j_mp_skip_off.set = "Joker"
	MPAPI.add_modifier("no_uncommons")
	MPAPI.add_modifier("skip_off")
	MPAPI.add_modifier("twin_towers")
	MPAPI.ApplyBans()
	flush()
	local cards = G.jokers.cards
	check(G.GAME.banned_keys.j_mp_skip_off, "Skip-Off is still removed from the shop")
	check(#cards == 4 and cards[1].id == "j_mp_skip_off" and cards[2].id == "j_throwback", "Skip-Off first")
	check(cards[3].id == "j_obelisk" and cards[4].id == "j_obelisk", "both Obelisks")
end)

H.section("Starting Jokers preserve duplicates and per-card attributes", function()
	fresh_run()
	PVP.grant_starting_jokers({
		{ id = "j_credit_card", edition = "negative", eternal = true, rental = true },
		{ id = "j_credit_card", pinned = true },
	})
	flush()
	local first, second = unpack(G.jokers.cards)
	check(first.id == second.id and not first.silent and second.silent, "ordered copies, only the first audible")
	check(first.edition == "negative" and first.eternal and first.rental and not first.pinned, "first copy")
	check(second.pinned and not second.edition and not second.eternal and not second.rental, "second copy")
end)

H.finish()
