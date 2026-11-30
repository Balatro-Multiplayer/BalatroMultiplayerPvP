-- A tournament's own screen (page pvp_tournament, params {id}): where the
-- player waits and readies up, and where leaving a match's lobby lands. It
-- shows PVP.Tournaments.state.views[id], reloads it every few seconds, and
-- rebuilds only when what it shows changes.

PVP.TUI = PVP.TUI or {}
local TUI = PVP.TUI

local REFRESH_SECONDS = 5
local BIG = 1.5

local screen = { id = nil, el = nil, active = false, unlisten = nil, key = nil, confirm_leave = nil, clock = { text = "", colour = { 1, 1, 1, 1 } } }

-- The tournament shown and why it couldn't be loaded, from PVP.Tournaments.
local function current()
	local state = PVP.Tournaments.state
	return state.views[screen.id], state.view_errors[screen.id]
end

local function load()
	PVP.Tournaments.load(screen.id)
end

-- The summary fields status_for reads, from a full view.
local function summary_of(view)
	local s = {}
	for k, v in pairs(view.summary or {}) do
		s[k] = v
	end
	s.role = view.role
	return s
end

local function big_clock(until_ms)
	local TT = PVP.TournamentTime
	if not until_ms then
		return nil, nil
	end
	local clock = TT.clock(until_ms)
	if clock then
		local left = until_ms - TT.now_ms()
		return clock, left < 60 * 1000 and G.C.RED or G.C.GOLD
	end
	return TT.format_local(until_ms), G.C.UI.TEXT_LIGHT
end

-- How the tournament ended for the player: a big heading that pops in and floats.
local function big_heading(text, colour, scale)
	return {
		n = G.UIT.R,
		config = { align = "cm", padding = 0.1 },
		nodes = {
			{
				n = G.UIT.O,
				config = {
					object = DynaText({
						string = { text },
						colours = { colour },
						scale = scale or 1.1,
						shadow = true,
						float = true,
						bump = true,
						pop_in = 0,
						pop_in_rate = 2,
						silent = true,
						maxw = TUI.WIDTH - 4,
					}),
				},
			},
		},
	}
end

