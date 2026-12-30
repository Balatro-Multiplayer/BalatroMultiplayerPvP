-- luajit tests/test_dice_patch.lua ../BalatroMultiplayerAPI
local H = dofile("tests/support/harness.lua")
local check = H.check
Game = {}
SMODS.injectItems = function() end
SMODS.Center = { generate_ui = function() end }
SMODS.get_probability_vars = function(_, numerator, denominator, _, _, no_mod)
	return no_mod and numerator or numerator * G.GAME.probabilities.normal, denominator
end
local centers = G.P_CENTERS
centers.j_oops = { config = {} }
centers.j_8_ball = { config = { extra = 4 } }
centers.j_space = { config = { extra = 4 } }
centers.m_lucky = { config = { mult = 20, p_dollars = 20 } }
dofile(arg[1] .. "/api/ruleset/reworks.lua")
dofile("layers/dice_patch.lua")
SMODS.injectItems()

local function start(patched)
	H.start_run("expanded", "lobby")
	if patched then MPAPI.add_modifier("dice_patch") end
	MPAPI.LoadReworks(MPAPI.get_active_ruleset())
	G.GAME.probabilities = { normal = 1 }
end

H.section("The Dice Patch changes both displayed and rolled odds", function()
	start(true)
	check(centers.j_space.config.extra == 3 and centers.j_8_ball.config.extra == 3, "1 in 3")
	local lucky = centers.m_lucky.config
	check(lucky.mult == 20 and lucky.p_dollars == 20, "unchanged Lucky rewards")
	for _, roll in ipairs({ false, true }) do
		local _, money = SMODS.get_probability_vars(nil, 1, 15, "lucky_money", roll)
		local _, mult = SMODS.get_probability_vars(nil, 1, 5, "lucky_mult", roll)
		local _, raw = SMODS.get_probability_vars(nil, 1, 15, "lucky_money", roll, true)
		check(money == 10 and mult == 5 and raw == 15, "only modify Lucky's money roll")
	end

	local oops = centers.j_oops
	local card = { ability = oops.config }
	local tooltip = oops:loc_vars({}, card)
	check(tooltip.key == "j_mp_oops_dice_patch" and tooltip.vars[1] == 1.75, "Oops tooltip")
	-- Vanilla applies its own factor of two after the center hook.
	local odds = G.GAME.probabilities
	for i = 1, 2 do
		oops:add_to_deck(card)
		odds.normal = odds.normal * 2
		check(odds.normal == 1.75 ^ i, "Oops stacks")
	end
	for i = 1, 0, -1 do
		oops:remove_from_deck(card)
		odds.normal = odds.normal / 2
		check(odds.normal == 1.75 ^ i, "Oops removal reverses the multiplier")
	end
end)

H.section("A rematch without The Dice Patch restores vanilla centers", function()
	start(false)
	local oops = centers.j_oops
	check(oops.add_to_deck == nil and oops.remove_from_deck == nil, "no leftover callbacks")
	check(oops.loc_vars == nil and oops.generate_ui == nil, "vanilla tooltip")
	check(centers.j_space.config.extra == 4 and centers.j_8_ball.config.extra == 4, "1 in 4")
	local _, money = SMODS.get_probability_vars(nil, 1, 15, "lucky_money", true)
	check(money == 15 and centers.m_lucky.config.pvp_money_odds == nil, "vanilla Lucky odds")
end)

H.finish()
