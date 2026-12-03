-- Plain Lua test for FN.PRE.in_play (compatibility/Preview/InitPreview.lua) and the
-- config-tab toggle that feeds it. Uses the real session.lua / practice_mode.lua /
-- InitPreview.lua / config_tab.lua with stubbed game globals.
-- Run from the repo root: lua tests/unit/preview_in_play_test.lua
local lobby, busy = nil, nil -- what MPAPI reports: current lobby, engaged/queued mod
MPAPI = {
	get_current_lobby = function() return lobby end,
	get_busy_mod = function() return busy end,
	on_lobby_gone = function() end,
}
PVP = {
	id = "MultiplayerPvP",
	INTEGRATIONS = { Preview = true },
	config = { preview_in_singleplayer = false, integrations = { Preview = true } },
	LOBBY = { config = {} },
	UI = {},
}
G = { FUNCS = {}, UIT = { ROOT = 1, R = 2, C = 3, T = 4, B = 5 } }
Game = { start_up = function() end }
local ok_pm = pcall(dofile, "lib/practice_mode.lua")
dofile("lib/session.lua")
dofile("compatibility/Preview/InitPreview.lua")

local failures = 0
local function check(name, got, want)
	if got ~= want then
		failures = failures + 1
		print(("FAIL %s: got %s, want %s"):format(name, tostring(got), tostring(want)))
	else
		print("ok   " .. name)
	end
end
local function in_play() return FN.PRE.in_play() and true or false end
assert(PVP.SP, "practice_mode.lua did not define PVP.SP (" .. tostring(ok_pm) .. ")")

-- Plain singleplayer
check("singleplayer, toggle off: no preview", in_play(), false)
PVP.config.preview_in_singleplayer = true
check("singleplayer, toggle on: preview", in_play(), true)
PVP.INTEGRATIONS.Preview = false
check("singleplayer, toggle on, integration off: no preview", in_play(), false)
PVP.INTEGRATIONS.Preview = true

-- Speedrun (SPDRN) lobby: another mod's lobby is current and engaged; PvP state untouched
lobby, busy = { mod_id = "SPDRN" }, "SPDRN"
check("SPDRN lobby, toggle on: no preview", in_play(), false)
PVP.config.preview_in_singleplayer = false
check("SPDRN lobby, toggle off: no preview", in_play(), false)
-- SPDRN queue search (no lobby yet, mod busy)
PVP.config.preview_in_singleplayer = true
lobby, busy = nil, "SPDRN"
check("SPDRN queueing, toggle on: no preview", in_play(), false)

-- PvP sessions still work with the toggle either way
lobby, busy = { mod_id = "MultiplayerPvP" }, "MultiplayerPvP"
PVP.CURRENT_LOBBY = lobby
for _, t in ipairs({ true, false }) do
	PVP.config.preview_in_singleplayer = t
	check("PvP lobby, toggle " .. tostring(t) .. ": preview", in_play(), true)
end
PVP.CURRENT_LOBBY = nil
lobby, busy = nil, nil
PVP.config.preview_in_singleplayer = false
PVP.SP.practice = true
check("PvP practice, toggle off: preview", in_play(), true)
PVP.SP.practice = false
check("after practice, toggle off: no preview", in_play(), false)

-- Config tab: the toggle is wired to the setting the gate reads
local toggles = {}
function create_toggle(t) toggles[t.id] = t; return { n = 0 } end
function create_option_cycle() return { n = 0 } end
function localize(k) return k end
PVP.nemesis_layout_index = function() return 1 end
G.C = setmetatable({}, { __index = function() return setmetatable({}, { __index = function() return {} end }) end })
SMODS = { save_mod_config = function() end }
dofile("ui/smods_menu/config_tab.lua")
PVP.UI.create_config_tab()
local tg = toggles.preview_singleplayer_toggle
check("config tab has the toggle", tg ~= nil, true)
check("toggle reads PVP.config", tg and tg.ref_table == PVP.config, true)
check("toggle writes preview_in_singleplayer", tg and tg.ref_value, "preview_in_singleplayer")
-- What create_toggle does on click: ref_table[ref_value] = not ref_table[ref_value]
PVP.config.preview_in_singleplayer = false
check("before click: off", in_play(), false)
tg.ref_table[tg.ref_value] = not tg.ref_table[tg.ref_value]
check("after click: on", in_play(), true)
tg.ref_table[tg.ref_value] = not tg.ref_table[tg.ref_value]
check("after second click: off", in_play(), false)

-- Default ships off
local cfg = dofile("config.lua")
check("config.lua default is false", cfg.preview_in_singleplayer, false)

if failures > 0 then os.exit(1) end