-- What the middle of the screen shows, as plain data: heading, sub line, the
-- time the clock counts down to, one button, and `big` for an ending.
local function centre_model(view)
	local s = TUI.status_for(summary_of(view), view)
	local id = view.summary.id
	local c = { kind = s.kind, until_ms = s.until_ms, busy = PVP.Tournaments.state.busy[id] }
	local function button(label_key, func, colour, ref)
		c.button = { label = PVP.T(label_key), func = func, colour = colour, ref = ref or { id = id } }
	end
	if s.kind == "registered" then
		c.heading, c.sub = PVP.T("k_tn_starts_in"), PVP.T("k_tn_sub_registered")
	elseif s.kind == "waitlist" then
		c.heading, c.sub = PVP.T("k_tn_starts_in"), PVP.T("k_tn_sub_waitlist")
	elseif s.kind == "check_in" then
		c.heading, c.sub = PVP.T("k_tn_check_in_closes_in"), PVP.T("k_tn_sub_check_in")
		button("k_tn_b_check_in", "mp_pvp_tournament_check_in", G.C.GREEN)
	elseif s.kind == "checked_in" then
		local total, ready = 0, 0
		for _, e in ipairs(view.entrants or {}) do
			total = total + 1
			if e.checkedIn then
				ready = ready + 1
			end
		end
		c.heading, c.sub = PVP.T("k_tn_starts_in"), PVP.T("k_tn_sub_checked_in", ready, total)
	elseif s.kind == "ready_up" or s.kind == "readied" then
		local m = s.match
		local game = m and ((m.wins[1] or 0) + (m.wins[2] or 0) + 1) or 1
		c.heading = (m and (m.bestOf or 1) > 1) and PVP.T("k_tn_game_ready_up", game) or PVP.T("k_tn_ready_up")
		c.sub = PVP.T("k_tn_vs", tostring(TUI.opponent_of(m)))
		if m and (m.bestOf or 1) > 1 then
			-- The player's own wins first, whichever bracket slot they are in.
			local mine = PVP.Tournaments.my_side(m) or 1
			c.sub = c.sub .. PVP.T("k_tn_sub_series", m.bestOf, m.wins[mine] or 0, m.wins[3 - mine] or 0)
		end
		if s.kind == "readied" then
			c.sub = c.sub .. PVP.T("k_tn_sub_waiting_for_them")
			button("k_tn_b_unready", "mp_pvp_tournament_unready", G.C.ORANGE)
		else
			button("k_tn_b_ready", "mp_pvp_tournament_ready", G.C.GREEN)
		end
	elseif s.kind == "in_game" then
		c.heading, c.sub, c.until_ms = PVP.T("k_tn_game_in_progress"), s.text, nil
		-- Not in the match's lobby (a missed notification): offer to join it.
		local m = s.match
		local lobby = MPAPI.get_current_lobby()
		if m and m.lobby and m.lobby.code and not (lobby and lobby.code == m.lobby.code) then
			button("k_tn_b_join_game", "mp_pvp_tournament_join_game", G.C.GREEN, { id = id, match_id = m.id, code = m.lobby.code })
		end
	elseif s.kind == "round_check_in" then
		c.heading = PVP.T("k_tn_round_check_in_heading", s.round_check_in.name):upper()
		c.sub = PVP.T("k_tn_sub_round_check_in")
		button("k_tn_b_check_in", "mp_pvp_tournament_check_in", G.C.GREEN)
	elseif s.kind == "round_checked_in" then
		c.heading, c.sub = PVP.T("k_tn_starts_in"), s.text
	elseif s.kind == "round_later" then
		local rc = s.round_check_in
		local minutes = math.floor((rc.startsAt - rc.opensAt) / 60000 + 0.5)
		c.heading = PVP.T("k_tn_round_starts_in", rc.name):upper()
		c.sub = PVP.T("k_tn_sub_round_later", TUI.duration(minutes))
	elseif s.kind == "waiting" then
		c.heading, c.sub, c.until_ms = PVP.T("k_tn_waiting"), s.text, nil
	elseif s.kind == "dropped" then
		c.heading, c.sub, c.until_ms = PVP.T("k_tn_dropped_out"), PVP.T("k_tn_sub_dropped_out"), nil
		c.big = { colour = G.C.RED }
	elseif s.kind == "eliminated" then
		c.heading, c.sub, c.until_ms = PVP.T("k_tn_knocked_out"), PVP.T("k_tn_sub_knocked_out"), nil
		c.big = { colour = G.C.RED }
	elseif s.kind == "paused" then
		c.heading, c.sub, c.until_ms = PVP.T("k_tn_paused"), PVP.T("k_tn_sub_paused"), nil
	elseif s.kind == "unplayed" then
		c.heading, c.sub, c.until_ms = PVP.T("k_tn_not_played"), PVP.T("k_tn_sub_not_played"), nil
	elseif s.kind == "finished" then
		local place
		local me = PVP.Tournaments.me_in(view)
		for _, p in ipairs(view.placements or {}) do
			if me and p.id == me.id then
				place = p.place
			end
		end
		c.heading, c.sub, c.until_ms = PVP.T("k_tn_finished"), place and PVP.T("k_tn_sub_placed", place) or PVP.T("k_tn_sub_over"), nil
		if place == 1 then
			c.heading, c.sub, c.big = PVP.T("k_tn_champion"), PVP.T("k_tn_sub_champion"), { colour = G.C.GOLD, scale = 1.4 }
		elseif place and place <= 3 then
			c.heading, c.sub, c.big = PVP.T("k_tn_place", place), PVP.T("k_tn_sub_well_played"), { colour = G.C.BLUE }
		elseif place then
			c.heading, c.big = PVP.T("k_tn_place", place), { colour = G.C.UI.TEXT_LIGHT, scale = 0.9 }
		end
	elseif s.kind == "cancelled" then
		-- Who cancelled it, with a moderator's reason in full.
		local why = TUI.cancel_reason(view)
		c.heading, c.sub, c.until_ms = s.text:upper(), why and why.line or "", nil
		if view.summary.status == "cancelled" then
			c.big = { colour = G.C.RED }
		end
	else
		c.heading, c.sub, c.until_ms = s.text:upper(), "", nil
	end
	return c
end

local function centre_key(c)
	return table.concat({ c.heading, c.sub or "", tostring(c.until_ms ~= nil), c.button and c.button.label or "", c.busy or "" }, "|")
end

-- The clock is live text: it ticks without rebuilding the screen.
local function tick_clock(c)
	local clock, colour = big_clock(c.until_ms)
	if clock then
		TUI.set_live(screen.clock, clock, colour)
	end
end

