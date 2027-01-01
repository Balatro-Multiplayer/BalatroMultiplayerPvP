-- Run Info tab listing what has shown up so far in a Small World run. It never
-- names a card the player has not been shown.
local S = {}
PVP.UI.smallworld_seen = S

local CARD_SCALE = 0.47
local TAG_SIZE = 0.65
local LABEL_W = 1.45
local ROW_W = 15

local ROWS = {
	{ { label = "k_common", set = "Joker", rarity = 1 } },
	{ { label = "k_uncommon", set = "Joker", rarity = 2 } },
	{
		{ label = "k_rare", set = "Joker", rarity = 3 },
		{ label = "k_legendary", set = "Joker", rarity = 4 },
		{ label = "b_tags", set = "Tag" },
	},
	{
		{ label = "k_tarot", set = "Tarot" },
		{ label = "k_planet", set = "Planet" },
		{ label = "k_spectral", set = "Spectral" },
	},
	{ { label = "b_vouchers", set = "Voucher" }, { label = "k_booster", set = "Booster" } },
}

-- Kept in G.GAME so it resets with each run and is saved with it.
function S.mark(key)
	if not key or not PVP.is_layer_active("smallworld") then return end
	G.GAME.mp_smallworld_seen = G.GAME.mp_smallworld_seen or {}
	G.GAME.mp_smallworld_seen[key] = true
end

local emplace_ref = CardArea.emplace
function CardArea:emplace(card, ...)
	local result = emplace_ref(self, card, ...)
	if
		self == G.shop_jokers
		or self == G.shop_vouchers
		or self == G.shop_booster
		or self == G.pack_cards
		or self == G.jokers
		or self == G.consumeables
	then
		S.mark(card.config and card.config.center and card.config.center.key)
	end
	return result
end

-- Tag() also runs for lists and save loading, so record tags where they are offered or gained.
local blind_tag_ref = create_UIBox_blind_tag
function create_UIBox_blind_tag(blind_choice, ...)
	local result = blind_tag_ref(blind_choice, ...)
	-- Small World has swapped a banned tag for its replacement by now.
	S.mark(G.GAME.round_resets.blind_tags[blind_choice])
	return result
end

local add_tag_ref = add_tag
function add_tag(tag, ...)
	S.mark(tag and tag.key)
	return add_tag_ref(tag, ...)
end

-- The cards Small World's 75% cull picks from. An upgraded voucher follows its base
-- voucher and Cavendish follows Gros Michel, so those are listed but never counted.
local function is_culled(key, center)
	return not center.requires and key ~= "j_cavendish"
end

