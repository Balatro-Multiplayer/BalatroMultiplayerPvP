-- Recorder for crash/rejoin pair runs (scripts/run_crash_pair.sh). Logs one
-- `BMP_PROBE` line whenever this client's visible state changes, plus a
-- heartbeat, and one per lobby/connection event, into the Lovely log and
-- <role>.probe.log in the run dir. Read-only: it never changes game state.
--
--   BMP_PROBE <who> w=<epoch seconds> key=value ...
--   BMP_PROBE <who> w=<epoch seconds> event=<name> arg=<value>
local Probe = {}

local who = (os.getenv("BMP_ROLE") or "?") .. (os.getenv("BMP_CRASH_PHASE") == "rejoin" and "+rejoin" or "")
Probe.who = who

-- Wall clock with sub-second precision, so lines from different processes
-- line up: os.time() at load, advanced by love's monotonic timer.
local base_epoch, base_timer = os.time(), love.timer.getTime()
local function wall()
	return string.format("%.2f", base_epoch + (love.timer.getTime() - base_timer))
end

local function clean(value)
	return (tostring(value):gsub("%s+", "_"))
end

-- Its own file in the run dir, not the game log: DebugPlus prints log lines on
-- screen, and at this rate they cover the game (and every screenshot). Line
-- buffered, so a killed game loses nothing it had written.
local out
local dir = os.getenv("BMP_PAIR_DIR")
if dir then
	out = io.open(dir .. "/" .. who .. ".probe.log", "a")
	if out then out:setvbuf("line") end
end

local function emit(body)
	local line = "BMP_PROBE " .. who .. " w=" .. wall() .. " " .. body
	if out then
		out:write(line, "\n")
	else
		sendInfoMessage(line, "MPAPI")
	end
end

local function name_of(map, value)
	if value == nil or not map then return "-" end
	for name, v in pairs(map) do
		if v == value then return name end
	end
	return tostring(value)
end

local function safe(fn, fallback)
	local ok, value = pcall(fn)
	if ok and value ~= nil then return value end
	return fallback
end

-- The account panel (the main-menu box listing PvP / Speedrun) is a UIBox the
-- API keeps alive across screens. Drawn over a run, it hides the score.
function Probe.account_panel_live()
	local box = MPAPI.account_button and MPAPI.account_button:get_uibox()
	if not box then return false end
	for _, b in ipairs(G.I.UIBOX or {}) do
		if b == box then return true end
	end
	return false
end

