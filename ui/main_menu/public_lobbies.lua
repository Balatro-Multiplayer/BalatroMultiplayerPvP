-- Listing names and rule descriptions are local, never host-authored text.
-- Reconstruct the same effective settings as the lobby mirror, on a fresh
-- config: inspecting a stranger's Workshop must not change our next game.
local function deck_label(summary, config)
	if config.ruleset == PVP.RulesetKey.ALMANAC then return localize("k_pvp_stake_draft") end
	if config.deck_mode == PVP.DeckMode.DRAFT then return localize("k_pvp_option_draft") end
	if config.different_decks then return localize("k_pvp_listing_different_decks") end
	local key = PVP.UTILS.get_deck_key_from_name(summary.deck)
	local deck = key and G.P_CENTERS[key].set == "Back" and localize({ type = "name_text", set = "Back", key = key })
	local stake = G.P_CENTER_POOLS.Stake[summary.stake]
	local name = deck or localize("k_pvp_deck_word")
	if stake then name = name .. " · " .. localize({ type = "name_text", set = "Stake", key = stake.key }) end
	return name
end

function PVP.listing_preview(summary)
	local O = PVP.lobby_opts
	local mode, ruleset = summary.queue_mode, summary.ruleset
	local parts = PVP.lobby_mode_parts(mode, ruleset)
	if #parts ~= 2 then return end
	local known = false
	for _, key in ipairs(O.format_keys("ruleset")) do
		if ruleset == key then known = true end
	end
	if not known then return end
	local def = PVP.PVP_GAMEMODES[mode]
	local config = { queue_mode = mode, ruleset = ruleset, manhunt = def.manhunt, team_based = def.team_based }
	local policy = PVP.lobby_settings_policy(ruleset)
	local choices = summary.setting_choices or {}
	PVP.resolve_lobby_settings(config, choices, policy)
	local lines = {}
	for _, setting in ipairs(PVP.lobby_settings_changed(config, policy)) do
		-- Seed mode is public; the actual text is not in the listing.
		if setting.type ~= "text" then
			local value = O.value_label(setting, PVP.lobby_setting_get(setting, config))
			lines[#lines + 1] = O.label(setting) .. ": " .. value
		end
	end
	local unknown = 0
	for key in pairs(choices) do
		if not PVP.lobby_setting(key) then unknown = unknown + 1 end
	end
	if unknown > 0 then lines[#lines + 1] = localize("k_pvp_listing_unknown") .. ": " .. unknown end
	local lives = PVP.lobby_setting(config.manhunt and "manhunt_hunter_lives" or "starting_lives")
	return {
		title = localize(parts[1].name_key) .. " · " .. PVP.ruleset_display_name(ruleset),
		subtitle = deck_label(summary, config) .. " · " .. O.label(lives) .. ": " .. PVP.lobby_setting_get(lives, config),
		lines = lines, changes = #lines + math.max(0, unknown - 1),
	}
end

local ROWS, LINES = 4, 8
local function text(label, scale, colour)
	return { n = G.UIT.R, config = { align = "cm", maxw = 8.6 }, nodes = {
		{ n = G.UIT.T, config = { text = label, scale = scale, colour = colour or G.C.UI.TEXT_LIGHT, shadow = true } },
	} }
end

local function button(id, label, colour, action, width)
	return {
		n = G.UIT.C,
		config = {
			id = id, align = "cm", minw = width or 1.6, minh = 0.62, padding = 0.07, r = 0.1,
			colour = colour, hover = true, shadow = true, button = "mp_pvp_listing_action",
			ref_table = { action = action }, focus_args = { nav = "wide" },
		},
		nodes = { text(label, 0.36) },
	}
end

local function row(nodes)
	return { n = G.UIT.R, config = { align = "cm", padding = 0.09 }, nodes = nodes }
end

local function active(browser)
	return G.OVERLAY_MENU and G.OVERLAY_MENU ~= true and G.OVERLAY_MENU:get_UIE_by_ID(browser.screen:get_id())
end

-- Wait until the click has finished before replacing its nodes.
local function redraw(browser, focus)
	G.E_MANAGER:add_event(Event({ blocking = false, blockable = false, func = function()
		if active(browser) then
			browser.screen:update()
			if G.CONTROLLER.HID.controller then
				local node = G.OVERLAY_MENU:get_UIE_by_ID(focus) or G.OVERLAY_MENU:get_UIE_by_ID("listing_refresh")
				if node then G.CONTROLLER:snap_to({ node = node }) end
			end
		end
		return true
	end }))
end

local function refresh(browser)
	if browser.loading then return end
	browser.loading = true
	MPAPI.list_lobbies(PVP.id, function(err, listings)
		if not active(browser) then return end
		browser.loading, browser.page, browser.rows = false, 1, {}
		for _, listing in ipairs(listings or {}) do
			local preview = PVP.listing_preview(listing.summary)
			if preview then
				preview.listing = listing
				browser.rows[#browser.rows + 1] = preview
			end
		end
		browser.message = err and "k_pvp_listing_error" or "k_pvp_listing_empty"
		redraw(browser, "listing_details_1")
	end)
end

local function join_button(entry, index)
	return button("listing_join_" .. index, localize("b_pvp_join_cap"), G.C.GREEN, function()
		if not MPAPI.is_connected() or MPAPI.get_current_lobby() then return end
		G.FUNCS.exit_overlay_menu()
		PVP.pvp_join_listing(entry.listing)
	end)
end

local function listing_row(browser, index)
	local entry = browser.rows[index]
	local listing = entry.listing
	local details = localize("b_pvp_listing_details")
	if entry.changes > 0 then details = entry.changes .. " " .. localize("k_pvp_opt_changed") end
	return row({
		{ n = G.UIT.C, config = { align = "cm", minw = 8.7, padding = 0.04, colour = G.C.BLACK, r = 0.1 }, nodes = {
			text(entry.title, 0.45), text(entry.subtitle, 0.31, G.C.UI.TEXT_INACTIVE),
		} },
		button("listing_details_" .. index, details, G.C.BLUE, function()
			browser.selected, browser.detail_page = index, 1
			redraw(browser, "overlay_menu_back_button")
		end, 2.5),
		{ n = G.UIT.C, config = { align = "cm", minw = 1.2 }, nodes = {
			text(listing.playerCount .. "/" .. listing.maxPlayers, 0.4),
		} },
		join_button(entry, index),
	})
end

local function build(browser)
	local entry = browser.rows[browser.selected]
	local page_key, per_page = entry and "detail_page" or "page", entry and LINES or ROWS
	local items = entry and entry.lines or browser.rows
	local page = browser[page_key]
	local pages = math.ceil(#items / per_page)
	local rows = { text(entry and entry.title or localize("b_pvp_public_lobbies"), 0.58) }
	local footer = {}
	if entry then
		rows[#rows + 1] = text(entry.subtitle, 0.35)
		footer[1] = join_button(entry, browser.selected)
	else
		footer[1] = button("listing_refresh", localize("b_pvp_listing_refresh"), G.C.BLUE, function()
			refresh(browser)
			redraw(browser, "listing_refresh")
		end)
	end
	if browser.loading or #items == 0 then
		local message = entry and "k_pvp_opt_standard_settings" or browser.message
		rows[#rows + 1] = text(localize(browser.loading and "k_pvp_listing_loading" or message), 0.4)
	else
		for i = (page - 1) * per_page + 1, math.min(page * per_page, #items) do
			rows[#rows + 1] = entry and text(items[i], 0.4, G.C.GOLD) or listing_row(browser, i)
		end
		if pages > 1 then
			local function arrow(id, label, dir)
				return button(id, label, G.C.BLUE, function()
					browser[page_key] = 1 + (page - 1 + dir) % pages
					redraw(browser, id)
				end, 0.8)
			end
			rows[#rows + 1] = row({
				arrow("listing_prev", "<", -1),
				{ n = G.UIT.C, config = { align = "cm" }, nodes = { text(page .. "/" .. pages, 0.4) } },
				arrow("listing_next", ">", 1),
			})
		end
	end
	rows[#rows + 1] = row(footer)
	return create_UIBox_generic_options({
		snap_back = browser.loading,
		back_func = entry and "mp_pvp_listing_return" or nil,
		back_label = entry and localize("b_pvp_listing_list") or nil,
		contents = {
			{ n = G.UIT.C, config = {
				align = "cm", padding = 0.08, minw = 14, id = "listing_body", ref_table = browser,
			}, nodes = rows },
		},
	})
end

G.FUNCS.mp_pvp_listing_return = function()
	local browser = G.OVERLAY_MENU:get_UIE_by_ID("listing_body").config.ref_table
	local index = browser.selected
	browser.selected = nil
	redraw(browser, "listing_details_" .. index)
end

G.FUNCS.mp_pvp_listing_action = function(e)
	e.config.ref_table.action()
end

G.FUNCS.mp_pvp_public_lobbies = function()
	if not MPAPI.is_connected() then return end
	local browser = { rows = {}, page = 1, message = "k_pvp_listing_loading" }
	browser.screen = MPAPI.ui_element(function() return build(browser) end)
	browser.screen:as_overlay()
	refresh(browser)
end
