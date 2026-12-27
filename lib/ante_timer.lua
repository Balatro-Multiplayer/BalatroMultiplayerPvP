-- An Ante timer that runs out on the timered player costs a life and starts again by
-- itself on the same opponent. It stops when the PvP blind starts (which clears the
-- timer flags) or when that life was the player's last.

PVP.AnteTimer = {}

-- Runs on the timered side when its copy of the Ante timer reaches 0.
function PVP.AnteTimer.on_run_out()
	PVP.GAME.timer_resent = false
	local lives_left = PVP.GAME.lives
	if PVP.GAME.timers_forgiven < PVP.LOBBY.config.timer_forgiveness then
		PVP.GAME.timers_forgiven = PVP.GAME.timers_forgiven + 1
	else
		PVP.ACTIONS.fail_timer()
		lives_left = lives_left - 1
	end
	if lives_left <= 0 then return end
	PVP.GAME.timer = PVP.UTILS.timer_base()
	PVP.GAME.timer_consumed = false
	PVP.ACTIONS.announce_ante_timer_restart(PVP.GAME.timer)
end

-- Runs on the waiting side when the timered side restarted. A restart that arrives
-- after the waiting side stopped its timer (the PvP blind began) is dropped.
-- `rejoined`: the timered side sends it to a player who rejoined, who has no timer yet.
function PVP.AnteTimer.receive_restart(time, rejoined)
	local running = PVP.GAME.timer_started or PVP.GAME.nemesis_timer_started
	if not (running or rejoined) then return end
	if not running then PVP.GAME.timer_started = true end
	if not rejoined then PVP.GAME.enemy.timer_run_outs = (PVP.GAME.enemy.timer_run_outs or 0) + 1 end
	PVP.GAME.enemy.timer_run_out_reported = false
	PVP.GAME.timer = time
	PVP.GAME.timer_consumed = false
end

-- Runs when the opponent comes back from a disconnect: tells it the timer it missed.
function PVP.AnteTimer.on_opponent_back()
	if PVP.GAME.nemesis_timer_started then
		PVP.ACTIONS.announce_ante_timer_restart(PVP.GAME.timer, true)
	elseif PVP.GAME.timer_started then
		PVP.ACTIONS.announce_ante_timer(PVP.GAME.timer, true)
	end
end

-- Runs on the waiting side when its copy of the Ante timer is at 0. A timered player who is
-- offline cannot report the run-out; on their last life it decides the match, so the host
-- settles it instead of waiting for the server to give up their seat.
-- A player who reported the run-out and dropped before their restart arrived has paid for it.
function PVP.AnteTimer.settle_offline_run_out()
	local lobby = MPAPI.get_current_lobby()
	if not (lobby and lobby.is_host and PVP.GAME.timer_started) then return end
	if PVP.GAME.enemy.timer_run_out_reported then return end
	if (PVP.GAME.enemy.timer_run_outs or 0) < PVP.LOBBY.config.timer_forgiveness then return end
	local players = lobby:get_players()
	if #players ~= 2 then return end
	for _, player in ipairs(players) do
		local state = PVP.REF.players[player.id]
		if player.id ~= lobby.player_id and player.is_away and state and state.lives == 1 then
			PVP.referee_on_fail_timer(player.id)
		end
	end
end
