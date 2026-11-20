-- Run from the repo root: luajit tests/unit/tournament_views_test.lua
-- PVP.Tournaments.load(id) stores a tournament's view under the id it asked
-- for, even when the answers come back late and in another order.

local noop = function() end
sendWarnMessage = noop
PVP = {
	T = function(key)
		return key
	end,
	TournamentTime = { observe_server_now = noop },
	match_log = noop,
}

-- RPC answers are held until the test sends them.
local pending = {}
MPAPI = {
	networking = {
		nakama_lobby = {
			rpc = function(rpc_id, body, cb)
				pending[#pending + 1] = { rpc_id = rpc_id, body = body, cb = cb }
			end,
		},
	},
}
local function answer(i, err, data)
	local call = table.remove(pending, i)
	call.cb(err, data)
end

dofile("pvp_api/tournament/net.lua")
local TN = PVP.Tournaments

local failures = 0
local function check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end

local changes = 0
TN.on_change(function()
	changes = changes + 1
end)

-- Load A, then B (the player moved on); A answers last.
TN.load("A")
TN.load("B")
check("one request each", #pending, 2)
answer(2, nil, { tournament = { summary = { id = "B" } } })
answer(1, nil, { tournament = { summary = { id = "A" } } })
check("B's view is B's", TN.state.views.B.summary.id, "B")
check("A's late answer goes to A", TN.state.views.A.summary.id, "A")
check("every answer is announced", changes, 2)

-- A second load of an id already loading waits for the first.
TN.load("A")
TN.load("A")
check("one request per id at a time", #pending, 1)

-- A refusal is kept per id, and the last good view stays.
answer(1, "Tournament not found")
check("the error is A's", TN.state.view_errors.A, "Tournament not found")
check("B has no error", TN.state.view_errors.B, nil)
check("A keeps its last view", TN.state.views.A.summary.id, "A")
TN.load("A")
answer(1, nil, { tournament = { summary = { id = "A" } } })
check("a good answer clears the error", TN.state.view_errors.A, nil)

TN.load(nil)
check("no id, no request", #pending, 0)

if failures > 0 then
	os.exit(1)
end
