-- Run from the repo root: luajit tests/unit/find_game_counts_test.lua
-- Stub the poller and count inline UI rebuilds on the real Find Game page.
local function noop() end
local function identity(value)
	return value
end
local poll, updates

local function collect_text(node, out)
	if node.config and node.config.text then out[#out + 1] = node.config.text end
	for _, child in ipairs(node.nodes or {}) do
		collect_text(child, out)
	end
end

G = { FUNCS = {}, UIT = {}, C = { UI = {} } }
HEX, localize, mix_colours, UIBox_button = identity, identity, identity, noop
PVP = {
	MODE_CHIP_ROW = {},
	MODE_COLOUR = {},
	LobbyAccess = { RANKED_PREFIX = "ranked:" },
	RulesetKey = {
		VANILLA = "ruleset_mp_vanilla",
		BALANCED = "ruleset_mp_balanced",
		EXPANDED = "ruleset_mp_expanded",
		MAJORLEAGUE = "ruleset_mp_majorleague",
		SMALLWORLD = "ruleset_mp_smallworld",
	},
	ruleset_display_name = identity,
	ruleset_chip_sprite = noop,
	mode_chip_sprite = noop,
}
MPAPI = {
	QueueKind = {},
	can_queue = function()
		return true
	end,
	ui_element = function(build)
		return {
			node = build(),
			update = function()
				updates[#updates + 1] = build()
			end,
		}
	end,
	matchmaking = {
		get_rating = noop,
		create_queue_counts_poller = function(_, _, callback)
			poll = callback
			return { start = noop, stop = noop }
		end,
	},
}
dofile((os.getenv("MPAPI_DIR") or "../BalatroMultiplayerAPI/") .. "api/ui_pillar_row.lua")
dofile("pvp_api/queue.lua")
dofile("ui/main_menu/find_game.lua")

local function check(category, key)
	local page = PVP.build_find_game_ui(category)
	PVP.start_find_game_polling()
	local function reply(counts, expected, err)
		updates = {}
		poll(err, not err and { [key] = counts } or nil)
		if not expected then
			assert(#updates == 0, category .. ": unchanged counts triggered a rebuild")
			return
		end
		assert(#updates == 1, category .. ": expected one update, got " .. #updates)
		local text = {}
		collect_text(updates[1], text)
		assert(table.concat(text, " ") == expected)
	end
	reply({ queued = 1, inMatch = 2 }, "In Queue 1 In Game 2")
	-- A minute of unchanged replies at the five-second polling interval.
	for _ = 1, 12 do
		reply({ queued = 1, inMatch = 2 })
	end
	reply({ queued = 1, inMatch = 4 }, "In Queue 1 In Game 4")
	reply({ queued = 0, inMatch = 4 }, "In Queue 0 In Game 4")
	-- Reopening builds from the last counts. A failed first poll must clear them.
	PVP.stop_find_game_polling()
	page:dispose()
	page = PVP.build_find_game_ui(category)
	PVP.start_find_game_polling()
	reply(nil, "In Queue 0 In Game 0", "offline")
	reply({ queued = 0, inMatch = 0 })
	reply({ queued = 2, inMatch = 0 }, "In Queue 2 In Game 0")
	reply(nil, "In Queue 0 In Game 0")
	PVP.stop_find_game_polling()
	page:dispose()
end

-- Neither server key matches the pillar's UI id.
check("ranked", "ranked:pvp_ranked_smallworld")
check("casual", "pvp_smallworld")
