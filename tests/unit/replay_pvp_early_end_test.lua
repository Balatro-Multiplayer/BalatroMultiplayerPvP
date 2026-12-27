-- Plain Lua test: a replayed Cash Out ends a PvP blind the player won with hands left.
-- Live, the referee ends that blind; a recording has no event for it, so without this the
-- replay sits at hand selection and the Cash Out waits for a round end that never comes.
-- Run from the repo root: luajit tests/unit/replay_pvp_early_end_test.lua
local handlers = {}
local cash_outs = 0
MPAPI = {
	OPCODE = setmetatable({}, {
		__index = function(_, key)
			return key
		end,
	}),
	playback = {
		register_handler = function(_, opcode, fn)
			handlers[opcode] = fn
		end,
		cash_out_when_ready = function()
			cash_outs = cash_outs + 1
		end,
	},
}
local pvp_boss
PVP = {
	UTILS = { AREA = {} },
	GAME = {},
	is_pvp_boss = function()
		return pvp_boss
	end,
}
G = {
	STATES = { SELECTING_HAND = 1, HAND_PLAYED = 2, DRAW_TO_HAND = 3, NEW_ROUND = 4, ROUND_EVAL = 5 },
	GAME = { current_round = {} },
}
dofile("lib/playback_handlers.lua")

local failures = 0
local function check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end

local function cash_out(state, hands_left, is_pvp, is_pov)
	PVP.GAME.end_pvp = false
	pvp_boss = is_pvp
	G.STATE = state
	G.GAME.current_round.hands_left = hands_left
	handlers.CASHOUT(nil, { is_pov = is_pov })
	return PVP.GAME.end_pvp
end

local S = G.STATES
check("a PvP blind still open with a hand left is ended", cash_out(S.SELECTING_HAND, 1, true, true), true)
check("also while the last played hand is being replaced", cash_out(S.DRAW_TO_HAND, 2, true, true), true)
check("a PvP blind that ended on its hands is left alone", cash_out(S.HAND_PLAYED, 0, true, true), false)
check("a round already being evaluated is left alone", cash_out(S.ROUND_EVAL, 1, true, true), false)
check("an ordinary blind is left alone", cash_out(S.SELECTING_HAND, 1, false, true), false)
check("the other player's Cash Out is left alone", cash_out(S.SELECTING_HAND, 1, true, false), false)
check("the Cash Out itself is still replayed each time", cash_outs, 5)

if failures > 0 then os.exit(1) end
print("replay_pvp_early_end_test: ok")
