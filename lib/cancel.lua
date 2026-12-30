-- Pure rules for the cancel vote. The server counts the votes and each
-- player's late cancels (nakama actions/cancel.ts); ui/cancel_match.lua acts on these.

PVP.Cancel = {}
local Cancel = PVP.Cancel

-- The run status the server gives a cancelled run (GAME_ENDED).
Cancel.RUN_STATUS = "cancelled"

Cancel.Button = { HIDDEN = "hidden", OPEN = "open", LOCKED = "locked" }

-- Hidden without a server (or an MPAPI) that knows the vote.
function Cancel.button_state(lobby, is_practice)
	if is_practice or not lobby or not lobby.can_vote_cancel or not lobby:can_vote_cancel() then
		return Cancel.Button.HIDDEN
	end
	return lobby:get_late_cancels_left() == 0 and Cancel.Button.LOCKED or Cancel.Button.OPEN
end

local ERROR_KEYS = {
	already_voted = "k_pvp_cancel_voted",
	no_late_cancels = "k_pvp_cancel_none_left",
	other_no_late_cancels = "k_pvp_cancel_other_none_left",
}

-- The localization key of the message for a refused vote.
function Cancel.error_key(err)
	return ERROR_KEYS[type(err) == "table" and err.message or err] or "k_pvp_cancel_failed"
end
