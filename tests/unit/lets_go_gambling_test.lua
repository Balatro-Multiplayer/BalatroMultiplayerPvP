-- Plain Lua test for objects/jokers/lets_go_gambling.lua: X Mult and money share one roll outside PvP,
-- and roll on separate queues in a PvP Blind, where X Mult is keyed by hands left.
-- Run from the repo root: luajit tests/unit/lets_go_gambling_test.lua
local def
local pvp = false
local hits, rolls = {}, {}
SMODS = {
	Atlas = function() end,
	pseudorandom_probability = function(_, seed)
		rolls[#rolls + 1] = seed
		return hits[seed] or false
	end,
}
MPAPI = {
	Joker = function(d)
		def = d
	end,
}
PVP = {
	is_phantom = function()
		return false
	end,
	is_pvp_boss = function()
		return pvp
	end,
	order_round_based = function()
		return "3bl_mp_nemesisBoss"
	end,
}
G = { jokers = {}, GAME = { current_round = { hands_left = 0 } } }
localize = function(key)
	return key
end

assert(loadfile("objects/jokers/lets_go_gambling.lua"))()

local failures = 0
local function check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end

local MONEY = "j_mp_lets_go_gambling"
local XMULT = "j_mp_lets_go_gambling_xmult3bl_mp_nemesisBoss_0"
local MISFIRE = "j_mp_lets_go_gambling_misfire"
local card = { ability = { extra = def.config.extra } }
local function run(in_pvp, ...)
	pvp, hits, rolls = in_pvp, {}, {}
	for _, seed in ipairs({ ... }) do
		hits[seed] = true
	end
	return def.calculate(def, card, { cardarea = G.jokers, joker_main = true }) or {}
end

local ret = run(false, MONEY)
check("outside PvP a hit gives X Mult", ret.x_mult, 4)
check("outside PvP a hit gives money", ret.dollars, 10)
check("outside PvP only the shared queue rolls", table.concat(rolls, ","), MONEY)
ret = run(false, XMULT)
check("outside PvP a miss gives nothing", next(ret), nil)

ret = run(true, MONEY)
check("PvP money hit gives money", ret.dollars, 10)
check("PvP money hit gives no X Mult", ret.x_mult, nil)
ret = run(true, XMULT)
check("PvP X Mult hit gives X Mult", ret.x_mult, 4)
check("PvP X Mult hit gives no money", ret.dollars, nil)
check("PvP miss still advances the money queue", table.concat(rolls, ","), table.concat({ MONEY, XMULT, MISFIRE }, ","))
G.GAME.current_round.hands_left = 1
ret = run(true, XMULT)
check("PvP X Mult on an earlier hand uses another queue", ret.x_mult, nil)
G.GAME.current_round.hands_left = 0
ret = run(true, MISFIRE)
check("PvP misfire alone still sends", ret.send, true)

if failures > 0 then
	print(failures .. " failure(s)")
	os.exit(1)
end
print("all passed")
