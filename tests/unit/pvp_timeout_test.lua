-- Plain Lua test for lib/pvp_timeout.lua. Run from the repo root: luajit tests/unit/pvp_timeout_test.lua
local function card(id)
	return { sort_id = id, ability = {} }
end
function pseudoseed()
	return 1
end
function pseudorandom_element(t) -- vanilla sorts by sort_id, so hand order doesn't matter
	local best
	for _, c in ipairs(t) do
		best = (not best or c.sort_id < best.sort_id) and c or best
	end
	return best
end

local plays
local function setup()
	plays = {}
	G = {
		STATES = { SELECTING_HAND = 1, PLAY_TAROT = 2, HAND_PLAYED = 3 },
		STATE = 1,
		GAME = { STOP_USE = 0 },
		SETTINGS = {},
		CONTROLLER = {},
		play = { cards = {} },
		hand = { cards = { card(3), card(1), card(2) }, highlighted = {} },
		FUNCS = {},
	}
	function G.hand:unhighlight_all()
		self.highlighted = {}
	end
	function G.hand:add_to_highlighted(c)
		table.insert(self.highlighted, c)
	end
	function G.FUNCS.exit_overlay_menu()
		G.OVERLAY_MENU, G.SETTINGS.paused = nil, false
	end
	function G.FUNCS.play_cards_from_highlighted()
		plays[#plays + 1] = G.hand.highlighted
		PVP.PvPTimeout.on_hand_played()
	end
	PVP = {
		GAME = { timer_consumed = true, nemesis_timer_started = true },
		is_pvp_boss = function()
			return true
		end,
		is_layer_active = function()
			return true
		end,
	}
	dofile("lib/pvp_timeout.lua")
end
local function open_menu()
	G.OVERLAY_MENU, G.SETTINGS.paused = {}, true
end
local function play_own_hand() -- the hand is now playing out
	G.hand.highlighted = { G.hand.cards[1], G.hand.cards[2] }
	G.FUNCS.play_cards_from_highlighted()
	G.STATE, G.GAME.STOP_USE = G.STATES.HAND_PLAYED, 1
end
local function hand_done()
	G.STATE, G.GAME.STOP_USE = G.STATES.SELECTING_HAND, 0
end

setup()
G.hand.highlighted = { G.hand.cards[1], G.hand.cards[3] }
PVP.PvPTimeout.on_run_out()
PVP.PvPTimeout.update()
assert(#plays == 1 and #plays[1] == 1, "run-out plays one card, dropping the player's selection")
assert(plays[1][1].sort_id == 1, "picks by sort_id, not hand order")
assert(not PVP.GAME.pvp_timeout_pending and not PVP.GAME.timer_consumed, "answered; the timer runs again")
assert(not PVP.GAME.nemesis_timer_started, "the opponent can time again")

setup()
G.STATE, G.GAME.STOP_USE = G.STATES.PLAY_TAROT, 1
PVP.PvPTimeout.on_run_out()
PVP.PvPTimeout.update()
assert(#plays == 0, "waits during a consumable")
hand_done()
PVP.PvPTimeout.update()
assert(#plays == 1, "plays once back on hand selection")

setup()
PVP.PvPTimeout.on_run_out()
G.hand.highlighted = { G.hand.cards[1], G.hand.cards[2] }
G.FUNCS.play_cards_from_highlighted()
PVP.PvPTimeout.update()
assert(#plays == 1 and #plays[1] == 2, "the player's own hand answers the run-out")

-- Run-out while picking cards in a menu: the menu closes and the card is played.
setup()
open_menu()
PVP.PvPTimeout.on_run_out()
PVP.PvPTimeout.update()
assert(not G.SETTINGS.paused and #plays == 1, "a run-out closes the menu and plays")

-- A hand held in a menu while not timed (preloading) stays held.
setup()
PVP.GAME.nemesis_timer_started = false
play_own_hand()
open_menu()
PVP.PvPTimeout.update()
assert(G.SETTINGS.paused and PVP.GAME.pvp_hand_resolving, "an untimed held hand stays in the menu")
-- The opponent starts the timer: the menu closes and the hand plays out.
PVP.GAME.nemesis_timer_started = true
PVP.PvPTimeout.update()
assert(not G.SETTINGS.paused, "being timed closes the menu mid-hand")
hand_done()
PVP.PvPTimeout.update()
assert(not PVP.GAME.pvp_hand_resolving and #plays == 1, "the hand finishes, no extra card")

-- Outside the PvP timer (an Ante timer in another blind), menus are left alone.
setup()
PVP.is_pvp_boss = function()
	return false
end
play_own_hand()
open_menu()
PVP.PvPTimeout.update()
assert(G.SETTINGS.paused, "only the PvP timer closes menus")

-- The match ends mid-hand: its handlers clear the state, so the end screen stays open.
setup()
play_own_hand()
PVP.PvPTimeout.clear()
open_menu()
PVP.PvPTimeout.update()
assert(G.SETTINGS.paused, "the end screen is left alone")

print("pvp_timeout_test: ok")
