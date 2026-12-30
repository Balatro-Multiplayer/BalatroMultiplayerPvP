-- Run from the repo root: luajit tests/unit/smallworld_vouchers_test.lua
local active, opening, pool, rolls
MPAPI = { Layer = function() end }
PVP = {
	on_run_start = function(_, setup) return setup end,
	is_layer_active = function(key) return active and key == "smallworld" end,
}
Back, Card, Tag = {}, {}, {}
G = {}
Game = {
	start_run = function(self, args)
		local offers = { spawn = {} }
		for i, key in ipairs(opening) do
			offers[i] = key
			offers.spawn[key] = true
		end
		-- MPAPI applies these bans after selecting the opening offers, before it returns.
		self.GAME = {
			current_round = { voucher = offers },
			banned_keys = { v_clearance_sale = true, v_grabber = true, v_blank = true },
		}
		return "started"
	end,
}
SMODS = {
	get_next_vouchers = function(offers)
		rolls = rolls + 1
		for _, key in ipairs(pool) do
			if #offers >= #opening then break end
			if not offers.spawn[key] then
				offers[#offers + 1] = key
				offers.spawn[key] = true
			end
		end
		return offers
	end,
}
dofile("layers/smallworld.lua")

local function check(initial, replacements, expected, expected_rolls, args)
	opening, pool, rolls = initial, replacements, 0
	assert(Game.start_run(G, args or {}) == "started")
	local offers = G.GAME.current_round.voucher
	assert(table.concat(offers, ",") == table.concat(expected, ","))
	assert(rolls == expected_rolls)
	local spawn_count = 0
	for _ in pairs(offers.spawn) do spawn_count = spawn_count + 1 end
	assert(spawn_count == #expected)
	for _, key in ipairs(expected) do assert(offers.spawn[key]) end
end

active = true
local match_offers = { "v_clearance_sale", "v_grabber" }
local allowed = { "v_telescope", "v_crystal_ball" }
check(match_offers, allowed, allowed, 1)
check({ "v_grabber", "v_telescope" }, allowed, allowed, 1)
check(allowed, {}, allowed, 0)
check({ "v_grabber" }, { "v_blank" }, { "v_blank" }, 1)
check(match_offers, {}, match_offers, 0, { savetext = {} })
active = false
check(match_offers, {}, match_offers, 0)
print("Small World opening voucher tests passed")
