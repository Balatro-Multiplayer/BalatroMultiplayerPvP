-- Does a survivor in the shop win at once when they can no longer lose?
--
-- Both players start on 2 lives. The host beats ante 1's Small Blind and waits in the
-- shop. The guest fails the Small Blind, then the Big Blind, and is out. The host has
-- 2 lives and one blind left to get past (the Big Blind), so the match ends there.
--
-- Run with scripts/run_pair.sh pair_pending_death_shop_win (~2 min).
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

local function select_blind(slot)
	return {
		until_ = function()
			P.note_state()
			if G.STATE == G.STATES.BLIND_SELECT and G.blind_select_opts and not G.CONTROLLER.locked then
				local button = G.blind_select_opts[slot]:get_UIE_by_ID("select_blind_button")
				if button and button.config.button then button:click() end
			end
			return G.STATE == G.STATES.SELECTING_HAND
		end,
		timeout = 30,
	}
end

-- One card a hand until done(): far short of any blind unless it was made trivial.
local function play_one_card_hands(done)
	local played_at
	return {
		until_ = function()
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
			return done()
		end,
		timeout = 120,
	}
end

local function round_over()
	return G.STATE == G.STATES.ROUND_EVAL or G.STATE == G.STATES.SHOP
end

local function find_button(id)
	for _, box in ipairs(G.I.UIBOX) do
		local button = box.get_UIE_by_ID and box:get_UIE_by_ID(id)
		if button and button.config.button then return button end
	end
end

local function cash_out()
	return {
		until_ = function()
			P.note_state()
			if G.STATE == G.STATES.ROUND_EVAL and not G.CONTROLLER.locked then
				local button = find_button("cash_out_button")
				if button then button:click() end
			end
			return G.STATE == G.STATES.SHOP and G.shop ~= nil and not G.CONTROLLER.locked
		end,
		timeout = 60,
	}
end

return P.steps(
	P.connect(),
	P.lobby(PVP.GamemodeKey.PVP_NEMESIS, function(config)
		config.starting_lives = 2
		config.death_on_round_loss = true
	end),
	P.sync("in_lobby"),
	P.start(),
	P.reach_blind_select(),
	P.sync("at_blind_select"),
	-- Fixture: the host's Small Blind needs 1 chip, so one card beats it.
	P.only(
		"host",
		P.steps(select_blind("small"), {
			run = function()
				G.GAME.blind.chips = 1
			end,
		}, play_one_card_hands(round_over), cash_out())
	),
	P.only(
		"guest",
		P.steps(select_blind("small"), play_one_card_hands(round_over), cash_out(), { wait = 2 }, P.next_round())
	),
	P.sync("host_in_shop", 240),
	P.only("host", {
		run = function(S)
			S.check(G.STATE == G.STATES.SHOP, "host is in the shop")
			S.check(PVP.GAME.lives == 2, "host has 2 lives (" .. tostring(PVP.GAME.lives) .. ")")
			S.check(PVP.GAME.result_handled ~= true, "the match is not decided yet")
		end,
	}),
	P.only(
		"guest",
		P.steps(
			select_blind("big"),
			play_one_card_hands(function()
				return PVP.GAME.result_handled == true or PVP.GAME.pending_death_screen == true
			end)
		)
	),
	P.sync("guest_out", 180),
	P.only("host", {
		wait = 2,
		run = function(S)
			S.check(PVP.GAME.result_handled == true, "the match ends while the host is in the shop")
			S.check(PVP.GAME.pending_death == nil, "no pending death is left open")
		end,
	}),
	P.only("guest", {
		wait = 2,
		run = function(S)
			S.check(PVP.GAME.result_handled == true, "the guest sees the result at once")
		end,
	}),
	P.snapshot("after_result")
)
