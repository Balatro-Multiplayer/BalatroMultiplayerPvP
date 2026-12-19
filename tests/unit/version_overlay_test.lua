-- Plain Lua test: when the lobby bridge shows the version mismatch overlay.
-- A fake lobby records the bridge's event handlers; the test fires the events
-- the way MPAPI does and counts overlays.
-- Run from the repo root: luajit tests/unit/version_overlay_test.lua
local noop = function() end
PVP = {
	LOBBY = { config = {}, deck = {} },
	GAME = {},
	UTILS = {},
	UI = { UTILS = {} },
	SETUP = { apply_results = noop },
	LobbyAccess = {},
	TRAP_ROW = { on_player_back = noop, forget = noop },
	reset_game_states = noop,
	resolve_current_lobby_settings = noop,
	version = "1.0.3",
}
local queued = {}
G = { STAGE = 1, STAGES = { RUN = 2 }, E_MANAGER = { add_event = function(_, e) queued[#queued + 1] = e end } }
Event = function(t) return t end
local EVENTS = {}
for _, name in ipairs({
	"CONNECTED", "PLAYER_JOINED", "PLAYER_INFO", "PLAYER_LEFT", "DISCONNECTED", "ERROR",
	"PLAYER_CATCHING_UP", "PLAYER_DISCONNECTED", "PLAYER_RECONNECTED", "REPLAY_TAIL",
	"METADATA_CHANGED", "PLAYER_STANDING_CHANGED", "HOST_CHANGED", "SETUP_CHANGED",
	"PLAYER_READY_CHANGED", "GAME_STARTED", "CONTESTED", "GAME_ENDED", "SNAPSHOT_APPLIED",
}) do
	EVENTS[name] = name
end
MPAPI = {
	LobbyEvent = EVENTS,
	matchmaking = { group = {} },
	apply_default_modifiers = noop,
	add_modifier = noop,
	modifiers_serialize = noop,
	refresh_current_view = noop,
	create_lobby_ui = noop,
}

dofile("lib/version_gate.lua")
PVP.refresh_verified_lobby = function() end -- lib/verified_lobby.lua has its own test
dofile("pvp_api/lobby_bridge.lua")

love = { timer = { getTime = function() return 0 end } }
local overlays = {}
PVP.UI.UTILS.overlay_message = function(text)
	overlays[#overlays + 1] = text
end
function localize()
	return "mismatch line"
end

local players = {}
local lobby = { player_id = "me", is_host = false, code = "ABC", handlers = {} }
function lobby:on(event, fn)
	self.handlers[event] = fn
end
function lobby:get_players()
	return players
end
function lobby:get_metadata()
	return {}
end
MPAPI.get_current_lobby = function()
	return lobby
end
local function fire(event, ...)
	lobby.handlers[event](...)
end

PVP.UTILS.version_mismatches = function()
	return PVP.VersionGate.mismatches(PVP.version, lobby:get_players(), lobby.player_id)
end

local failures = 0
local function check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end

PVP.setup_lobby_mirror(lobby)

-- A joiner gets the host in the first snapshot: only CONNECTED fires.
players = {
	{ id = "me", mods = { "MultiplayerPvP-1.0.3" } },
	{ id = "host", mods = { "MultiplayerPvP-1.0.4" } },
}
fire("CONNECTED")
check("joiner sees the overlay once the snapshot arrives", #overlays, 1)
fire("PLAYER_INFO", "host")
check("a second check of the same mismatch stays quiet", #overlays, 1)

-- A disconnect identifies the player and tells the opponent it is waiting.
fire("PLAYER_DISCONNECTED", "host")
for _, e in ipairs(queued) do e.func() end -- the grace period passes
check("disconnect identifies the player", overlays[#overlays], "host disconnected.\nWaiting for reconnection...")

-- A later leave is the expired reconnect grace period, and re-arms the mismatch overlay.
players = { { id = "me", mods = { "MultiplayerPvP-1.0.3" } } }
fire("PLAYER_LEFT", "host")
check("expired reconnect identifies the player", overlays[#overlays], "host did not reconnect.")
check("leaving re-arms the overlay", PVP._version_mismatch_shown, false)
players = {
	{ id = "me", mods = { "MultiplayerPvP-1.0.3" } },
	{ id = "other", mods = { "MultiplayerPvP-1.0.5" } },
}
fire("PLAYER_JOINED", "other")
check("a later mismatch shows again", #overlays, 4)

-- Leaving the lobby re-arms too.
fire("DISCONNECTED")
check("disconnect re-arms the overlay", PVP._version_mismatch_shown, false)

if failures > 0 then os.exit(1) end
