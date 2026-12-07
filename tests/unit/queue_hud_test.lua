-- Run from the repo root: luajit tests/unit/queue_hud_test.lua (or lua5.4)
-- Queue formatting, card motion, and lifecycle checks against engine stubs.
local unpack = table.unpack or unpack
local function noop() end
love = { timer = {
	getTime = function()
		return 0
	end,
} }
Game = { update = noop, start_run = noop }
G = {
	C = {
		BLACK = { 0.2, 0.2, 0.2, 1 },
		BLUE = { 0, 0, 1, 1 },
		RED = { 1, 0, 0, 1 },
		PURPLE = { 0.5, 0, 0.5, 1 },
		SECONDARY_SET = { Spectral = { 0, 0.5, 1, 1 } },
	},
}
darken = function(c)
	return c
end
PVP = { config = {} }
SMODS = { Sound = {
	get_current_music = function()
		return "other_mod_music"
	end,
} }
MPAPI = {
	register_card_info_provider = noop,
	ui_element = function()
		return { update = noop }
	end,
	matchmaking = {
		RANKED_SPREAD_INITIAL = 150,
		RANKED_SPREAD_EXPAND_RATE = 50,
		RANKED_SPREAD_EXPAND_SECS = 30,
		RANKED_SPREAD_CAP = 600,
	},
}
localize = function(args)
	if type(args) == "table" then return args.key .. ":" .. table.concat(args.vars, ",") end
	return args
end
dofile("ui/game/card_info_provider.lua")
dofile("ui/queue/_widgets.lua")
dofile("ui/queue/backdrop.lua")
dofile("ui/queue/cards.lua")
dofile("ui/queue/hud.lua")
dofile("ui/queue/reveal.lua")
local Q = PVP.QUEUE_HUD
local Cards, Reveal = PVP.QUEUE_CARDS, PVP.QUEUE_REVEAL

local function eq(got, want, what)
	if got ~= want then error(what .. ": got " .. tostring(got) .. ", want " .. tostring(want), 2) end
end

eq(Q.format_elapsed(0), "0:00", "elapsed at start")
eq(Q.format_elapsed(65.9), "1:05", "elapsed rounds down")
eq(Q.format_elapsed(-3), "0:00", "elapsed never negative")

local step, total = Q.search_step(150)
eq(step, 1, "first step")
eq(total, 10, "step count from +-150 to +-600 by 50")
eq((Q.search_step(600)), 10, "last step at the cap")
assert(Q.swirl_for(150) < Q.swirl_for(400), "the swirl speeds up as the search widens")
eq(Q.swirl_for(600), Q.swirl_for(10000), "the swirl stops speeding up at the cap")
assert(Q.swirl_for(150) > 1, "the swirl runs faster than the menu's from the first step")

-- The reveal's palettes map like ease_background_colour's.
local Backdrop = PVP.QUEUE_BACKDROP
local p = Backdrop.palette_of({ new_colour = { 1, 1, 1, 1 }, contrast = 3 })
eq(p.L[1], 1.3, "light colour is the new colour x1.3")
eq(p.C[1], 0.9, "main colour is the new colour x0.9")
eq(p.D[1], 0.7, "dark colour is the new colour x0.7")
eq(p.contrast, 3, "contrast carried over")
p = Backdrop.palette_of({
	new_colour = { 1, 1, 1, 1 },
	special_colour = { 0.5, 0.5, 0.5, 1 },
	tertiary_colour = { 0.1, 0.1, 0.1, 1 },
})
eq(p.C[1], 0.5, "special colour taken as is")
eq(p.D[1], 0.1, "tertiary colour taken as is")
for key, preset in pairs(Backdrop.PRESETS) do
	assert(Backdrop.palette_of(preset).L, "preset " .. key .. " maps to a palette")
end
assert(Backdrop.PRESETS[Backdrop.REVEAL], "the reveal's backdrop is a preset")

-- The fan: a finished riffle leaves every card exactly where the next resting fan puts it, so
-- reordering the cards after it doesn't jump.
do
	local n, f, close = 5, 0.5, function(a, b)
		return math.abs(a - b) < 1e-9
	end
	for i = 1, n do
		local x, _, r = Cards.fan_pose(i, n, f, 0, 1, true)
		local j = i == n and 1 or i + 1 -- where the card sits after the reorder
		local rx, _, rr = Cards.fan_pose(j, n, f, 0, nil, true)
		assert(close(x, rx) and close(r, rr), "riffle lands card " .. i .. " on slot " .. j)
	end
	local _, y_top = Cards.fan_pose(n, n, f, 0, 0.5, true)
	local _, y_rest = Cards.fan_pose(n, n, f, 0, nil, true)
	assert(y_top < y_rest, "the riffling card lifts over the fan")
	local wide = Cards.fan_pose(1, n, 1, 0, nil, true)
	local tight = Cards.fan_pose(1, n, 0, 0, nil, true)
	assert(wide < tight, "the fan opens up as the search widens")
