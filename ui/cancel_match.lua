-- The cancel vote: the pause menu's button, the chat lines, and the screen a
-- cancelled match ends on. The server ends the match (GAME_ENDED, cancelled).

local function say(text)
	if MPAPI.chat and MPAPI.chat.addMessage then
		MPAPI.chat.addMessage(text, G.C.BLUE)
	end
end

function G.FUNCS.mp_pvp_cancel_vote()
	G.FUNCS.exit_overlay_menu()
	local lobby = MPAPI.get_current_lobby()
	if not lobby or not lobby.vote_cancel then
		return
	end
	lobby:vote_cancel(function(err)
		if err then
			say(localize(PVP.Cancel.error_key(err)))
		end
	end)
end

local latest_vote

-- Every client, on each counted vote (MPAPI.LobbyEvent.CANCEL_VOTE).
function PVP.note_cancel_vote(vote)
	latest_vote = vote
	local lobby = MPAPI.get_current_lobby()
	local name = vote.player_id
	for _, p in ipairs(lobby and lobby:get_players() or {}) do
		if p.id == vote.player_id then
			name = p.displayName or name
		end
	end
	say(localize({ type = "variable", key = "k_pvp_cancel_by", vars = { name, vote.count, vote.total } }))
	-- Real time: the game may be paused or sped up.
	G.E_MANAGER:add_event(Event({
		trigger = "after",
		timer = "REAL",
		delay = vote.window,
		blocking = false,
		blockable = false,
		func = function()
			-- A later vote has its own notice; an ended match needs none.
			local current = MPAPI.get_current_lobby()
			if latest_vote == vote and current and current:can_vote_cancel() then
				latest_vote = nil
				say(localize("k_pvp_cancel_expired"))
			end
			return true
		end,
	}))
end

-- The match was cancelled. Like the contested screen, this is the draw screen
-- with another title, and it reports no result.
function PVP.show_cancelled_screen()
	latest_vote = nil
	if PVP.GAME.cancelled or PVP.GAME.won or PVP.GAME.draw or G.STAGE ~= G.STAGES.RUN then
		return
	end
	-- An outcome the referee sends late must not replace this screen.
	PVP.GAME.result_handled = true
	-- Already out of a bigger match: that player has their lose screen.
	if PVP.GAME.eliminated then
		say(localize("k_pvp_cancelled_text_1"))
		return
	end
	PVP.GAME.cancelled = true
	PVP.end_pending_death()
	G.FUNCS.exit_overlay_menu()
	PVP.dispatch_action("drawGame")
end
