-- Deck Mode: Spotlight. The Cocktail everyone plays, drawn as its three decks, under the
-- Deck Mode row; and the gallery the host picks one from. The gallery opens from that
-- row's button and from the Cocktail Deck's own Edit screen (objects/decks/ZZ_cocktail.lua).
local O = PVP.lobby_opts
local text = O.text

local PER_ROW, PER_PAGE = 5, 15
-- Balatro's `title` card area overlaps, tilts and lifts its cards, by up to 0.2 above its
-- middle, so it is a little taller than them. Its width in card widths:
local FAN_W = 1.9

local function deck_name(key)
	return localize({ type = "name_text", set = "Back", key = key })
end

local function deck_popup(center)
	return { n = G.UIT.C, config = { align = "cm", padding = 0.1 }, nodes = {
		{ n = G.UIT.C, config = { align = "cm", r = 0.1, colour = G.C.L_BLACK, padding = 0.1, outline = 1 }, nodes = {
			{ n = G.UIT.R, config = { align = "cm", minw = 3, maxw = 4, minh = 0.4 }, nodes = { text(deck_name(center.key), 0.5) } },
			{ n = G.UIT.R, config = { align = "cm", colour = G.C.WHITE, r = 0.1, minw = 3, maxw = 4, minh = 0.5 }, nodes = {
				{ n = G.UIT.O, config = { object = UIBox({
					-- A mix deals its decks unlocked or not, so describe one the host hasn't unlocked too.
					definition = Back(center):generate_UI(setmetatable({ unlocked = true }, { __index = center })),
					config = { offset = { x = 0, y = 0 } },
				}) } },
			} },
		} },
	} }
end