end

-- The corner card rests near a corner, partly past both edges, tilted in toward the middle.
for _ = 1, 200 do
	local cx, cy, r, sx, sy = Cards.keeper_spot(20, 11, 2, 2.6)
	assert(cx > 0 and cx < 20 and cy > 0 and cy < 11, "the corner card's centre stays on screen")
	assert(sx < 0 and cx - 1 < 0 or sx > 0 and cx + 1 > 20, "the corner card hangs past the side edge")
	assert(sy < 0 and cy - 1.3 < 0 or sy > 0 and cy + 1.3 > 11, "the corner card hangs past the top or bottom edge")
	assert(math.abs(r) > 0.25 and math.abs(r) < 0.8, "the corner card is tilted, not flat or sideways")
end

local placed = { rating = 1432, isPlacement = false, gamesPlayed = 9, rank = 42 }
local placing = { rating = 640, isPlacement = true, gamesPlayed = 2, placementGames = 5 }
eq(Q.range_text(nil, 150), "...", "range before the rating is read")
eq(Q.range_text(placed, 200), "1232-1632", "range around a placed rating")
eq(Q.range_text(placing, 250), "k_pvp_queue_widening:3,10", "a placing player's range hides the rating")
eq(Q.range_text(placed, 200, 1500), "1300-1700", "the range centres on the ticket's rating")
eq(Q.range_text(placing, 250, 640), "k_pvp_queue_widening:3,10", "even with the ticket's rating known")

-- The instant queue range line. These MPAPI functions are copied from MPAPI 1.0.8
-- (api/matchmaking/api.lua) so the HUD is checked against the real windows.
local M = MPAPI.matchmaking
function M.ranked_spread(wait)
	local steps = math.floor(math.max(0, wait or 0) / M.RANKED_SPREAD_EXPAND_SECS)
	return math.min(M.RANKED_SPREAD_INITIAL + steps * M.RANKED_SPREAD_EXPAND_RATE, M.RANKED_SPREAD_CAP)
end
function M.secs_to_span(gap)
	local reach = math.min(math.max(gap or 0, 0), M.RANKED_SPREAD_CAP)
	local steps = math.max(0, math.ceil((reach - M.RANKED_SPREAD_INITIAL) / M.RANKED_SPREAD_EXPAND_RATE))
	return steps * M.RANKED_SPREAD_EXPAND_SECS
end
function M.instant_side(rating, ranges)
	if type(ranges) ~= "table" or type(rating) ~= "number" then return nil end
	if type(ranges.floor) == "number" and rating >= ranges.floor then
		return "upper", ranges.floor, rating - ranges.floor, ranges.floorMultiplier
	end
	if type(ranges.ceiling) == "number" and rating <= ranges.ceiling then
		return "lower", ranges.ceiling, ranges.ceiling - rating, ranges.ceilingMultiplier
	end
end
function M.instant_open_at(rating, ranges)
	local side, _, gap, multiplier = M.instant_side(rating, ranges)
	if not side then return nil end
	return M.secs_to_span(gap) * math.max(0.1, multiplier or 1)
end
M.INSTANT_EXTRA_CAP = M.RANKED_SPREAD_CAP - M.RANKED_SPREAD_INITIAL
function M.ranked_window(rating, wait_secs, ranges)
	local wait = math.max(0, wait_secs or 0)
	local spread = M.ranked_spread(wait)
	local lo, hi = rating - spread, rating + spread
	local side, edge = M.instant_side(rating, ranges)
	if not side then return lo, hi end
	local open_at = M.instant_open_at(rating, ranges)
	local extra = 0
	if wait >= open_at then
		local steps = math.floor((wait - open_at) / M.RANKED_SPREAD_EXPAND_SECS)
		extra = math.min(steps * M.RANKED_SPREAD_EXPAND_RATE, M.INSTANT_EXTRA_CAP)
	end
	if side == "upper" then
		if wait < open_at then return edge, nil end
		return math.min(lo, edge - extra), nil
	end
	if wait < open_at then return nil, edge end
	return nil, math.max(hi, edge + extra)
end

local IQ = { floor = 1000, ceiling = 400, floorMultiplier = 1.5, ceilingMultiplier = 1.5 }
local function iq_text(rating, waited, ranges)
	return Q.range_text(placed, 150, rating, Q.instant_window(rating, ranges or IQ, waited))
