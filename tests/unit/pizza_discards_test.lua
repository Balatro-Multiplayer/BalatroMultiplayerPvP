-- Pizza's discard for the Nemesis lasts their next ante, even if it arrives while they are
-- still in the PvP blind (their own ante-up used to take it off at once).
-- Loads the real objects/jokers/pizza.lua, ui/game/round.lua and overrides/game.lua.
-- Run from the repo root: luajit tests/unit/pizza_discards_test.lua
local failures = 0
local function check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end

local BASE = 3
local pizza
local function setup()
	G = {
		GAME = { round_resets = { ante = 2, discards = BASE }, current_round = {} },
		C = { RED = {} },
		FUNCS = { evaluate_round = function() end },
		E_MANAGER = {
			add_event = function(_, event)
				event.func()
			end,
		},
	}
	PVP = {
		LOBBY = { config = {} },
		GAME = { pizza_discards = 0, pizza_pending = 0, in_pvp_blind = false, antes_keyed = {}, ante_key = "a" },
		is_mp_or_practice = function()
			return true
		end,
		is_practice_mode = function()
			return false
		end,
		is_phantom = function()
			return false
		end,
		ACTIONS = { set_ante = function() end },
		UTILS = { log_mem_debug_messages = function() end },
		RLOG = { record = function() end },
	}
	MPAPI = {
		OPCODE = {},
		Joker = function(def)
			pizza = def
		end,
	}
	SMODS = {
		Atlas = function() end,
		-- Only the eater holds a Pizza in these checks; the context reaches it when held.
		calculate_context = function(context)
			if pizza.held then pizza.ret = pizza:calculate(pizza.held, context) end
		end,
	}
	Event = function(def)
		return def
	end
	Card, Blind, EventManager = {}, {}, {}
	for _, name in ipairs({ "ease_discard", "check_and_set_high_score", "ease_ante", "ease_round", "reset_blinds" }) do
		_G[name] = function() end
	end
	localize = function(key)
		return key
	end
	dofile("ui/game/round.lua")
	dofile("overrides/game.lua")
	dofile("objects/jokers/pizza.lua")
end

-- The end of a blind, in the order the game runs it: ante-up, then the round evaluation.
local function end_pvp_blind()
	PVP.GAME.ante_key = PVP.GAME.ante_key .. "+"
	ease_ante(1)
	G.FUNCS.evaluate_round()
end
local function discards()
	return G.GAME.round_resets.discards
end
local function receive(amount)
	pizza:receive({ data = amount })
end

-- The bug: still in the PvP blind when the Nemesis eats their Pizza.
setup()
PVP.GAME.in_pvp_blind = true
receive(1)
check("in PvP: nothing yet", discards(), BASE)
end_pvp_blind()
check("in PvP: +1 once the blind is over", discards(), BASE + 1)
check("in PvP: nothing left waiting", PVP.GAME.pizza_pending, 0)
end_pvp_blind()
check("in PvP: gone at the next ante-up", discards(), BASE)

-- Already out of the PvP blind (in the shop or the next ante).
setup()
receive(1)
check("out of PvP: +1 at once", discards(), BASE + 1)
end_pvp_blind()
check("out of PvP: gone at the next ante-up", discards(), BASE)

-- The eater: +2 for themselves for the next ante, and 1 sent.
setup()
local card = { ability = { extra = { discards = 2, discards_nemesis = 1 } } }
card.remove_from_deck, card.start_dissolve = function() end, function() end
pizza.held = card
PVP.GAME.in_pvp_blind = true
end_pvp_blind()
check("eater: +2 for themselves", discards(), BASE + 2)
check("eater: sends 1", pizza.ret and pizza.ret.send, 1)

if failures > 0 then
	print(failures .. " failure(s)")
	os.exit(1)
end
print("all passed")
