-- Plain Lua test for the cancel vote (lib/cancel.lua, ui/cancel_match.lua).
-- Run from the repo root: lua5.4 tests/unit/cancel_match_test.lua
local failures = 0
local function check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end

local lobby, chat, queued, dispatched, refusal
local supported, left = true, nil
PVP = {
	GAME = {},
	end_pending_death = function() end,
	dispatch_action = function(key) dispatched[#dispatched + 1] = key end,
}
MPAPI = {
	chat = { addMessage = function(text) chat[#chat + 1] = text end },
	get_current_lobby = function() return lobby end,
}
G = {
	C = {}, FUNCS = { exit_overlay_menu = function() end },
	STAGES = { RUN = 1, MAIN_MENU = 2 }, STAGE = 1,
	E_MANAGER = { add_event = function(_, e) queued[#queued + 1] = e end },
}
function Event(e) return e end
function localize(arg)
	return type(arg) == "table" and arg.key .. " " .. table.concat(arg.vars, " ") or arg
end
dofile("lib/cancel.lua")
dofile("ui/cancel_match.lua")

local function reset()
	lobby = {
		can_vote_cancel = function() return supported end,
		get_late_cancels_left = function() return left end,
		get_players = function() return { { id = "a", displayName = "Ann" } } end,
		vote_cancel = function(_, cb) cb(refusal) end,
	}
	chat, queued, dispatched, refusal = {}, {}, {}, nil
	PVP.GAME, G.STAGE = {}, G.STAGES.RUN
end
reset()

local B = PVP.Cancel.Button
check("open", PVP.Cancel.button_state(lobby, false), B.OPEN)
check("hidden in practice", PVP.Cancel.button_state(lobby, true), B.HIDDEN)
check("hidden without a lobby", PVP.Cancel.button_state(nil, false), B.HIDDEN)
check("hidden on an old MPAPI", PVP.Cancel.button_state({}, false), B.HIDDEN)
left = 1
check("open with a late cancel left", PVP.Cancel.button_state(lobby, false), B.OPEN)
left = 0
check("locked with none left", PVP.Cancel.button_state(lobby, false), B.LOCKED)
supported = false
check("hidden on an old server", PVP.Cancel.button_state(lobby, false), B.HIDDEN)
supported, left = true, nil

G.FUNCS.mp_pvp_cancel_vote()
check("an accepted vote says nothing itself", #chat, 0)
refusal = { message = "no_late_cancels" }
G.FUNCS.mp_pvp_cancel_vote()
check("a refused vote says why", chat[1], "k_pvp_cancel_none_left")
check("a repeated vote", PVP.Cancel.error_key({ message = "already_voted" }), "k_pvp_cancel_voted")
check("any other refusal", PVP.Cancel.error_key({ message = "contested" }), "k_pvp_cancel_failed")

reset()
PVP.note_cancel_vote({ player_id = "a", count = 1, total = 2, window = 30 })
check("a vote names the player and the count", chat[1], "k_pvp_cancel_by Ann 1 2")
check("the notice waits the window", queued[1].delay, 30)
queued[1].func()
check("a lapsed vote is announced", chat[2], "k_pvp_cancel_expired")

reset()
PVP.note_cancel_vote({ player_id = "a", count = 1, total = 2, window = 30 })
PVP.show_cancelled_screen()
check("a cancelled match shows the draw screen", dispatched[1], "drawGame")
check("with its own title", PVP.GAME.cancelled, true)
check("a late outcome is ignored", PVP.GAME.result_handled, true)
queued[1].func()
check("no expiry notice after the cancel", #chat, 1)
PVP.show_cancelled_screen()
check("the screen shows once", #dispatched, 1)

reset()
PVP.GAME.eliminated = true
PVP.show_cancelled_screen()
check("an eliminated player keeps their screen", #dispatched, 0)
check("and is told", chat[1], "k_pvp_cancelled_text_1")

reset()
G.STAGE = G.STAGES.MAIN_MENU
PVP.show_cancelled_screen()
check("nothing outside a run", #dispatched, 0)

if failures > 0 then os.exit(1) end