end
eq(iq_text(1620, 0), "k_pvp_queue_instant_min:1000", "upper range: the floor, at or above")
eq(iq_text(1620, 404), "k_pvp_queue_instant_min:1000", "upper range: still the floor before the range opens (405s at x1.5)")
eq(iq_text(1620, 449), "k_pvp_queue_instant_min:1000", "upper range: opened, but the first step past the floor is the next swap")
eq(iq_text(1620, 450), "k_pvp_queue_instant_min:950", "upper range: reaches under the floor by one step")
eq(iq_text(1620, 900), "k_pvp_queue_instant_min:550", "upper range: stops 450 under the floor")
eq(iq_text(1219, 89), "k_pvp_queue_instant_min:1000", "upper range, nearer: the floor before it opens (90s)")
eq(iq_text(1219, 90), "k_pvp_queue_instant_min:919", "upper range, nearer: the swap at the moment it opens")
eq(iq_text(1219, 119), "k_pvp_queue_instant_min:919", "upper range, nearer: no change between swaps")
eq(iq_text(1219, 120), "k_pvp_queue_instant_min:869", "upper range, nearer: the next step")
eq(iq_text(100, 134), "k_pvp_queue_instant_max:400", "lower range: the ceiling, at or below")
eq(iq_text(100, 135), "k_pvp_queue_instant_max:450", "lower range: reaches over the ceiling when it opens")
eq(iq_text(1620, 0, { floor = 1000, floorMultiplier = 1 }), "k_pvp_queue_instant_min:1000", "a range with only a floor")
eq(iq_text(300, 0, { floor = 1000, floorMultiplier = 1 }), "150-450", "a player outside the only range keeps the plain window")
eq(iq_text(800, 0), "650-950", "a player between the ranges keeps the plain window")
eq(Q.range_text(placed, 150, 1620, { side = "upper", lo = -150 }), "k_pvp_queue_instant_min:0", "a lowered floor never shows below zero")
eq(Q.instant_window(1620, nil, 0), nil, "no window in a queue without ranges")
eq(Q.instant_window(nil, IQ, 0), nil, "no window before the ticket's rating is known")
eq(Q.range_text(placing, 250, 640, { side = "upper", lo = 1000 }), "k_pvp_queue_widening:3,10", "a placing player's range still hides the rating")
local ranked_window = M.ranked_window
M.ranked_window = nil
eq(Q.instant_window(1620, IQ, 0), nil, "an MPAPI without the instant queue gets the plain window")
eq(Q.range_text(placed, 200, 1620, Q.instant_window(1620, IQ, 0)), "1420-1820", "and its plain range text")
M.ranked_window = ranked_window

local elo, rank = Reveal.card_lines(placed)
eq(elo, "Elo 1432", "placed card Elo")
eq(rank, "#42", "placed card rank")
elo, rank = Reveal.card_lines(placing)
eq(elo, "k_pvp_placement_progress:2/5", "placing card progress")
eq(rank, "k_pvp_rank_after_placements", "placing card rank line")
eq((Reveal.card_lines(nil)), "...", "card before the rating is read")
eq((Reveal.card_lines({ unknown = true })), "", "card whose rating could not be read")

print("queue_hud_test: ok")

