-- A PvP timer run-out plays one random card from hand as a hand, so "hand played"
-- effects (Seltzer, Obelisk, ...) still happen.
-- The timer does not run while the player's own hand plays out (ui/game/timer.lua), so
-- it only runs out while they pick cards. Menus pause the game but not the timer, so:
-- - while timed with a hand playing out, a menu is closed (a hand held in a menu
--   stays held until the opponent starts the timer);
-- - a run-out closes any menu, so the card is played.
PVP.PvPTimeout = {}
local T = PVP.PvPTimeout

function T.on_run_out()
	PVP.GAME.pvp_timeout_pending = true
end

function T.clear()
	PVP.GAME.pvp_timeout_pending = nil
	PVP.GAME.pvp_hand_resolving = nil
end

-- Every played hand; a waiting run-out is answered by it and the timer starts over
-- (the play hook then adds the per-hand time).
function T.on_hand_played()
	PVP.GAME.pvp_hand_resolving = true
	if not PVP.GAME.pvp_timeout_pending then return end
	PVP.GAME.pvp_timeout_pending = nil
	PVP.GAME.timer_consumed = false
	PVP.GAME.timer_started = false
	PVP.GAME.nemesis_timer_started = false
end

local function timed_mid_hand()
	return PVP.GAME.pvp_hand_resolving
		and PVP.GAME.nemesis_timer_started
		and PVP.is_pvp_boss()
		and PVP.is_layer_active("pvp_timer")
end

local function can_play_now()
	return G.STATE == G.STATES.SELECTING_HAND
		and (G.GAME.STOP_USE or 0) == 0
		and not G.CONTROLLER.locked
		and not G.play.cards[1]
end

function T.update()
	if G.SETTINGS.paused and G.OVERLAY_MENU and (PVP.GAME.pvp_timeout_pending or timed_mid_hand()) then
		G.FUNCS.exit_overlay_menu()
	end
	if not can_play_now() then return end
	PVP.GAME.pvp_hand_resolving = nil
	if not PVP.GAME.pvp_timeout_pending or not G.hand.cards[1] then return end
	G.hand:unhighlight_all()
	if not G.hand.highlighted[1] then -- a forced-selection card stays and is the hand
		G.hand:add_to_highlighted(pseudorandom_element(G.hand.cards, pseudoseed("mp_pvp_timeout")), true)
	end
	G.FUNCS.play_cards_from_highlighted()
end
