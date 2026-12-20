-- Host and guest meet in a Nemesis lobby, play one PvP blind, and must agree afterwards.
-- Ante 2 is a fixture (P.jump_to_pvp); the PvP blind itself is played.
-- Run with scripts/run_pair.sh pair_pvp_blind.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()

-- Exercise the game's codec on each client's populated PvP state without writing
-- a checkpoint or replacing the live match. A failed hook is absent from collect_state.
local function check_run_save(phase)
	return {
		run = function(S)
			local saves = MPAPI.run_save
			local state = assert(saves.collect_state()[PVP.id], "missing PvP state " .. phase)
			local restored = assert(saves.codec.unpack(saves.codec.pack(state)))
			S.check(restored.lives == PVP.GAME.lives, "run save preserves lives " .. phase)
			S.check(restored.ante_key == PVP.GAME.ante_key, "run save preserves ante key " .. phase)
		end,
	}
end

return P.steps(
	P.connect(),
	P.lobby(PVP.GamemodeKey.PVP_NEMESIS),
	P.sync("in_lobby"),
	P.start(),
	P.reach_blind_select(),
	P.jump_to_pvp(2),
	P.play_pvp_blind(check_run_save("after Ready")),
	P.sync("pvp_blind_resolved", 180),
	check_run_save("after PvP"),
	P.snapshot("after_pvp_1")
)