-- The mix's decks as a hand of cards, first deck on the left. Hovering one describes it.
local function deck_fan(decks, scale, on_click)
	local w, h = G.CARD_W * scale, G.CARD_H * scale
	local area = CardArea(0, 0, w * FAN_W, h + 0.25, { type = "title", card_limit = #decks, card_w = w, highlight_limit = 0, collection = true })
	for _, key in ipairs(decks) do
		local center = G.P_CENTERS[key]
		if center then
			local card = Card(0, 0, w, h, nil, center, { bypass_discovery_center = true })
			function card:click()
				if on_click then on_click() end
			end
			function card:hover()
				self:juice_up(0.05, 0.03)
				play_sound("paper1", math.random() * 0.2 + 0.9, 0.35)
				self.config.h_popup = deck_popup(center)
				self.config.h_popup_config = self:align_h_popup()
				Node.hover(self)
			end
			area:emplace(card)
		end
	end
	-- After the last emplace: each one turns dragging back on for the whole area.
	for _, card in ipairs(area.cards) do
		card.states.drag.can = false
	end
	-- Called once the area is placed. New cards start there instead of flying in from the
	-- corner, which every rebuild of the screen would repeat.
	function area:recalculate()
		self:align_cards()
		for _, card in ipairs(self.cards) do
			card:hard_set_T()
		end
	end
	return { n = G.UIT.O, config = { object = area } }
end

function O.cocktail_panel(ctx)
	local mix = ctx.config.deck_mode == PVP.DeckMode.SPOTLIGHT and PVP.spotlight_mix()
	if not mix then return nil end
	local info = {
		{ n = G.UIT.R, config = { align = "cl", padding = 0.04, maxw = 4.6 }, nodes = {
			text(mix.name or localize("k_pvp_option_spotlight"), 0.55, G.C.GOLD),
		} },
	}
	for _, key in ipairs(mix.decks) do
		info[#info + 1] = { n = G.UIT.R, config = { align = "cl", padding = 0.02, maxw = 4.6 }, nodes = { text(deck_name(key), 0.38) } }
	end
	if ctx.editable then
		info[#info + 1] = { n = G.UIT.R, config = { minh = 0.12 } }
		info[#info + 1] = { n = G.UIT.R, config = { align = "cl" }, nodes = {
			{
				n = G.UIT.C,
				config = {
					id = "mp_pvp_change_cocktail", align = "cm", minw = 3, minh = 0.6, padding = 0.08, r = 0.1,
					colour = G.C.BLUE, hover = true, shadow = true,
					button = "mp_pvp_cocktail_gallery", ref_table = { back_func = "mp_pvp_lobby_options" },
				},
				nodes = { text(localize("k_pvp_change_cocktail"), 0.4) },
			},
		} }
	end
	return { n = G.UIT.R, config = { align = "cm", minw = 8.6, padding = 0.12, r = 0.1, colour = G.C.L_BLACK }, nodes = {
		{ n = G.UIT.C, config = { align = "cm", minw = 3.5, minh = 2.3 }, nodes = { deck_fan(mix.decks, 0.78) } },
		{ n = G.UIT.C, config = { align = "cl", minw = 4.7 }, nodes = info },
	} }
end

local function is_mix(entry, mix)
	return mix and mix.name == (entry.name or entry.creator) and table.concat(mix.decks, ",") == table.concat(entry.decks, ",")
end

local function pick(ref)
	if not is_mix(ref.entry, PVP.spotlight_mix()) then
		local ok, reason = PVP.set_private_cocktail({ name = ref.entry.name or ref.entry.creator, decks = ref.entry.decks })
		if not ok then
			PVP.UI.UTILS.overlay_message(reason)
			return
		end
	end
	G.FUNCS[ref.done]()
end

G.FUNCS.mp_pvp_pick_cocktail = function(e)
	pick(e.config.ref_table)
end

local function gallery_tile(entry, picked, done)
	local ref = { entry = entry, done = done }
	return {
		n = G.UIT.C,
		config = {
			align = "cm", minw = 3.1, minh = 2.4, padding = 0.04, r = 0.15,
			colour = picked and mix_colours(G.C.GOLD, G.C.BLACK, 0.35) or G.C.L_BLACK,
			outline = picked and 1.5 or nil, outline_colour = picked and G.C.GOLD or nil,
			hover = true, shadow = true, button = "mp_pvp_pick_cocktail", ref_table = ref,
			focus_args = picked and { snap_to = true } or nil,
		},
		nodes = {
			{ n = G.UIT.R, config = { align = "cm", minh = 1.65 }, nodes = {
				deck_fan(entry.decks, 0.52, function() pick(ref) end),
			} },
			{ n = G.UIT.R, config = { align = "cm", maxw = 2.9 }, nodes = {
				text(entry.name or entry.creator, 0.38, picked and G.C.GOLD or nil),
			} },
			{ n = G.UIT.R, config = { align = "cm" }, nodes = {
				text(entry.date and entry.date:sub(1, 10) or " ", 0.3, G.C.JOKER_GREY),
			} },
		},
	}
end

local gallery

local function build_gallery()
	local entries, mix = PVP.spotlight_cocktails(), PVP.spotlight_mix()
	local pages = math.ceil(#entries / PER_PAGE)
	if not gallery.page then
		gallery.page = 1
		for i, entry in ipairs(entries) do
			if is_mix(entry, mix) then gallery.page = math.ceil(i / PER_PAGE) end
		end
	end
	local rows, first = {}, (gallery.page - 1) * PER_PAGE
	for i = first + 1, math.min(first + PER_PAGE, #entries) do
		if (i - first - 1) % PER_ROW == 0 then
			rows[#rows + 1] = { n = G.UIT.R, config = { align = "cl", padding = 0.06 }, nodes = {} }
		end
		local row = rows[#rows].nodes
		row[#row + 1] = gallery_tile(entries[i], is_mix(entries[i], mix), gallery.done)
	end
	local title = {
		{ n = G.UIT.C, config = { align = "cm", padding = 0.05 }, nodes = { text(localize("k_pvp_spotlight_cocktails"), 0.6, G.C.GOLD) } },
	}
	if pages > 1 then
		local options = {}
		for i = 1, pages do
			options[i] = localize("k_page") .. " " .. i .. "/" .. pages
		end
		title[2] = { n = G.UIT.C, config = { align = "cm" }, nodes = {
			create_option_cycle({
				id = "mp_pvp_cocktail_page", options = options, current_option = gallery.page,
				opt_callback = "mp_pvp_cocktail_page", w = 4, scale = 0.7, no_pips = true, cycle_shoulders = true,
			}),
		} }
	end
	return create_UIBox_generic_options({ back_func = gallery.back_func, padding = 0.05, contents = {
		{ n = G.UIT.R, config = { align = "cm" }, nodes = title },
		-- A short last page keeps the size of a full one.
		{ n = G.UIT.R, config = { align = "tl", minw = 16, minh = pages > 1 and 7.8 or nil, padding = 0.05, r = 0.1, colour = G.C.BLACK }, nodes = rows },
	} })
end

G.FUNCS.mp_pvp_cocktail_page = function(args)
	gallery.page = args.to_key
	O.later(function() gallery.element:update() end)
end

-- ref_table.back_func: the screen Back returns to. A pick made from Lobby Options returns
-- there; one made from the deck picker returns to the lobby, which names it.
G.FUNCS.mp_pvp_cocktail_gallery = function(e)
	if not PVP.can_pick_cocktail() then return end
	local back_func = e.config.ref_table.back_func
	gallery = { back_func = back_func, done = back_func == "mp_pvp_lobby_options" and back_func or "exit_overlay_menu" }
	gallery.element = MPAPI.ui_element(build_gallery)
	gallery.element:as_overlay()
end