-- Smoke: drive queue -> widen -> match -> lobby -> run against stub engine objects, running every
-- delayed event at once, to catch nil indexing in the HUD and reveal paths.
do
	local clock = 0
	love.timer.getTime = function()
		return clock
	end
	love.window = { requestAttention = noop }
	local boxes = {}
	local owned = {}
	local function track(object)
		owned[#owned + 1] = object
		return object
	end
	remove_all = function(children)
		for _, child in pairs(children) do
			child:remove()
		end
	end
	local function element(definition)
		local node = { config = definition.config or {}, juice_up = noop, children = {} }
		for _, child in ipairs(definition.nodes or {}) do
			node.children[#node.children + 1] = element(child)
		end
		function node:remove()
			if self.config.object then
				self.config.object:remove()
				self.config.object = nil
			end
			remove_all(self.children)
		end
		return node
	end
	local function find(node, id)
		if node.config.id == id then return node end
		for _, child in ipairs(node.children) do
			local found = find(child, id)
			if found then return found end
		end
	end
	rebuilds = 0
	UIBox = function(args)
		local b = {
			alignment = { offset = args.config.offset },
			UIRoot = element(args.definition),
			states = { collide = {} },
			removed = false,
		}
		function b:align_to_major() end
		function b:remove()
			self.removed = true
			self.UIRoot:remove()
		end
		function b:get_UIE_by_ID(id)
			return find(self.UIRoot, id)
		end
		function b:set_parent_child(definition, parent)
			rebuilds = rebuilds + 1
			parent.children[#parent.children + 1] = element(definition)
		end
		function b:recalculate() end
		boxes[#boxes + 1] = b
		return b
	end
	DynaText = function()
		return { pulse = noop, remove = noop }
	end
	local function moveable(w, h)
		return track({
			T = { x = 0, y = 0, w = w or 1, h = h or 1, r = 0, scale = 1 },
			VT = { x = 0, y = 0, w = w or 1, h = h or 1, r = 0, scale = 1 },
			states = { drag = {}, hover = {} },
			juice_up = noop,
			remove = function(self)
				self.removed = true
				self.removals = (self.removals or 0) + 1
			end,
		})
	end
	CardArea = function(_, _, w, h)
		local a = moveable(w, h)
		a.cards = {}
		local remove = a.remove
		function a:remove()
			remove(self)
			remove_all(self.cards)
			self.cards = {}
		end
		-- Like CardArea:emplace, turns a face-down card up unless told to stay flipped.
		function a:emplace(card, _, stay_flipped)
			if card.facing == "back" and not stay_flipped then card:flip() end
			self.cards[#self.cards + 1] = card
		end
		function a:remove_card(card)
			for i, c in ipairs(self.cards) do
				if c == card then return table.remove(self.cards, i) end
			end
		end
		return a
	end
	flips = 0
	avatars = {}
	Card = function(_, _, w, h, _, center, params)
		local c = moveable(w, h)
		c.center = center
		if params and params.bypass_lock then avatars[#avatars + 1] = center.key end
		function c:flip()
			flips = flips + 1
			self.facing = self.facing == "back" and "front" or "back"
		end
		return c
	end
	nopes = 0
	attention_text = function()
		nopes = nopes + 1
	end
	Particles = function()
		return { remove = noop }
	end
	UIBox_button = function()
		return {}
	end
	Event = function(e)
		return e
	end
	mix_colours = function(a)
		return a
	end
	local sounds = {}
	play_sound = function(key)
		sounds[#sounds + 1] = key
	end
	sendWarnMessage = function(msg)
		error(msg)
	end
	G = {
		UIT = { ROOT = 0, R = 1, C = 2, T = 3, O = 4 },
		C = setmetatable({ UI = setmetatable({}, {
			__index = function()
				return {}
			end,
		}) }, {
			__index = function()
				return {}
			end,
		}),
		ROOM = { jiggle = 0, T = { w = 20, h = 11 } },
		ROOM_ATTACH = {},
		I = { UIBOX = {}, CARDAREA = {} },
		TIMERS = { REAL_SHADER = 12 },
		CARD_W = 2,
		CARD_H = 2.7,
		P_CARDS = { S_A = {} },
		P_CENTERS = {
			c_base = {},
			b_red = { pos = {} },
			j_joker = { key = "j_joker" },
			j_blueprint = { key = "j_blueprint" },
			j_turtle_bean = { key = "j_turtle_bean" },
			c_wheel_of_fortune = { key = "c_wheel_of_fortune", discovered = true },
		},
		P_CENTER_POOLS = {
			Joker = {
				{ key = "j_joker", discovered = true },
				{ key = "j_blueprint", discovered = true },
				{ key = "j_secret", discovered = false },
			},
		},
		SETTINGS = {},
		E_MANAGER = {
			add_event = function(_, e)
				if e.trigger == "after" then e.func() end
			end,
		},
	}
	PVP.LobbyAccess = { RANKED = "ranked", CASUAL = "casual" }
	PVP.ruleset_display_name = function()
		return "Balanced"
	end
	PVP.ranked_ticket = function(key)
		return "ranked:pvp_ranked_" .. key
	end
	PVP.PVP_GAMEMODES = {}
	PVP.id = "MultiplayerPvP"
	MPAPI.connection_state = { preferred_joker = "j_blueprint" }
	MPAPI.matchmaking.ranked_spread = function(t)
		return math.min(150 + math.floor(t / 30) * 50, 600)
	end
	MPAPI.matchmaking.get_rating = function(_, _, _, player_id, cb)
		cb(nil, { rating = player_id == "opp" and 1500 or 1432, isPlacement = false, rank = 7 })
	end
	MPAPI.matchmaking.get_queue_counts = function(_, cb)
		cb(nil, { ["ranked:pvp_ranked_balanced"] = { queued = 6 } })
	end

	local function shader()
		return G.SPLASH_BACK.draw_steps[1].shader
	end
	G.SPLASH_BACK = { draw_steps = { { shader = "splash" } } }
	function G.SPLASH_BACK:define_draw_steps(steps)
		self.draw_steps = steps
	end
	local menu_box = { states = { visible = true } }
	local menu_area = { states = { visible = true }, cards = { { states = { visible = true } } } }
	G.I.UIBOX[1], G.I.CARDAREA[1] = menu_box, menu_area

	-- The window follows the handle, which widens only once the server takes the wider ticket.
	local handle = { _queued_at = 0, _nakama_rating = 1432 }
	Q.start({ kind = "ranked", key = "balanced" }, handle)
	eq(Q.active, true, "queue HUD starts")
	eq(Q.spread, 150, "the initial window before the first ticket is in")
	Game.update({}, 0)
	eq(Q.in_queue, 6, "queue count read on the first frame")
	eq(shader(), "splash", "the menu keeps its swirl while searching")
	local rate_at_start = Backdrop.target_rate
	assert(rate_at_start > 1, "the swirl runs faster once searching")
	handle._nakama_spread = 150
	clock = 95
	Game.update({}, 0)
	eq(Q.spread, 150, "the window waits for the server to take the wider ticket")
	handle._nakama_spread = 300
	Game.update({}, 0)
	eq(Q.spread, 300, "range widened with the ticket")
	assert(Backdrop.target_rate > rate_at_start, "the swirl sped up with the range")
	Backdrop.update(1)
	assert(Backdrop.clock > 12 + 1, "the swirl's clock runs faster than real time")
	eq(#Q.fan.area.cards, 5, "the fan has its card backs")
	for i, c in ipairs(Q.fan.area.cards) do
		eq(c.facing, "back", "fan card " .. i .. " is face down")
	end
	local top = Q.fan.area.cards[5]
	clock = 95 + 1.2
	Game.update({}, 0) -- a riffle starts
	clock = 95 + 1.2 + 0.5
	Game.update({}, 0) -- and finishes
	eq(Q.fan.area.cards[1], top, "the riffled top card went to the bottom")

	Cards.EGGS.keeper_nope, Cards.EGGS.keeper_joker = 0, 0
	local fan_cards = { unpack(Q.fan.area.cards) }
	Q.match_found()
	eq(Q.active, false, "HUD stops on a match")
	local kept = 0
	for i, c in ipairs(fan_cards) do
		if not c.removed then kept = kept + 1 end
		if i < 5 then assert(c.removed, "flier " .. i .. " is removed once off-screen") end
	end
	eq(kept, 1, "one card stays behind")
	assert(fan_cards[5].T.scale > 1, "the corner card grows as it lands")
	eq(fan_cards[5].facing, "back", "the corner card lands face down")
	assert(Reveal.view and Reveal.view.left and Reveal.view.right and Reveal.view.vs, "reveal dealt both cards and VS")
	eq(shader(), "background", "the reveal plays over the backdrop preset")
	eq(menu_box.states.visible, false, "the menu's UI is hidden during the reveal")
	eq(menu_area.cards[1].states.visible, false, "the menu's cards are hidden during the reveal")
	G.I.UIBOX[2] = { states = { visible = true } }
	Game.update({}, 0)
	eq(G.I.UIBOX[2].states.visible, false, "UI opened mid-reveal is hidden too")
	G.I.UIBOX[2] = nil
	local players = { { id = "me", displayName = "Me" } }
	local lobby = {
		player_id = "me",
		get_players = function()
			return players
		end,
	}
	Q.lobby_ready(lobby)
	Game.update({}, 0)
	eq(avatars[#avatars], "j_blueprint", "our card shows our chosen avatar")
	players[2] = { id = "opp", displayName = "Rival", preferredJoker = "j_turtle_bean" }
	local rebuilds_before = rebuilds
	Game.update({}, 0)
	eq(Reveal.ratings.opp.rating, 1500, "opponent rating read once they joined")
	assert(rebuilds > rebuilds_before, "the player cards were rebuilt when the opponent joined")
	eq(avatars[#avatars], "j_turtle_bean", "the opponent's card shows their avatar")
	eq(Reveal.view.footer_text, "k_pvp_starting_in:4", "the footer counts down from the opponent's arrival")
	eq(Reveal.view.vs_text, "VS", "the VS stands until the last three seconds")
	local function beats()
		local n = 0
		for _, key in ipairs(sounds) do
			if key == "multhit1" then n = n + 1 end
		end
		return n
	end
	local beats_before = beats()
	clock = clock + 1.5
	Game.update({}, 0)
	eq(Reveal.view.vs_text, "3", "then each second lands on it")
	eq(beats(), beats_before + 1, "with a beat")
	Game.update({}, 0)
	eq(beats(), beats_before + 1, "one beat a second, not one a frame")
	clock = clock + 2
	Game.update({}, 0)
	eq(Reveal.view.footer_text, "k_pvp_starting_in:1", "the countdown reaches 1")
	eq(Reveal.view.vs_text, "1", "on the VS too")
	clock = clock + 2
	Game.update({}, 0)
	eq(Reveal.view.footer_text, "k_pvp_starting_in:1", "and holds there until the game starts")
	eq(beats(), beats_before + 2, "without beating again while it holds")

	Game.start_run({}, {})
	eq(Reveal.view, nil, "the run starting ends the reveal")
	eq(SMODS.Sound:get_current_music(), "other_mod_music", "run start restores music selection")
	eq(menu_box.states.visible, true, "the menu's UI comes back with the reveal's end")
	eq(menu_area.cards[1].states.visible, true, "and its cards")
	eq(shader(), "splash", "the menu's swirl is back")
	eq(Backdrop.target_rate, 1, "at its normal speed")
	-- Eggs, forced. The Wheel of Fortune: lands, turns over, says Nope!, turns back.
	local function queue_and_match()
		Q.start({ kind = "ranked", key = "balanced" })
		clock = clock + 1
		Game.update({}, 0)
		Q.match_found()
		return Reveal.view.scatter.area.cards[#Reveal.view.scatter.area.cards]
	end
	Cards.EGGS.keeper_nope = 1
	flips, nopes = 0, 0
	local keeper = queue_and_match()
	eq(keeper.center.key, "c_wheel_of_fortune", "nope egg: the corner card is The Wheel of Fortune")
	eq(nopes, 1, "nope egg: it says Nope!")
	eq(flips, 2, "nope egg: it turns over, then back")
	Game.start_run({}, {})

	-- A discovered Joker, never an undiscovered one.
	Cards.EGGS.keeper_nope, Cards.EGGS.keeper_joker = 0, 1
	for _ = 1, 20 do
		flips = 0
		keeper = queue_and_match()
		assert(keeper.center.key == "j_joker" or keeper.center.key == "j_blueprint", "joker egg: a discovered Joker")
		eq(flips, 1, "joker egg: it turns over")
		Game.start_run({}, {})
	end
	Cards.EGGS.keeper_joker = 0

	-- Jimbo in the shuffle: the riffling card flips up mid-arc and back down as it lands.
	Cards.EGGS.jimbo_peek = 1
	Q.start({ kind = "ranked", key = "balanced" })
	flips = 0
	local t0 = clock
	clock = t0 + 1.2
	Game.update({}, 0) -- the riffle starts
	clock = t0 + 1.2 + 0.4
	Game.update({}, 0) -- past a quarter of its (slowed) arc
	eq(flips, 1, "jimbo egg: the card flips up mid-arc")
	clock = t0 + 1.2 + 1.1
	Game.update({}, 0) -- it lands
	eq(flips, 2, "jimbo egg: and back down as it lands")
	Q.stop()
	-- Deferred teardown must remove the old HUD without removing transferred cards,
	-- then cancel reveal events before they can act on the removed scene.
	local events = {}
	G.E_MANAGER.add_event = function(_, event)
		events[#events + 1] = event
	end
	Cards.EGGS.jimbo_peek = 0
	Q.start({ kind = "ranked", key = "balanced" })
	local old_area = Q.fan.area
	local transferred = { unpack(old_area.cards) }
	Q.match_found()
	local scene = Reveal.view.scatter
	eq(#old_area.cards, 0, "fan relinquishes cards before HUD removal")
	eq(#scene.area.cards, 5, "scatter owns transferred cards")
	Q.dismiss_reveal()
	eq(SMODS.Sound:get_current_music(), "other_mod_music", "dismissal restores music selection")
	local sounds_after_dismiss = #sounds
	local box_count = #boxes
	for _, event in ipairs(events) do
		if event.trigger == "after" then event.func() end
	end
	eq(#sounds, sounds_after_dismiss, "dismissed reveal cannot play delayed opening release")
	eq(#boxes, box_count, "dismissed reveal cannot create delayed player panels")
	eq(old_area.removals, 1, "old HUD recursively removes its area once")
	eq(scene.area.removals, 1, "reveal recursively removes its scatter area once")
	for _, card in ipairs(transferred) do
		eq(card.removals, 1, "transferred card has exactly one cleanup owner")
	end
	for _, object in ipairs(owned) do
		eq(object.removals, 1, "all cards and areas are removed exactly once")
	end
	-- The game starting gives the menus back at once and lets the player cards slide off, then
	-- removes them. A run starting mid-outro removes them first.
	local function outro_setup()
		events = {}
		Q.start({ kind = "ranked", key = "balanced" })
		Q.match_found()
		for _, event in ipairs(events) do
			if event.trigger == "after" then event.func() end
		end
		events = {}
		local view = Reveal.view
		assert(view.left and view.right and view.title and view.vs, "the reveal is fully dealt")
		return view, view.left, view.right, view.title, view.vs
	end
	local view, left, right, title, vs = outro_setup()
	Game.update({}, 0)
	eq(menu_box.states.visible, false, "the reveal hides the menu until the game starts")
	Q.finish_reveal()
	eq(Reveal.view, nil, "the game starting ends the reveal")
	eq(menu_box.states.visible, true, "and shows the menu at once, for the Draft")
	eq(shader(), "splash", "over the menu's swirl")
	eq(SMODS.Sound:get_current_music(), "other_mod_music", "with the menu's music")
	eq(vs.removed, true, "the VS goes at once")
	eq(left.removed, false, "our card is still up, sliding off")
	eq(right.removed, false, "and the opponent's")
	assert(left.alignment.offset.x < -10 and right.alignment.offset.x > 10, "the cards slide apart, off screen")
	assert(title.alignment.offset.y < -4, "the title slides up, off screen")
	Game.update({}, 0)
	eq(menu_box.states.visible, true, "the outro doesn't hide the menu again")
	for _, event in ipairs(events) do
		if event.trigger == "after" then event.func() end
	end
	assert(left.removed and right.removed and title.removed, "the outro removes its boxes when it ends")
	eq(Reveal.leaving, nil, "and lets go of them")
	eq(view.scatter, nil, "the scatter went with it")

	view, left, right = outro_setup()
	Q.finish_reveal()
	Game.start_run({}, {})
	assert(left.removed and right.removed, "a run starting mid-outro removes the cards before the stage is deleted")
	eq(Reveal.leaving, nil, "nothing is left sliding")

	view, left = outro_setup()
	G.SETTINGS = { reduced_motion = true }
	Q.finish_reveal()
	eq(left.removed, true, "reduced motion ends the reveal at once")
	G.SETTINGS = nil
	for _, object in ipairs(owned) do
		eq(object.removals, 1, "the outro removes every card and area exactly once")
	end
	-- A casual lobby of up to sixteen has no one opponent: its reveal is a roster, with no VS.
	local function run_events()
		local pending = events
		events = {}
		for _, event in ipairs(pending) do
			if event.trigger == "after" then event.func() end
		end
	end
	MPAPI.GameModes = { pvp_royale = { max_players = { public = 16 } }, pvp_nemesis = { max_players = { public = 2 } } }
	Q.start({ kind = "casual", key = "pvp_nemesis" })
	Q.match_found()
	eq(Reveal.view.duel, true, "a two-player casual queue still gets the duel")
	Q.dismiss_reveal()
	run_events()
	Q.start({ kind = "casual", key = "pvp_royale" })
	Q.match_found()
	run_events()
	run_events()
	view = Reveal.view
	eq(view.duel, false, "a sixteen-player queue gets the roster")
	assert(view.roster and not view.left and not view.right and not view.vs, "one roster panel, no cards or VS")
	local roster = view.roster
	local function seated()
		local n = 0
		local function walk(node)
			if node.config.object and node.config.object.center then n = n + 1 end
			for _, child in ipairs(node.children) do
				walk(child)
			end
		end
		walk(roster.UIRoot)
		return n
	end
	eq(seated(), 1, "the roster starts with us")
	local seats = { { id = "me" }, { id = "a", displayName = "A" } }
	Q.lobby_ready({
		player_id = "me",
		get_players = function()
			return seats
		end,
	})
	Game.update({}, 0)
	eq(seated(), 2, "and seats each player who joins")
	eq(view.footer_text, "k_pvp_starting_in:4", "the countdown starts with the second player")
	clock = clock + 2
	Game.update({}, 0)
	eq(view.footer_text, "k_pvp_starting_in:2", "and runs")
	seats[3] = { id = "b", displayName = "B", preferredJoker = "j_turtle_bean" }
	Game.update({}, 0)
	eq(seated(), 3, "a third player is seated")
	eq(view.footer_text, "k_pvp_starting_in:4", "and restarts the countdown, as the host's hold restarts")
	table.remove(seats, 2)
	Game.update({}, 0)
	assert(Reveal.view == view, "one of several leaving doesn't end the reveal")
	eq(seated(), 2, "they leave the roster")
	clock = clock + 1
	Game.update({}, 0)
	eq(view.footer_text, "k_pvp_starting_in:3", "and the countdown carries on")
	Q.finish_reveal()
	assert(roster.alignment.offset.y > 5 and not roster.removed, "the roster slides off when the game starts")
	run_events()
	eq(roster.removed, true, "and is removed")
	eq(Reveal.roster_scale(2) > Reveal.roster_scale(8), true, "avatars shrink as the roster fills")
	eq(Reveal.roster_scale(8) > Reveal.roster_scale(16), true, "down to sixteen")

	-- A group queue searches from its own lobby, with no HUD: its match names the queue.
	Q.match_found({ kind = "casual", key = "pvp_royale" })
	eq(Reveal.view and Reveal.view.duel, false, "a group's match opens the roster for its mode")
	Q.dismiss_reveal()
	run_events()
	for _, object in ipairs(owned) do
		eq(object.removals, 1, "the roster removes every card and area exactly once")
	end
	-- Responses from a cancelled search must not overwrite a restart on the same board.
	G.E_MANAGER.add_event = function(_, event)
		if event.trigger == "after" then event.func() end
	end
	local ratings, counts = {}, {}
	MPAPI.matchmaking.get_rating = function(_, _, _, _, callback)
		ratings[#ratings + 1] = callback
	end
	MPAPI.matchmaking.get_queue_counts = function(_, callback)
		counts[#counts + 1] = callback
	end
	Q.start({ kind = "ranked", key = "balanced" })
	Game.update({}, 0)
	Q.stop()
	Q.start({ kind = "ranked", key = "balanced" })
	Game.update({}, 0)
	ratings[2](nil, { rating = 1600 })
	ratings[1](nil, { rating = 1200 })
	counts[2](nil, { [Q.count_key] = { queued = 9 } })
	counts[1](nil, { [Q.count_key] = { queued = 3 } })
	eq(Q.rating.rating, 1600, "old rating response ignored after restart")
	eq(Q.in_queue, 9, "old count response ignored after restart")
	Q.stop()
	ratings[2](nil, { rating = 1000 })
	eq(Q.rating.rating, 1600, "rating response ignored after stop")
	PVP.config.queue_match_sound = false
	local first_sound = #sounds + 1
	Q.match_found()
	for i = first_sound, #sounds do
		assert(not sounds[i]:match("^explosion_"), "match sound toggle suppresses pack opening")
	end
	eq(SMODS.Sound:get_current_music(), "music3", "music selection is independent of effect toggle")
	clock = clock + 16
	Game.update({}, 0)
	eq(SMODS.Sound:get_current_music(), "other_mod_music", "timeout restores music selection")

	-- Casual tickets have no window: the swirl quickens with the handle's wait.
	Q.start({ kind = "casual", key = "pvp_nemesis" }, { _queued_at = clock - 95 })
	eq(Q.spread, 300, "a casual search's pace follows the handle's wait")
	Q.stop()
	-- With no handle, the HUD keeps its own clock.
	Q.start({ kind = "casual", key = "pvp_nemesis" })
	eq(Q.spread, 150, "a search without a handle starts from its own clock")
	Q.stop()

	-- Every way the match can fail before the game starts ends the reveal.
	local function reveal_with(players_now)
		Q.start({ kind = "ranked", key = "balanced" })
		Q.match_found()
		local l = {
			player_id = "me",
			get_players = function()
				return players_now
			end,
		}
		Q.lobby_ready(l)
		Game.update({}, 0)
		return l
	end
	local duo = { { id = "me" }, { id = "opp", displayName = "Rival" } }

	G.OVERLAY_MENU = { states = { visible = true } }
	reveal_with({ { id = "me" } })
	Game.update({}, 0)
	assert(Reveal.view, "a menu already open when the match is found leaves the reveal up")
	G.OVERLAY_MENU = { states = { visible = true } }
	Game.update({}, 0)
	eq(Reveal.view, nil, "a menu opened mid-reveal (a notice, the version overlay) ends it")
	G.OVERLAY_MENU = nil

	local pair = { duo[1], duo[2] }
	reveal_with(pair)
	pair[2] = nil
	Game.update({}, 0)
	eq(Reveal.view, nil, "the opponent leaving during the countdown ends the reveal")

	reveal_with({ { id = "me" } })
	clock = clock + 12
	Game.update({}, 0)
	assert(Reveal.view, "the reveal waits for a late opponent")
	local late = { duo[1], duo[2] }
	Reveal.lobby.get_players = function()
		return late
	end
	Game.update({}, 0)
	clock = clock + 4
	Game.update({}, 0)
	assert(Reveal.view, "a late opponent's countdown isn't cut short by the join timeout")
	clock = clock + Reveal.HOLD_SECONDS + 1
	Game.update({}, 0)
	eq(Reveal.view, nil, "a start that never comes ends the reveal shortly after the countdown")

	-- A failed lobby join after match_found (MPAPI's error event) ends the reveal.
	PVP.LOBBY = { config = {} }
	PVP.GamemodeKey = { PVP_NEMESIS = "pvp_nemesis" }
	PVP.LobbyAccess.RANKED_PREFIX = "ranked:"
	MPAPI.GameModes = {}
	local handlers = {}
	MPAPI.matchmaking.queue = function()
		return {
			on = function(_, event, fn)
				handlers[event] = fn
			end,
		}
	end
	PVP.match_log = noop
	G.FUNCS = {}
	-- Queueing asks the server for the Cocktail (lib/matchmaking_policy.lua).
	PVP.MatchmakingPolicy = { refresh_cocktail = function() end }
	dofile("pvp_api/queue.lua")
	sendWarnMessage = noop
	PVP._join_ranked_ruleset("balanced")
	handlers.match_found({ lobbyCode = "ABCD" })
	assert(Reveal.view, "match_found opens the reveal")
	handlers.error("lobby join failed: timeout")
	eq(Reveal.view, nil, "an error after match_found ends the reveal")
	eq(Q.active, false, "and the search")
	-- The group queue's handles drive the same reveal (pvp_api/group_queue.lua).
	MPAPI.GameModes = { pvp_royale = { max_players = { public = 16 } } }
	MPAPI.matchmaking.group = nil
	PVP.reset_ruleset_to_gamemode_default = noop
	PVP.setup_lobby_mirror, PVP.signal_ready, PVP.start_ready_resync = noop, noop, noop
	PVP.pvp_lobby_metadata = noop
	dofile("pvp_api/group_queue.lua")
	handlers = {}
	PVP._wire_group_handle({
		on = function(_, event, fn)
			handlers[event] = fn
		end,
	}, "pvp_royale")
	handlers.match_found({ matchId = "m1" })
	assert(Reveal.view and not Reveal.view.duel, "a group's match_found opens the roster reveal")
	local group_lobby = { player_id = "me", get_players = function()
		return { { id = "me" } }
	end }
	handlers.lobby_ready(group_lobby)
	eq(Reveal.lobby, group_lobby, "its lobby_ready hands the reveal the lobby")
	handlers.error("lobby join failed: timeout")
	eq(Reveal.view, nil, "an error after a group's match_found ends the reveal")
	print("queue_hud_test smoke: ok")
end
