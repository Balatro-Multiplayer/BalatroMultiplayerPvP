-- Run from the repo root: luajit tests/unit/smallworld_vouchers_test.lua
local active, opening, pool, rolls, layer
MPAPI = {
	Layer = function(_, def) layer = def end,
	should_exclude_from_pool = function() return false end,
}
PVP = { LOBBY = { config = {} }, is_layer_active = function(key) return active and key == "smallworld" end }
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

local tier1 = {
	"v_overstock_norm", "v_clearance_sale", "v_hone", "v_reroll_surplus", "v_crystal_ball", "v_telescope",
	"v_grabber", "v_wasteful", "v_tarot_merchant", "v_planet_merchant", "v_seed_money", "v_blank",
	"v_magic_trick", "v_hieroglyph", "v_directors_cut", "v_paint_brush",
}
function pseudoseed(key) return key end
function pseudoshuffle(list, seed)
	local n = #list
	if n == 0 then return end
	local copy = {}
	for i = 1, n do copy[i] = list[(i + #seed) % n + 1] end
	for i = 1, n do list[i] = copy[i] end
end
local function manhunt_pool() return PVP.LOBBY.config.manhunt end
G.P_TAGS = {}
G.P_CENTERS = {
	v_mp_hieroglyph_manhunt = { set = "Voucher", in_pool = manhunt_pool },
	v_mp_petroglyph_manhunt = { set = "Voucher", in_pool = manhunt_pool, requires = { "v_mp_hieroglyph_manhunt" } },
	v_petroglyph = { set = "Voucher", requires = { "v_hieroglyph" } },
}
for _, key in ipairs(tier1) do G.P_CENTERS[key] = { set = "Voucher" } end

local function survivors(manhunt, smallerworld)
	PVP.LOBBY.config = { manhunt = manhunt, smallerworld = smallerworld }
	PVP.LOBBY.code = smallerworld and "ABCDE" or nil
	-- banned by attrition
	G.GAME = { banned_keys = { v_hieroglyph = true, v_directors_cut = true } }
	layer.calculate(layer, { apply_bans = true })
	local left = {}
	for key, v in pairs(G.P_CENTERS) do
		if not v.requires and not G.GAME.banned_keys[key] and (not v.in_pool or v:in_pool({})) then
			left[#left + 1] = key
		end
	end
	table.sort(left)
	return left
end

local left = survivors(false)
assert(#left == 4, "want 4 vouchers, got " .. #left .. ": " .. table.concat(left, ","))
for _, key in ipairs(left) do assert(key ~= "v_mp_hieroglyph_manhunt" and key ~= "v_hieroglyph") end
assert(not G.GAME.banned_keys.v_mp_hieroglyph_manhunt)
assert(#survivors(true) == 4)
assert(#survivors(false, true) == 2)
G.P_CENTERS = { v_a = { set = "Voucher" }, v_b = { set = "Voucher" }, v_c = { set = "Voucher" } }
assert(#survivors(false) == 3)
print("Small World opening voucher tests passed")
