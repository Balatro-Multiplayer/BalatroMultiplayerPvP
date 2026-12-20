-- Plain Lua test for lib/rejoin.lua: going live after a crash keeps the rebuilt run's state and
-- takes only the live match's part from the fresh lobby state.
-- Run from the repo root: luajit tests/unit/rejoin_state_test.lua
local function fresh_state()
	return {
		lives = 0,
		ready_blind = false,
		real_money = 0,
		furthest_blind = 0,
		pincher_index = -3,
		enemy = { score_text = "0", info_received = false, sells = 0 },
	}
end

local hooks
PVP = {
	id = "pvp",
	SP = { practice = true },
	rejoined_lobby_kind = function() end,
	setup_lobby_mirror = function()
		PVP.GAME = fresh_state()
	end,
}
MPAPI = {
	playback = {
		register_rejoin_hooks = function(_, registered)
			hooks = registered
		end,
	},
}
dofile("lib/rejoin.lua")

G = { GAME = { dollars = 18 } }
PVP.GAME = {
	lives = 4,
	ready_blind = true,
	round_sync = { id = "playback" },
	real_money = 4,
	furthest_blind = 12,
	pincher_index = -1,
	enemy = { score_text = "???", info_received = true, sells = 2 },
}
local hud_enemy = PVP.GAME.enemy
hooks.attach({})

assert(PVP.GAME.real_money == "18", "the money check does not match the run's money")
assert(PVP.GAME.furthest_blind == 12, "furthest_blind was wiped")
assert(PVP.GAME.pincher_index == -1, "pincher_index was wiped")
assert(PVP.GAME.enemy.sells == 2, "the opponent's sells were wiped")
assert(PVP.GAME.enemy == hud_enemy, "the HUD reads a state the match no longer updates")
assert(PVP.GAME.lives == 0 and PVP.GAME.ready_blind == false, "the live state was not reset")
assert(PVP.GAME.round_sync == nil, "the playback lobby's round was kept")
assert(PVP.GAME.enemy.score_text == "0" and PVP.GAME.enemy.info_received == false)
assert(PVP.GAME.enemy.skips_resync == true)
print("ok   going live keeps the run's state and resets the live match's part")
