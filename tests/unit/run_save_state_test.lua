-- Run from the repo root: luajit tests/unit/run_save_state_test.lua
-- Headless check for live objects leaking into the save. The pair_pvp_blind
-- scenario checks the actual Balatro codec, which isn't available under LuaJIT.
local function check_data(value, path, ancestors)
	local kind = type(value)
	if kind == "string" or kind == "number" or kind == "boolean" then return end
	assert(kind == "table", path .. " contains a " .. kind)
	assert(not ancestors[value], path .. " contains a cycle")
	ancestors[value] = true
	for key, child in pairs(value) do
		assert(type(key) == "string" or type(key) == "number", path .. " has a " .. type(key) .. " key")
		check_data(child, path .. "." .. tostring(key), ancestors)
	end
	ancestors[value] = nil
end

local registered
local lobby = {
	_game = { started = { run_id = "run-1" } },
	_pvp_entry_client_id = "client",
	send = function() end,
}
Game = { update = function() end }
G = { GAME = { round_resets = { ante = 2 }, blind_on_deck = "Boss" } }
PVP = { id = "MultiplayerPvP", GAME = { lives = 4, enemy = { score = "0" } } }
-- The fresh-match defaults (core.lua's PVP.reset_game_states), cut down to a few keys.
function PVP.reset_game_states()
	PVP.GAME = { lives = 0, timer = 120, enemy = { score = "0" } }
end
local in_session = true
function PVP.in_session()
	return in_session
end
MPAPI = {
	get_current_lobby = function()
		return lobby
	end,
	run_save = {
		register_state = function(mod_id, hooks)
			registered = { mod_id = mod_id, hooks = hooks }
		end,
	},
}
dofile("pvp_api/entry_sync.lua")
dofile("pvp_api/round_sync.lua")
dofile("lib/run_save.lua")
assert(registered and registered.mod_id == "MultiplayerPvP", "registers under the mod id")

local saved = registered.hooks.save()
assert(saved and saved.lives == 4 and saved.enemy.score == "0", "gives the match state in a session")
PVP.GAME.next_blind_context = { UIBox = {} }
assert(registered.hooks.save().next_blind_context == nil, "leaves out the blind button, a UI node that cannot be saved")
assert(PVP.GAME.next_blind_context ~= nil, "and does not touch the live state")
assert(PVP.set_blind_readiness(true, 4))
local ready = registered.hooks.save()
check_data(ready, "after Ready", {})
assert(ready.entry_sync == nil, "leaves out the blind entry retry, which holds the live lobby object")
assert(PVP.GAME.entry_sync ~= nil, "and keeps it in the live state")
assert(PVP.begin_round_sync("round-1", "host"))
local round = registered.hooks.save()
check_data(round, "after round start", {})
assert(round.round_sync == nil, "leaves out the round sync, which holds the live lobby object")
assert(PVP.GAME.round_sync ~= nil, "and keeps it in the live state")
assert(round.lives == 4 and round.enemy.score == "0", "keeps gameplay state alongside live sync objects")

-- Hypothetical features accidentally stored on the live game. Require the
-- checker to identify the leak, not just throw an unrelated error.
local function expect_leak(owner, key, value, expected)
	assert(owner[key] == nil)
	owner[key] = value
	local snapshot = registered.hooks.save()
	local ok, err = pcall(check_data, snapshot, "save", {})
	owner[key] = nil
	assert(not ok, "missed leak: " .. expected)
	assert(err:find(expected, 1, true), err)
end

expect_leak(PVP.GAME, "rematch_sync", { lobby = lobby }, "save.rematch_sync.lobby.send contains a function")
expect_leak(
	PVP.GAME.enemy,
	"badges",
	{ { on_click = function() end } },
	"save.enemy.badges.1.on_click contains a function"
)
expect_leak(PVP.GAME, "votes_by_player", { [{ id = "guest" }] = true }, "save.votes_by_player has a table key")

local panel = { button = {} }
panel.button.parent = panel
expect_leak(PVP.GAME, "rematch_panel", panel, "save.rematch_panel.button.parent contains a cycle")

-- Two paths to the same data aren't a cycle unless one leads back to an ancestor.
PVP.GAME.targets = { current = PVP.GAME.enemy, previous = PVP.GAME.enemy }
check_data(registered.hooks.save(), "save", {})
PVP.GAME.targets = nil

in_session = false
assert(registered.hooks.save() == nil, "gives nothing outside a session")

-- load: the saved match state goes over a fresh match, so nothing of the live state is kept.
PVP.GAME = { lives = 1, timer = 99, next_blind_context = "live", entry_sync = "live", watched_leftover = true }
registered.hooks.load({ lives = 3, enemy = { score = "7" }, ante_key = "k" })
assert(PVP.GAME.lives == 3 and PVP.GAME.enemy.score == "7" and PVP.GAME.ante_key == "k", "saved values are back")
assert(PVP.GAME.timer == 120, "a value the save does not hold is the fresh-match default")
assert(PVP.GAME.watched_leftover == nil, "and a key only the live state had is gone")
assert(PVP.GAME.next_blind_context == nil, "and the blind button is not kept from the other run")
assert(PVP.GAME.entry_sync == nil, "and the blind entry retry is not kept either")
print("run_save_state_test: ok")
