-- A deck pick, not a ruleset setting. Browse locally; only Use or Clear
-- changes the shared deck and asks the other players to ready again.
local O = PVP.lobby_opts
local CYCLE_ID = "mp_pvp_spotlight"

local function row(nodes)
	return { n = G.UIT.R, config = { align = "cm", padding = 0.06, maxw = 8.6 }, nodes = nodes }
end

local function button(label, action, ref, colour)
	return {
		n = G.UIT.C,
		config = {
			align = "cm", minw = 2.6, minh = 0.58, padding = 0.06, r = 0.1,
			colour = colour, hover = true, shadow = true, button = action, ref_table = ref,
		},
		nodes = { O.text(localize(label), 0.37) },
	}
end

local function ingredients(mix)
	local names = {}
	for i, key in ipairs(mix.decks) do
		names[i] = G.P_CENTERS[key] and localize({ type = "name_text", set = "Back", key = key }) or key
	end
	return row({ O.text(table.concat(names, " + "), 0.33) })
end

local function can_edit(ref)
	local lobby = MPAPI.get_current_lobby()
	if not (lobby and lobby.code == ref.code and O.can_edit()) then return false end
	local policy = lobby:get_metadata().private_cocktail
	return (policy and policy.revision) == ref.revision
end

G.FUNCS.mp_pvp_browse_cocktail = function(args)
	local cycle = args.cycle_config
	if not can_edit(cycle) or not cycle.options[args.to_key] then return end
	O.state.spotlight = args.to_key
	O.state.focus_id = CYCLE_ID
	O.refresh()
end

local function applied(ok, reason)
	if not ok then
		PVP.UI.UTILS.overlay_message(reason)
		return
	end
	O.state.spotlight = nil
	O.state.focus_id = CYCLE_ID
end

G.FUNCS.mp_pvp_use_cocktail = function(e)
	local ref = e.config.ref_table
	if can_edit(ref) then applied(PVP.set_private_cocktail(ref.mix)) end
end

G.FUNCS.mp_pvp_clear_cocktail = function(e)
	if can_edit(e.config.ref_table) then applied(PVP.clear_private_cocktail()) end
end

function O.cocktail_picker(ctx)
	local lobby = MPAPI.get_current_lobby()
	local meta = lobby and lobby:get_metadata()
	if not meta or meta.kind ~= PVP.LobbyAccess.PRIVATE or not MPAPI.has_server_referee(lobby) then return end
	local policy = meta.private_cocktail
	local fixed = policy and policy.fixed and PVP.cocktail_recipe()
	local entries = ctx.editable and PVP.can_select_shared_deck(meta) and PVP.spotlight_cocktails() or {}
	if not fixed and #entries == 0 then return end

	local ref = { code = lobby.code, revision = policy and policy.revision }
	local status = fixed and (fixed.name or localize("k_pvp_option_fixed")) or localize("k_pvp_cocktail_default")
	local rows = { row({ O.text(localize("k_pvp_spotlight_cocktails"), 0.42, G.C.GOLD) }) }
	local active = { O.text(localize("k_pvp_cocktail_current") .. ": " .. status, 0.35) }
	if fixed and ctx.editable then
		active[#active + 1] = button("k_pvp_clear_cocktail", "mp_pvp_clear_cocktail", ref, G.C.RED)
	end
	rows[#rows + 1] = row(active)

	-- Guests display the resolved recipe even if it isn't in their catalogue.
	if #entries > 0 then
		local options, current = {}, 1
		local fixed_keys = fixed and table.concat(fixed.decks, ",")
		for i, entry in ipairs(entries) do
			options[i] = entry.name or entry.creator
			if fixed and fixed.name == options[i] and fixed_keys == table.concat(entry.decks, ",") then
				current = i
			end
		end
		if entries[O.state.spotlight] then current = O.state.spotlight end
		local entry = entries[current]
		ref.mix = { name = options[current], decks = entry.decks }
		local cycle = create_option_cycle({
			id = CYCLE_ID, options = options, current_option = current, opt_callback = "mp_pvp_browse_cocktail",
			colour = G.C.PURPLE, w = 8, scale = 0.58, no_pips = true,
			code = ref.code, revision = ref.revision,
		})
		rows[#rows + 1] = row({
			{ n = G.UIT.C, config = { align = "cm" }, nodes = { cycle } },
			button("k_pvp_use_cocktail", "mp_pvp_use_cocktail", ref, G.C.BLUE),
		})
		rows[#rows + 1] = ingredients(entry)
		local credit = entry.creator .. (entry.date and "  /  " .. entry.date or "")
		rows[#rows + 1] = row({ O.text(credit, 0.3, G.C.UI.TEXT_INACTIVE) })
	elseif fixed then
		rows[#rows + 1] = ingredients(fixed)
	end
	return { n = G.UIT.R, config = { align = "cm", minh = 2.2, padding = 0.05, r = 0.1, colour = G.C.L_BLACK }, nodes = rows }
end
