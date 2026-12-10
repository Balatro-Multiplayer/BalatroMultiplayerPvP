--[[
  Cocktail challenge test.

  A Cocktail recipe may name one challenge. The challenge is the base and the
  recipe's decks build on top of it: the Cocktail's apply sets the challenge's
  rules and bans before the decks, and the run starts with a copy of the
  challenge that keeps only what the game still does (starting cards, jokers,
  consumables, vouchers).

  Run from the repo root:
    luajit tests/unit/cocktail_challenge_test.lua
]]

local function noop() end
local function copy_table(t)
	local out = {}
	for k, v in pairs(t) do
		out[k] = type(v) == "table" and copy_table(v) or v
	end
	return out
end
_G.copy_table = copy_table

PVP = {
	id = "MultiplayerPvP",
	config = { cocktail = "000H" },
	LOBBY = { code = "test", deck = { cocktail = "" } },
	is_layer_active = function() return false end,
	apply_fake_back_vouchers = noop,
}
G = {
	P_CENTERS = {
		b_red = { set = "Back", order = 1, config = { discards = 1 } },
		b_magic = { set = "Back", order = 2, config = { voucher = "v_crystal_ball", consumables = { "c_fool", "c_fool" } } },
		b_abandoned = { set = "Back", order = 3, config = { remove_faces = true } },
		b_erratic = { set = "Back", order = 4, config = { randomize_rank_suit = true } },
		b_challenge = { set = "Back", order = 16, name = "Challenge Deck", key = "b_challenge" },
	},
	P_CARDS = { H_2 = {}, S_A = {} },
	E_MANAGER = { add_event = noop },
	CHALLENGES = {},
	FUNCS = {},
	-- Vanilla's challenge screen, cut down: the list's Back button and the
	-- description's Play button, each naming which challenge list it saw.
	UIDEF = {
		challenge_list = function()
			return { nodes = { { config = { button = "setup_run", seen = #G.CHALLENGES } } } }
		end,
		challenge_list_page = function() end,
		challenge_description_tab = function() end,
		challenge_description = function(id)
			return { nodes = { { config = { button = "start_challenge_run", id = id }, nodes = { { config = { text = "PLAY" } } } } } }
		end,
	},
}
SMODS = {
	Back = function(def)
		G.P_CENTERS.b_mp_cocktail = def
		def.set = "Back"
		def.name = "Cocktail Deck"
	end,
	DrawStep = noop,
	Atlas = noop,
}
Back = { change_to = noop }
Card = { click = noop, draw = noop, hover = noop, highlight = noop }
CardArea = { can_highlight = noop }
Controller = { queue_R_cursor_press = noop }
Event = function(event) return event end
generate_card_ui = noop
localize = function(args, misc_cat)
	if args == "b_play_cap" then return "PLAY" end
	if args == "b_select" then return "SELECT" end
	if misc_cat == "challenge_names" then return "Name of " .. args end
	if type(args) == "table" and args.type == "name_text" then return args.key end
	if type(args) == "table" and args.type == "descriptions" then
		args.nodes.key = args.key
		args.nodes.vars = args.vars
	end
end
generate_starting_seed = function() return "test" end
pseudoseed = function(seed) return seed end
pseudoshuffle = noop
-- Erratic draws Ace of Spades every time, so its result is exact.
pseudorandom_element = function() return G.P_CARDS.S_A, "S_A" end
get_starting_params = function()
	return { hands = 4, discards = 3, hand_size = 8, joker_slots = 5, dollars = 4 }
end
-- The game's run start, cut down to what this test needs: the deck applies,
-- then the challenge's starting cards are read.
local started
Game = {
	start_run = function(self, args)
		G.GAME.selected_back.effect.center:apply()
		started = { cards = args.challenge.deck.cards, type = args.challenge.deck.type }
	end,
}

dofile("lib/_random.lua")
dofile("objects/decks/ZZ_cocktail.lua")
G.FUNCS.start_setup_run = function() end
dofile("overrides/challenge_pick.lua")

local failures = 0
local function check(cond, msg)
	if cond then
		print("PASS: " .. msg)
	else
		failures = failures + 1
		print("FAIL: " .. msg)
	end
end

local challenge_applied = 0
G.CHALLENGES = {
	{
		id = "c_test",
		name = "Test",
		rules = {
			modifiers = { { id = "hands", value = 1 }, { id = "joker_slots", value = 0 } },
			custom = { { id = "no_reward" }, { id = "flipped_cards", value = 4 }, { id = "no_shop_jokers" } },
		},
		jokers = { { id = "j_egg" } },
		restrictions = {
			banned_cards = function() return { { id = "c_fool" }, { id = "v_seed_money", ids = { "v_money_tree" } } } end,
			banned_tags = { { id = "tag_rare" } },
		},
		deck = {
			type = "Challenge Deck",
			cards = {
				{ s = "D", r = "K", e = "m_glass" },
				{ s = "C", r = "5", e = "m_glass", g = "Red" },
			},
		},
		apply = function()
			challenge_applied = challenge_applied + 1
			G.GAME.selected_back.atlas = "other_atlas"
			G.GAME.selected_back.pos = { x = 9, y = 9 }
		end,
	},
}

local function play(recipe)
	PVP.LOBBY.deck.cocktail_recipe = recipe
	G.GAME = {
		pseudorandom = {},
		modifiers = {},
		banned_keys = {},
		joker_rate = 20,
		-- The stake already took a discard away.
		starting_params = { hands = 4, discards = 2, hand_size = 8, joker_slots = 5, dollars = 4 },
		selected_back = { effect = { config = {}, center = G.P_CENTERS.b_mp_cocktail }, atlas = "mp_decks", pos = { x = 4, y = 0 } },
	}
	started = nil
	local run_challenge = PVP.cocktail_run_challenge()
	Game.start_run(G, { challenge = run_challenge })
	return run_challenge
end

print("-- the run's copy of the challenge --")
local run = play({ decks = { "b_red" }, challenge = "c_test" })
check(run and run.id == "c_test", "the run starts as the recipe's challenge")
check(run.rules == nil and run.restrictions == nil and run.apply == nil, "without the parts the Cocktail applies itself")
check(run.jokers[1].id == "j_egg", "keeping its starting jokers")
check(started.type == "Cocktail Deck", "on the Cocktail deck")
check(G.CHALLENGES[1].deck.cards[1].r == "K", "the challenge itself is left as it was")
check(G.GAME.challenge_tab == G.CHALLENGES[1], "the run info shows the whole challenge")
check(PVP.cocktail_starting_challenge == nil, "the starting challenge is cleared after the run starts")

print()
print("-- the challenge goes first --")
local sp = G.GAME.starting_params
check(sp.hands == 1, "a set value replaces the base value")
check(sp.joker_slots == 0, "zero is a value too")
check(sp.discards == 2, "values the challenge leaves alone keep the stake's change")
check(G.GAME.modifiers.no_blind_reward and G.GAME.modifiers.no_blind_reward.Boss, "no_reward takes every blind's reward")
check(G.GAME.modifiers.flipped_cards == 4, "a rule with a value sets it")
check(G.GAME.joker_rate == 0, "no_shop_jokers empties the shop of jokers")
check(G.GAME.banned_keys.c_fool and G.GAME.banned_keys.v_money_tree and G.GAME.banned_keys.tag_rare, "bans, including lists built by a function")
check(G.GAME.modifiers.mp_cocktail_challenge == "c_test", "the run knows its challenge")
check(challenge_applied == 1, "a mod challenge's own setup runs once")
check(G.GAME.selected_back.atlas == "mp_decks" and G.GAME.selected_back.pos.x == 4, "and the Cocktail keeps its look")
check(G.GAME.selected_back.effect.config.discards == 1, "the decks still apply on top")

-- A stake that changed a value the challenge sets: the change stays.
PVP.LOBBY.deck.cocktail_recipe = { decks = {}, challenge = "c_test" }
G.GAME.starting_params = { hands = 3, discards = 3, hand_size = 8, joker_slots = 5, dollars = 4 }
PVP.apply_cocktail_challenge(G.CHALLENGES[1], G.GAME.selected_back)
check(G.GAME.starting_params.hands == 0, "a stake's -1 hand still counts against the challenge's 1")

print()
print("-- decks fit the challenge --")
play({ decks = { "b_magic" }, challenge = "c_test" })
check(#G.GAME.selected_back.effect.config.consumables == 0, "a deck's banned starting consumables are not given")
check(G.GAME.selected_back.effect.config.vouchers[1] == "v_crystal_ball", "its other gifts are")

run = play({ decks = { "b_abandoned" }, challenge = "c_test" })
check(#started.cards == 1 and started.cards[1].r == "5", "Abandoned takes the face cards out of the challenge's cards")

run = play({ decks = { "b_erratic" }, challenge = "c_test" })
local card = started.cards[2]
check(card.s == "S" and card.r == "A", "Erratic changes rank and suit")
check(card.e == "m_glass" and card.g == "Red", "but the card keeps its enhancement and seal")

print()
print("-- a challenge on its own --")
play({ decks = {}, challenge = "c_test" })
check(#G.GAME.modifiers.mp_cocktail == 0 and G.GAME.starting_params.hands == 1, "a recipe can be just the challenge")
PVP.LOBBY.deck.cocktail_recipe = { decks = { "b_red" } }
check(PVP.cocktail_run_challenge() == nil, "a recipe without one starts no challenge")

print()
print("-- the recipe's description --")
G.CONTROLLER = nil
local nodes = {}
PVP.LOBBY.deck.cocktail_recipe = { name = "Weekly", decks = { "b_red" }, challenge = "c_test" }
localize({ type = "descriptions", set = "Back", key = "b_mp_cocktail", nodes = nodes, vars = {} })
check(nodes.key == "b_mp_cocktail_recipe_challenge", "a challenge gets its own description")
check(nodes.vars[1] == "Name of c_test" and nodes.vars[2] == "b_red" and nodes.vars[3] == "", "the challenge first, then the decks")

print()
print("-- recipes off the wire --")
PVP.pvp_leave_lobby = noop
PVP.UI = { UTILS = { overlay_message = noop } }
check(PVP.receive_cocktail_recipe({ decks = {}, challenge = "c_test" }), "a challenge with no decks is a recipe")
check(PVP.LOBBY.deck.cocktail_recipe.challenge == "c_test", "and keeps the challenge")
check(not PVP.receive_cocktail_recipe({ decks = { "b_red" }, challenge = "c_missing" }), "an unknown challenge is refused")
check(not PVP.receive_cocktail_recipe({ decks = { "b_red" }, challenge = 5 }), "so is a challenge that is not an id")
check(not PVP.receive_cocktail_recipe({ decks = {} }), "no decks and no challenge is no recipe")
check(PVP.receive_cocktail_recipe({ decks = { "b_red", "b_magic" }, challenge = "c_test" }), "a challenge and two decks is a recipe")
check(not PVP.receive_cocktail_recipe({ decks = { "b_red", "b_magic", "b_erratic" }, challenge = "c_test" }), "a challenge takes a deck's place, so not three more")

MPAPI = {}
PVP.LobbyAccess = { RANKED = "ranked", CASUAL = "casual" }
dofile("lib/matchmaking_policy.lua")
local Policy = PVP.MatchmakingPolicy
Policy._set_server_recipe({ name = "Weekly", challenge = "c_test" })
local recipe = Policy.cocktail_recipe("ranked")
check(recipe.name == "Weekly" and recipe.challenge == "c_test" and #recipe.decks == 0, "the server can send just a challenge")
Policy._set_server_recipe({ name = "Weekly", decks = { "b_red" }, challenge = "c_test" })
recipe = Policy.cocktail_recipe("ranked")
check(recipe.decks[1] == "b_red" and recipe.challenge == "c_test", "or a challenge with decks")

print()
print("-- the host's own challenge pick --")
local saved = 0
SMODS.save_mod_config = function() saved = saved + 1 end
G.CHALLENGES[#G.CHALLENGES + 1] = { id = "c_other_mod", mod = { id = "SomeOtherMod" } }
G.CHALLENGES[#G.CHALLENGES + 1] = { id = "c_mp_test", mod = { id = PVP.id } }
local ids = {}
for _, c in ipairs(PVP.pickable_challenges()) do
	ids[#ids + 1] = c.id
end
check(table.concat(ids, ",") == "c_test,c_mp_test", "the list holds vanilla's and this mod's challenges, not other mods'")
check(PVP.cocktail_picked_challenge() == nil, "no challenge is picked at first")
PVP.set_cocktail_challenge("c_test")
check(PVP.config.cocktail_challenge == "c_test" and saved == 1, "a pick is saved")
check(PVP.cocktail_picked_challenge() == "c_test", "and read back")
PVP.config.cocktail_challenge = "c_other_mod"
check(PVP.cocktail_picked_challenge() == nil, "a challenge the list does not offer is ignored")

-- The picker lists the decks, then the Challenge Deck; its slot is the challenge.
check(table.concat(PVP.get_cocktail_decks(), ",") == "b_red,b_magic,b_abandoned,b_erratic,b_challenge", "the Challenge Deck is the picker's last entry")
check(not table.concat(PVP.get_cocktail_decks(false), ","):find("b_challenge"), "but never a deck to play")
PVP.config.cocktail = "00002H"
check(PVP.roll_cocktail_recipe() == nil, "with nothing picked, the Challenge Deck adds nothing")
PVP.set_cocktail_challenge("c_test")
local rolled = PVP.roll_cocktail_recipe()
check(rolled and #rolled.decks == 0 and rolled.challenge == "c_test", "a foiled Challenge Deck alone rolls its challenge")
PVP.config.cocktail = "20002H"
rolled = PVP.roll_cocktail_recipe()
check(rolled.decks[1] == "b_red" and #rolled.decks == 1 and rolled.challenge == "c_test", "the challenge rides along with the decks")
check(PVP.receive_cocktail_recipe(rolled), "and the guests accept that recipe")
PVP.config.cocktail = "22222H"
rolled = PVP.roll_cocktail_recipe()
check(#rolled.decks == 3 and rolled.challenge == nil, "it takes one of the three slots like a deck")
PVP.config.cocktail = "00001H"
check(PVP.roll_cocktail_recipe().challenge == "c_test", "selected, it is one of the random picks")
PVP.config.cocktail = "11110H"
check(PVP.roll_cocktail_recipe().challenge == nil, "left out, it is never rolled")

print()
print("-- picking on the Challenge Deck, including in the Cocktail --")
local overlay
G.SETTINGS = {}
G.FUNCS.overlay_menu = function(args)
	overlay = args.definition
	G.OVERLAY_MENU = {}
end
play_sound = noop
local started_with, deck_select = nil, 0
G.FUNCS.start_run = function(_, args)
	started_with = args
	G.OVERLAY_MENU = nil
end
G.FUNCS.lobby_choose_deck = function() deck_select = deck_select + 1 end
PVP.config.cocktail_challenge = ""
PVP.config.cocktail_use_challenge = false

G.GAME.viewed_back = { name = "Red Deck" }
G.viewed_stake = 3
G.FUNCS.start_setup_run({})
check(G.OVERLAY_MENU == nil, "Select on another deck works as before")
G.GAME.viewed_back = { name = "Challenge Deck" }
G.FUNCS.start_setup_run({})
check(G.OVERLAY_MENU and G.OVERLAY_MENU.mp_challenge_pick == true, "Select with no challenge picked opens vanilla's challenge screen")
check(overlay.nodes[1].config.button == "mp_pvp_challenge_pick_back", "whose Back returns to the deck select")
check(overlay.nodes[1].config.seen == 2, "and which lists only the challenges every player has")
local desc = G.UIDEF.challenge_description(2)
check(desc.nodes[1].config.button == "mp_pvp_pick_challenge", "Play picks the challenge instead")
check(desc.nodes[1].nodes[1].config.text == "SELECT", "and reads Select")
G.FUNCS.mp_pvp_pick_challenge({ config = { id = 2 } })
check(PVP.cocktail_picked_challenge() == "c_mp_test" and started_with == nil, "picking only chooses the challenge")
check(deck_select == 1, "and the deck select opens again")
G.OVERLAY_MENU = nil
check(G.UIDEF.challenge_description(1).nodes[1].config.button == "start_challenge_run", "outside a pick, the screen is vanilla's")
G.FUNCS.start_setup_run({})
check(started_with and started_with.challenge.id == "c_mp_test" and started_with.stake == 3, "with one picked, Select plays it at the chosen stake")

print()
if failures == 0 then
	print("ALL PASS")
else
	print(failures .. " FAIL")
	os.exit(1)
end
