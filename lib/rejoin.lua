-- PvP's side of the crash rejoin. The flow itself (join the lobby first, skip to the last
-- checkpoint, play the tail, resume) is MPAPI's: BalatroMultiplayerAPI/api/playback/rejoin.lua.
-- PvP supplies the hooks: what its run start needs from the log, how to boot the catch-up run,
-- and the state to restore before the run goes live (the lobby mirror, the lobby kind).
--
-- Lives and the Nemesis or Teams target are not rebuilt here. The host sends them when it hears
-- the player is back (PVP.referee_on_player_reconnected); MPAPI holds those messages while the
-- player catches up and plays them once the lobby is attached, after the mirror below has reset
-- the live part of the game state. The opponent's REPLAY_TAIL is held and applied the same way
-- (pvp_api/lobby_bridge.lua).
--
-- PvP sets a catch-up limit: the server forfeits a seat that is still catching up after 3 min
-- (nakama lobby/catch_up.ts, keyed by this mod's id).

local function read_lobby_info(args, bootstrap)
	local options = args.options or {}
	bootstrap.sleeve = options.sleeve
	bootstrap.challenge = options.challenge
	bootstrap.the_order_enabled = options.the_order_enabled
end

local function read_run_info(args, bootstrap)
	bootstrap.deck = args.deck
end

-- What the live match decides, so the catch-up's values are dropped. Everything else in PVP.GAME
-- belongs to the rebuilt run.
local LIVE_KEYS = {
	"lives",
	"ready_blind",
	"ready_blind_text",
	"next_blind_context",
	"end_pvp",
	"pvp_countdown_in_progress",
	"round_sync",
	"entry_sync",
	"timer_started",
	"nemesis_timer_started",
	"timer_threshold_pending",
}
local LIVE_ENEMY_KEYS = { "score", "real_score", "score_text", "hands", "hands_text", "info_received" }

-- The live lobby replaces the local playback one.
local function attach(lobby, _ctx)
	-- _start_playback ran the catch-up as a practice session; left set, the resumed run stays in
	-- practice mode and its PvP blinds never reach the referee, so the round never resolves.
	PVP.SP.practice = false
	PVP.SP.playback_gamemode = nil
	PVP._pvp_kind = PVP.rejoined_lobby_kind(lobby)
	-- The same wiring PVP.pvp_join_lobby does (opponent mirror, HUD, lobby events). It runs before
	-- MPAPI plays the held messages, so the host's lives and target resend lands on a reset state.
	local run_state = PVP.GAME
	PVP.setup_lobby_mirror(lobby)
	-- The mirror starts a new PVP.GAME. Keep the run's own table: it has the run's counters, and
	-- the HUD already on screen reads the opponent's score from it.
	for _, key in ipairs(LIVE_KEYS) do
		run_state[key] = PVP.GAME[key]
	end
	for _, key in ipairs(LIVE_ENEMY_KEYS) do
		run_state.enemy[key] = PVP.GAME.enemy[key]
	end
	PVP.GAME = run_state
	-- The money check (lovely/ce.toml) only counts in a live lobby, so it missed the catch-up's money.
	PVP.GAME.real_money = tostring(G.GAME.dollars)
	-- The rebuilt state knows none of the opponent's skips. Their first update carries the whole
	-- run's total, which must be taken as the baseline, not counted as skips since the last PvP.
	PVP.GAME.enemy.skips_resync = true
end

MPAPI.playback.register_rejoin_hooks(PVP.id, {
	playback_mod_id = "pvp",
	-- PVP._start_playback starts its run through Game:start_run, so a staged Run save is what
	-- the catch-up run starts from; the match state comes back through lib/run_save.lua.
	supports_run_save = true,
	read_lobby_info = read_lobby_info,
	read_run_info = read_run_info,
	start_run = function(bootstrap, on_ready)
		PVP._start_playback(bootstrap, on_ready)
	end,
	attach = attach,
	-- The seat was lost before the run went live (the 3 min catch-up limit, a forfeit, a closed
	-- lobby): what is left is the local catch-up run, which nobody can play on. Leave it.
	aborted = function()
		PVP._drop_playback_waiters()
		G.FUNCS.go_to_menu()
	end,
})