local function centre_rows(c)
	local rows = { c.big and big_heading(c.heading, c.big.colour, c.big.scale) or TUI.title(c.heading, G.C.UI.TEXT_LIGHT, 0.5) }
	if c.until_ms then
		rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.05 }, nodes = { TUI.live_text(screen.clock, BIG) } }
	end
	if c.sub and c.sub ~= "" then
		-- Wrapped: a moderator's reason can run to 200 characters.
		for _, line in ipairs(TUI.wrap(c.sub, 64)) do
			rows[#rows + 1] = TUI.message(line, G.C.UI.TEXT_LIGHT)
		end
	end
	if c.busy then
		rows[#rows + 1] = TUI.message(c.busy .. "...")
	elseif c.button then
		local b = c.button
		rows[#rows + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.1 }, nodes = { TUI.button(b.label, b.func, b.ref, b.colour, 4, 0.6) } }
	end
	return rows
end

-- Everything the screen shows apart from the clock; it is rebuilt when this changes.
local function screen_key(view, err, c)
	if not view then
		return "none|" .. tostring(err)
	end
	local ranked = view.rankedProfile and tostring(view.rankedProfile.ok) or ""
	return table.concat({ centre_key(c), TUI.meta_line(view.summary), view.summary.name, view.role or "", view.summary.status, ranked, err or "", tostring(screen.confirm_leave), view.notice or "" }, "|")
end

local function refresh()
	if not screen.el then
		return
	end
	local view, err = current()
	local c = view and centre_model(view)
	if c then
		tick_clock(c)
	end
	if screen_key(view, err, c) ~= screen.key then
		screen.el:update()
	end
end

local function build()
	local view, err = current()
	local c = view and centre_model(view)
	screen.key = screen_key(view, err, c)
	local nodes = {}
	if not view then
		nodes[#nodes + 1] = TUI.message(err or PVP.T("k_tn_loading"))
	else
		local summary = view.summary
		nodes[#nodes + 1] = { n = G.UIT.R, config = { align = "cm" }, nodes = { { n = G.UIT.C, config = { align = "cm" }, nodes = { TUI.name_line(summary, 0.55) } } } }
		nodes[#nodes + 1] = TUI.message(PVP.T("k_tn_meta_by", TUI.meta_line(summary), tostring(summary.organiserName)))
		-- Ranked profile required: say it while there is time to switch.
		nodes[#nodes + 1] = TUI.ranked_lines(summary, view.rankedProfile)
		tick_clock(c)
		nodes[#nodes + 1] = { n = G.UIT.R, config = { align = "cm", minh = 2.6, padding = 0.05 }, nodes = { { n = G.UIT.C, config = { align = "cm" }, nodes = centre_rows(c) } } }
		local buttons = { TUI.button(PVP.T("k_tn_b_back"), "mp_pvp_tournament_screen_back", nil, G.C.ORANGE, 1.8) }
		-- The bracket and details pages, when PvP has them.
		if G.FUNCS.mp_pvp_tournament_bracket then
			buttons[#buttons + 1] = TUI.button(PVP.T("k_tn_b_bracket"), "mp_pvp_tournament_bracket", { id = summary.id }, G.C.BLUE, 1.8)
		end
		if G.FUNCS.mp_pvp_tournament_details then
			buttons[#buttons + 1] = TUI.button(PVP.T("k_tn_b_details"), "mp_pvp_tournament_details", { id = summary.id }, G.C.UI.BACKGROUND_INACTIVE, 1.8)
		end
		local can_leave = (view.role == "entrant" or view.role == "waitlist") and (summary.status == "registration" or summary.status == "check_in" or (summary.status == "running" and c.kind ~= "eliminated" and c.kind ~= "dropped"))
		local running = summary.status == "running"
		-- Leaving takes two presses: the first says what it does.
		local confirming = can_leave and screen.confirm_leave == summary.id
		if confirming then
			buttons = {
				TUI.button(PVP.T("k_tn_b_stay_in"), "mp_pvp_tournament_screen_stay", nil, G.C.GREEN, 2.2),
				TUI.button(PVP.T(running and "k_tn_b_yes_drop_out" or "k_tn_b_yes_leave"), "mp_pvp_tournament_screen_leave", { id = summary.id }, G.C.RED, 2.8),
			}
		elseif can_leave then
			buttons[#buttons + 1] = TUI.button(PVP.T(running and "k_tn_b_drop_out" or "k_tn_b_leave_tournament"), "mp_pvp_tournament_screen_leave", { id = summary.id }, G.C.RED, running and 1.8 or 3.2)
		end
		if confirming then
			local why = PVP.T(running and "k_tn_drop_out_warning" or "k_tn_leave_warning")
			for _, line in ipairs(TUI.wrap(why, 64)) do
				nodes[#nodes + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.03 }, nodes = { TUI.text(line, TUI.TEXT, G.C.RED) } }
			end
		end
		nodes[#nodes + 1] = TUI.hbox(buttons, "cm", 0.06)
		if err then
			nodes[#nodes + 1] = TUI.message(err, G.C.RED)
		end
	end
	local panel = TUI.panel(nodes, { minw = TUI.WIDTH - 2, align = "cm" })
	local notice = view and type(view.notice) == "string" and view.notice ~= "" and view.notice or nil
	if not notice then
		return { nodes = { panel } }
	end
	-- The organisers' notice board, above the screen.
	local width = TUI.WIDTH - 2
	local lines = { { n = G.UIT.R, config = { align = "cm", padding = 0.06 }, nodes = { TUI.text(PVP.T("k_tn_notice_heading"), TUI.SMALL, G.C.GOLD) } } }
	for _, line in ipairs(TUI.wrap(notice, 70)) do
		lines[#lines + 1] = { n = G.UIT.R, config = { align = "cm", padding = 0.025 }, nodes = { { n = G.UIT.T, config = { text = line, scale = 0.34, colour = G.C.UI.TEXT_LIGHT } } } }
	end
	local board = {
		n = G.UIT.C,
		config = { align = "cm", padding = 0.07, r = 0.15, minw = width, colour = mix_colours(G.C.GOLD, G.C.BLACK, 0.25), emboss = 0.05 },
		nodes = { { n = G.UIT.C, config = { align = "cm", padding = 0.2, r = 0.1, minw = width - 0.14, colour = G.C.BLACK }, nodes = lines } },
	}
	return {
		nodes = {
			{
				n = G.UIT.C,
				config = { align = "cm" },
				nodes = {
					{ n = G.UIT.R, config = { align = "cm", padding = 0.1 }, nodes = { board } },
					{ n = G.UIT.R, config = { align = "cm" }, nodes = { panel } },
				},
			},
		},
	}
end

local function tick()
	G.E_MANAGER:add_event(Event({
		trigger = "after",
		delay = 1,
		blockable = false,
		blocking = false,
		timer = "REAL",
		func = function()
			if not screen.active then
				return true
			end
			screen.seconds = (screen.seconds or 0) + 1
			-- Already in this match's lobby (its game is on): that is where to be.
			local current = MPAPI.get_current_lobby()
			if current and PVP._tournament_lobby and current.code == PVP._tournament_lobby.code then
				PVP.show_tournament_lobby_page()
				return true
			end
			if screen.seconds % REFRESH_SECONDS == 0 then
				load()
			else
				refresh()
			end
			tick()
			return true
		end,
	}))
end

MPAPI.on_loaded(function()
	MPAPI.Page({
		key = "pvp_tournament",
		category = "game_select",
		build = function(self)
			screen.id = self.params and self.params.id
			screen.confirm_leave = nil
			screen.el = MPAPI.ui_element(build)
			return { n = G.UIT.ROOT, config = { align = "tm", colour = G.C.CLEAR }, nodes = { { n = G.UIT.R, config = { align = "tm", padding = 0.1 }, nodes = { screen.el.node } } } }
		end,
		on_enter = function(self)
			TUI.page_enter()
			screen.active = true
			screen.seconds = 0
			screen.unlisten = PVP.Tournaments.on_change(refresh)
			load()
			tick()
		end,
		dispose = function(self)
			screen.active = false
			if screen.unlisten then
				screen.unlisten()
				screen.unlisten = nil
			end
			screen.el = nil
		end,
	})
end)

function PVP.open_tournament(id)
	MPAPI.pages.show("pvp_tournament", { id = id })
end

-- BACK: the TOURNAMENTS tab when PvP has it (ui/main_menu/tournaments.lua),
-- else the PvP main menu.
G.FUNCS.mp_pvp_tournament_screen_back = function()
	if PVP.build_tournaments_ui then
		MPAPI.pages.show("pvp_find_game", { category = "tournaments" })
	else
		MPAPI.pages.show("pvp_main_menu", {})
	end
end

-- Checking in keeps the player on (or takes them to) this screen to wait there.
G.FUNCS.mp_pvp_tournament_check_in = function(e)
	local id = e.config.ref_table and e.config.ref_table.id
	if id then
		PVP.Tournaments.check_in(id, function(err)
			if not err and MPAPI.pages.current_key() ~= "pvp_tournament" then
				PVP.open_tournament(id)
			end
		end)
	end
end

-- The screen being shown, if it is this tournament's (the banner skips it).
function PVP.tournament_screen_id()
	if MPAPI.pages.current_key() == "pvp_tournament" and screen.active then
		return screen.id
	end
	return nil
end

G.FUNCS.mp_pvp_tournament_screen_leave = function(e)
	local id = e.config.ref_table and e.config.ref_table.id
	if not id then
		return
	end
	-- The first press asks (the screen says what leaving does).
	if screen.confirm_leave ~= id then
		screen.confirm_leave = id
		if screen.el then
			screen.el:update()
		end
		return
	end
	screen.confirm_leave = nil
	local view = current()
	local running = view and view.summary and view.summary.status == "running"
	PVP.Tournaments.leave(id, function(err)
		if not err and not running then
			G.FUNCS.mp_pvp_tournament_screen_back()
			return
		end
		-- Dropped out mid-tournament: stay, and the screen says DROPPED OUT.
		if not err then
			PVP.Tournaments.refresh()
			load()
		end
		if screen.el then
			screen.el:update()
		end
	end)
end

G.FUNCS.mp_pvp_tournament_screen_stay = function()
	screen.confirm_leave = nil
	if screen.el then
		screen.el:update()
	end
end
