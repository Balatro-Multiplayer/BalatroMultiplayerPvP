-- When is the survivor told their opponent is out of lives?
--
-- Both players start on 1 life. The guest fails ante 1's Small Blind and is out; the
-- host is still on blind select, before that blind. Then the host enters it.
--
-- The host is told nothing on blind select, where they could skip on the news, and is
-- told on entering the blind.
--
-- Run with scripts/run_pair.sh pair_pending_death_reveal (~1.5 min). Screenshots land
-- in the run dir: guest.2_out_of_lives, host.1_before, host.3_after_death_on_select,
-- host.4_entered_blind.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

local function wait(seconds)
	local done_at
	return {
		until_ = function()
			done_at = done_at or love.timer.getTime() + seconds
			return love.timer.getTime() >= done_at
		end,
		timeout = seconds + 5,
	}
end

local function shot(name)
	return P.steps({
		run = function()
			P.screenshot(name)
		end,
	}, wait(0.5))
end

local function select_small_blind()
	P.note_state()
	if G.STATE == G.STATES.BLIND_SELECT and G.blind_select_opts and not G.CONTROLLER.locked then
		local button = G.blind_select_opts.small:get_UIE_by_ID("select_blind_button")
		if button and button.config.button then button:click() end
	end
	return G.STATE == G.STATES.SELECTING_HAND
end

-- One card a hand: far short of the Small Blind, so the guest fails it.
local played_at
local function play_one_card_hands()
	P.note_state()
	local left = G.GAME.current_round.hands_left
	if
		G.STATE == G.STATES.SELECTING_HAND
		and left > 0
		and left ~= played_at
		and #G.hand.cards > 0
		and not G.CONTROLLER.locked
	then
		played_at = left
		G.hand:unhighlight_all()
		G.hand:add_to_highlighted(G.hand.cards[1], true)
		G.FUNCS.play_cards_from_highlighted()
	end
	return PVP.GAME.pending_death_screen == true
end

-- What the survivor has been told: the opponent's lives on the HUD, and whether
-- their client knows about the pending death (which is what shows the pop-up).
local function told()
	return (PVP.GAME.enemy and PVP.GAME.enemy.lives == 0) or PVP.GAME.pending_death ~= nil
end

return P.steps(
	P.connect(),
	P.lobby(PVP.GamemodeKey.PVP_NEMESIS, function(config)
		config.starting_lives = 1
		config.death_on_round_loss = true
	end),
	P.sync("in_lobby"),
	P.start(),
	P.reach_blind_select(),
	P.sync("at_blind_select"),
	P.only("host", shot("1_before")),
	-- The guest plays the Small Blind and loses their only life on it.
	P.only("guest", { until_ = select_small_blind, timeout = 30 }),
	P.only("guest", { until_ = play_one_card_hands, timeout = 120 }),
	P.only("guest", P.steps(wait(1), shot("2_out_of_lives"))),
	P.sync("guest_out", 180),
	-- The host is still on blind select, before the blind the guest died on.
	P.only("host", P.steps(wait(1.5), shot("3_after_death_on_select"))),
	P.only("host", {
		run = function(S)
			S.check(
				not told(),
				"host on blind select is not told yet (opponent lives "
					.. tostring(PVP.GAME.enemy and PVP.GAME.enemy.lives)
					.. ")"
			)
			S.check(PVP.GAME.result_handled ~= true, "the match is not decided before the host reaches the blind")
		end,
	}),
	-- The host enters that blind on their last life: now they are told, and must finish it.
	P.only("host", { until_ = select_small_blind, timeout = 30 }),
	P.only("host", P.steps(wait(1.5), shot("4_entered_blind"))),
	P.only("host", {
		run = function(S)
			S.check(told(), "host is told on entering the blind")
		end,
	}),
	P.snapshot("after_reveal")
)