-- seen: entries to list, in collection order. count / total: how many of the cards left
-- by the cull have been seen. slots: the most entries the row should leave room for.
function S.pool(def)
	local recorded = G.GAME.mp_smallworld_seen or {}
	local is_tag = def.set == "Tag"
	local seen, count, total, slots = {}, 0, 0, 0
	for key, center in pairs(is_tag and G.P_TAGS or G.P_CENTERS) do
		-- The Soul and Black Hole are hidden: the cull never touches them.
		if is_tag or (center.set == def.set and center.rarity == def.rarity and not center.hidden) then
			-- Decks grant vouchers without showing their cards.
			local is_seen = recorded[key] or (def.set == "Voucher" and G.GAME.used_vouchers[key])
			if is_seen then seen[#seen + 1] = { key = key, order = center.order or 0 } end
			if not G.GAME.banned_keys[key] and not MPAPI.should_exclude_from_pool(center) then
				-- A tag's requires is a discovery, not a base version of it.
				if is_tag or is_culled(key, center) then
					total = total + 1
					if is_seen then count = count + 1 end
				end
				if key ~= "j_cavendish" then slots = slots + 1 end
			end
		end
	end
	table.sort(seen, function(a, b)
		if a.order ~= b.order then return a.order < b.order end
		return a.key < b.key
	end)
	return { def = def, seen = seen, count = count, total = total, slots = math.max(slots, #seen) }
end

local function tag_nodes(seen)
	local nodes = {}
	for _, entry in ipairs(seen) do
		local tag_ui = Tag(entry.key, true):generate_UI(TAG_SIZE)
		nodes[#nodes + 1] = { n = G.UIT.C, config = { align = "cm", padding = 0.05 }, nodes = { tag_ui } }
	end
	return nodes
end

local function card_nodes(seen, width)
	if #seen == 0 then return {} end
	local w, h = G.CARD_W * CARD_SCALE, G.CARD_H * CARD_SCALE
	local area = CardArea(
		G.ROOM.T.x,
		G.ROOM.T.h,
		math.min(width - 0.1, #seen * w * 1.03),
		h,
		-- Without card_w the area spaces for full-size cards, which stacks a pair exactly.
		{ card_limit = #seen, type = "title_2", highlight_limit = 0, card_w = w, spread = true }
	)
	for _, entry in ipairs(seen) do
		area:emplace(Card(area.T.x, area.T.y, w, h, nil, G.P_CENTERS[entry.key], {
			bypass_discovery_center = true,
			bypass_discovery_ui = true,
			bypass_lock = true,
		}))
	end
	return { { n = G.UIT.O, config = { object = area } } }
end

local function text_row(text, scale, colour)
	return {
		n = G.UIT.R,
		config = { align = "cm" },
		nodes = { { n = G.UIT.T, config = { text = text, scale = scale, colour = colour } } },
	}
end

local function row_node(defs)
	local pools, slots, width = {}, 0, ROW_W
	for _, def in ipairs(defs) do
		local pool = S.pool(def)
		-- Smallerworld can ban every Legendary.
		if pool.slots > 0 then
			pools[#pools + 1] = pool
			width = width - LABEL_W
			if def.set == "Tag" then
				pool.width = pool.slots * (TAG_SIZE + 0.1) + 0.15
				width = width - pool.width
			else
				slots = slots + pool.slots
			end
		end
	end

	local cells = {}
	for i, pool in ipairs(pools) do
		-- Card pools share the row by size, so the layout holds still as cards show up.
		local w = pool.width or width * pool.slots / slots
		cells[i] = {
			n = G.UIT.C,
			config = { align = "cl", r = 0.1, colour = G.C.UI.TRANSPARENT_DARK },
			nodes = {
				{
					n = G.UIT.C,
					config = { align = "cm", minw = LABEL_W, maxw = LABEL_W },
					nodes = {
						text_row(localize(pool.def.label), 0.32, G.C.UI.TEXT_LIGHT),
						text_row(pool.count .. "/" .. pool.total, 0.36, G.C.FILTER),
					},
				},
				{
					n = G.UIT.C,
					config = { align = "cl", minw = w, minh = G.CARD_H * CARD_SCALE + 0.05 },
					nodes = pool.def.set == "Tag" and tag_nodes(pool.seen) or card_nodes(pool.seen, w),
				},
			},
		}
	end
	return { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = cells }
end

function S.tab()
	local nodes = {}
	for i, defs in ipairs(ROWS) do
		nodes[i] = row_node(defs)
	end
	nodes[#nodes + 1] = text_row(localize("k_pvp_smallworld_seen_note"), 0.3, G.C.UI.TEXT_LIGHT)
	return { n = G.UIT.ROOT, config = { align = "cm", colour = G.C.CLEAR }, nodes = nodes }
end

local create_tabs_ref = create_tabs
function create_tabs(args)
	if args and args.tabs and G.STAGE == G.STAGES.RUN and PVP.is_layer_active("smallworld") then
		for i, tab in ipairs(args.tabs) do
			if tab.tab_definition_function == G.UIDEF.used_vouchers then
				table.insert(
					args.tabs,
					i + 1,
					{ label = localize("b_pvp_smallworld_seen"), tab_definition_function = S.tab }
				)
				break
			end
		end
	end
	return create_tabs_ref(args)
end