-- The button callbacks inside an overlay say which overlay it is
-- (e.g. mpapi_reconnect_prompt_reconnect).
local function buttons_in(box, limit)
	local found, seen = {}, {}
	local function walk(node)
		if #found >= limit or not node then return end
		local button = node.config and node.config.button
		if button and not seen[button] then
			seen[button] = true
			found[#found + 1] = button
		end
		for _, child in ipairs(node.children or {}) do
			walk(child)
		end
	end
	walk(box and box.UIRoot)
	return found
end

function Probe.overlay_buttons()
	if not G.OVERLAY_MENU or G.OVERLAY_MENU == true then return {} end
	return buttons_in(G.OVERLAY_MENU, 4)
end

local function lobby_desc(lobby)
	if not lobby then return "none" end
	if lobby._local_mode then return "local" end
	return clean(lobby.code or "?")
end

local function players_desc(lobby)
	if not lobby then return "-" end
	local parts = {}
	for _, p in ipairs(safe(function() return lobby:get_players() end, {})) do
		local id = tostring(p.id or p.player_id or "?"):sub(1, 6)
		parts[#parts + 1] = id .. (p.is_away and ":away" or "") .. (p.catching_up and ":catch" or "")
	end
	table.sort(parts)
	return #parts > 0 and table.concat(parts, ",") or "-"
end

-- Everything worth seeing change. uiboxes is left out of the change test (it
-- moves every animation) and only rides along.
local function sample()
	local lobby = MPAPI.get_current_lobby and MPAPI.get_current_lobby()
	local game, pvp = G.GAME, PVP and PVP.GAME
	local overlay = Probe.overlay_buttons()
	return {
		stage = name_of(G.STAGES, G.STAGE),
		state = name_of(G.STATES, G.STATE),
		ante = safe(function() return game.round_resets.ante end, "-"),
		deck = safe(function() return game.blind_on_deck end, "-"),
		hands = safe(function() return game.current_round.hands_left end, "-"),
		chips = safe(function() return game.chips end, "-"),
		lives = safe(function() return pvp.lives end, "-"),
		elives = safe(function() return pvp.enemy.lives end, "-"),
		escore = clean(safe(function() return pvp.enemy.score_text end, "-")),
		ready = safe(function() return pvp.ready_blind and 1 or 0 end, "-"),
		-- The Ante timer: this side's copy, and who is running it (me = I pressed it,
		-- them = the opponent pressed it, so it is ticking toward my life).
		timer = safe(function() return string.format("%.0f", pvp.timer) end, "-"),
		timing = safe(function()
			return (pvp.timer_started and "me" or "") .. (pvp.nemesis_timer_started and "them" or "")
		end, ""),
		lobby = lobby_desc(lobby),
		catching = safe(function() return lobby._catching_up and 1 or 0 end, "-"),
		players = players_desc(lobby),
		conn = name_of(MPAPI.ConnectionState, MPAPI.connection_state and MPAPI.connection_state.state),
		page = clean(safe(function() return MPAPI.pages.current_key() end, "-")),
		focused = clean(safe(function() return MPAPI.get_focused_mod() end, "-")),
		panel = Probe.account_panel_live() and 1 or 0,
		hud = G.HUD and 1 or 0,
		overlay = #overlay > 0 and table.concat(overlay, ",") or "-",
	}
end

local ORDER = {
	"stage", "state", "ante", "deck", "hands", "chips", "lives", "elives", "escore", "ready", "timer", "timing",
	"lobby", "catching", "players", "conn", "page", "focused", "panel", "hud", "overlay",
}

local function encode(s)
	local parts = {}
	for i, key in ipairs(ORDER) do
		parts[i] = key .. "=" .. clean(s[key])
	end
	return table.concat(parts, " ")
end

function Probe.event(name, arg)
	emit("event=" .. clean(name) .. " arg=" .. clean(arg == nil and "-" or arg))
end

-- Lobby events, attached to each lobby the first time it becomes current.
local LOBBY_EVENTS = {
	"CONNECTED", "DISCONNECTED", "ERROR", "PLAYER_DISCONNECTED", "PLAYER_RECONNECTED",
	"PLAYER_CATCHING_UP", "PLAYER_LEFT", "HOST_CHANGED", "GAME_ENDED", "LOBBY_CLOSED",
}
local hooked = setmetatable({}, { __mode = "k" })
local function hook_lobby(lobby)
	if not lobby or hooked[lobby] or not lobby.on then return end
	hooked[lobby] = true
	local tag = lobby_desc(lobby)
	for _, key in ipairs(LOBBY_EVENTS) do
		local event = MPAPI.LobbyEvent[key]
		if event then
			pcall(function()
				lobby:on(event, function(arg)
					Probe.event("lobby_" .. key:lower(), tag .. ":" .. tostring(arg))
				end)
			end)
		end
	end
end

local last, last_emit, installed = nil, 0, false
function Probe.install()
	if installed then return end
	installed = true
	if MPAPI.on_connection_state_change then
		MPAPI.on_connection_state_change(function(new_state, context)
			local extra = context and context.reconnected_lobby and "reconnected_lobby" or "-"
			Probe.event("conn_" .. name_of(MPAPI.ConnectionState, new_state), extra)
		end)
	end
	-- The lobby socket's own drop / rejoin / loss lines (networking/nakama_lobby.lua
	-- logs them; nothing else announces them). Watched, then passed on unchanged.
	if MPAPI.match_log then
		local match_log_ref = MPAPI.match_log
		MPAPI.match_log = function(level, msg, ...)
			local text = tostring(msg)
			if text:find("%[nakama_lobby%] socket dropped") then
				Probe.socket_up = false
				Probe.event("socket_dropped", "-")
			elseif text:find("%[nakama_lobby%] rejoined") then
				Probe.socket_up = true
				Probe.rejoined_count = (Probe.rejoined_count or 0) + 1
				Probe.event("socket_rejoined", "-")
			end
			return match_log_ref(level, msg, ...)
		end
	end
	local sw = MPAPI.sendWarnMessage
	if sw then
		MPAPI.sendWarnMessage = function(msg, ...)
			if tostring(msg):find("%[nakama_lobby%] lost lobby") then Probe.event("lobby_lost", msg) end
			return sw(msg, ...)
		end
	end
	-- A Run save that cannot be packed: log where in the save each function sits
	-- (the packer only names the bad value, not its path).
	local codec = MPAPI.run_save and MPAPI.run_save.codec
	if codec and codec.pack then
		local pack_ref = codec.pack
		codec.pack = function(value)
			local ok, result = pcall(pack_ref, value)
			if ok then return result end
			local found, seen = 0, {}
			local function walk(node, path)
				if found >= 20 then return end
				if type(node) == "function" then
					found = found + 1
					local info = debug.getinfo(node, "S")
					Probe.event("save_function", path .. "@" .. tostring(info and info.short_src) .. ":" .. tostring(info and info.linedefined))
				elseif type(node) == "table" and not seen[node] then
					seen[node] = true
					for k, v in pairs(node) do
						walk(v, path .. "." .. tostring(k))
					end
				end
			end
			walk(value, "envelope")
			error(result, 0)
		end
	end
	local update_ref = Game.update
	function Game:update(dt)
		update_ref(self, dt)
		local ok, s = pcall(sample)
		if not ok then return end
		pcall(hook_lobby, MPAPI.get_current_lobby and MPAPI.get_current_lobby())
		local line = encode(s)
		local now = love.timer.getTime()
		if line ~= last or now - last_emit >= 5 then
			last, last_emit = line, now
			emit(line .. " uiboxes=" .. #(G.I.UIBOX or {}))
		end
	end
	Probe.event("probe_installed", who)
end

-- A marker the report puts on the timeline (crash, prompt shown, live, ...).
function Probe.mark(name)
	Probe.event("mark", name)
end

return Probe
