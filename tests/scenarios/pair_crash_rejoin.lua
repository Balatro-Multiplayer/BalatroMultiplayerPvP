-- A full game crash mid-match, then Reconnect. Run with scripts/run_crash_pair.sh,
-- not run_pair.sh: the script kills one client with SIGKILL at the crash point
-- and relaunches it as the same account. See tests/scenarios/crash_rejoin.md.
--
--   BMP_CRASH_AT     blind_select | pvp_mid | pvp_scoring | shop | timer   (default pvp_mid)
--   BMP_CRASH_ROLE   host | guest                                   (default guest)
--   BMP_CRASH_PHASE  live (first launch) | rejoin (the relaunch)    (set by the script)
--
-- Only real, recorded actions lead up to the crash (no P.jump_to_pvp): the rejoin
-- replays the server's log of this run, and an unrecorded fixture would make the
-- rebuilt run differ from the live one for reasons that are the test's, not the game's.
-- The lobby sets pvp_start_round = 1 so the ante 1 boss is the PvP blind; Small and
-- Big are skipped with the real skip button.
--
-- timer: the survivor readies for the PvP and presses the Ante timer on the victim, who
-- stays at blind select and crashes with 3 s left on its copy. Run it with a downtime
-- long enough for the timer to run out while the victim is gone (BMP_CRASH_DOWNTIME=15):
-- the life that timer costs must still be lost after the rejoin.
local P = assert(SMODS.load_file("tests/scenarios/lib/pair.lua", "MultiplayerPvP"))()
local Probe = assert(SMODS.load_file("tests/scenarios/lib/crash_probe.lua", "MultiplayerPvP"))()

local crash_at = os.getenv("BMP_CRASH_AT") or "pvp_mid"
local victim = os.getenv("BMP_CRASH_ROLE") or "guest"
local phase = os.getenv("BMP_CRASH_PHASE") or "live"
local is_victim = P.role == victim
assert(
	crash_at == "blind_select"
		or crash_at == "pvp_mid"
		or crash_at == "pvp_scoring"
		or crash_at == "shop"
		or crash_at == "timer",
	"unknown BMP_CRASH_AT " .. tostring(crash_at)
)
assert(phase == "live" or phase == "rejoin", "unknown BMP_CRASH_PHASE " .. tostring(phase))

Probe.install()
P.note(("crash scenario phase=%s crash_at=%s victim=%s"):format(phase, crash_at, victim))

local function lobby()
	return MPAPI.get_current_lobby()
end

local function find_button(box, name)
	local function walk(node)
		if not node then return nil end
		if node.config and node.config.button == name then return node end
		for _, child in ipairs(node.children or {}) do
			local found = walk(child)
			if found then return found end
		end
	end
	return box and box ~= true and walk(box.UIRoot)
end

local function any_lock()
	for _, held in pairs(G.CONTROLLER.locks or {}) do
		if held then return true end
	end
	return false
end

local function in_any(states)
	for _, name in ipairs(states) do
		if G.STATE == G.STATES[name] then return true end
	end
	return false
end

-- Match state kept outside vanilla's save (PVP.GAME) that a rejoin should bring back as it
-- was. Lives and the round come from the host, so they are left out; so is the timer.
local KEPT_FIELDS = {
	"highest_score", "highest_pvp_score", "spent_total", "real_money", "furthest_blind",
	"skips_before_pvp", "comeback_bonus", "timers_forgiven", "pizza_discards", "asteroids",
	"pincher_index", "reroll_count",
}

local function field_text(value)
	if type(value) == "table" and PVP.Score and PVP.Score.display then
		local ok, text = pcall(PVP.Score.display, value)
		if ok then return tostring(text) end
	end
	return tostring(value)
end

local function game_fields()
	local parts = {}
	for _, key in ipairs(KEPT_FIELDS) do
		local value = PVP.GAME[key]
		if key == "reroll_count" then value = PVP.GAME.stats and PVP.GAME.stats.reroll_count end
		parts[#parts + 1] = key .. "=" .. field_text(value):gsub("%s", "_")
	end
	return table.concat(parts, " ")
end

local function parse_fields(text)
	local out = {}
	for key, value in (text or ""):gmatch("(%S+)=(%S+)") do
		out[key] = value
	end
	return out
end

-- The victim stops here and waits to be killed. If the script never kills it,
-- the timeout says so instead of the run silently going on.
local function crash_here(label)
	return {
		{
			run = function()
				Probe.mark("crash_point_" .. label)
				P.note("crash point reached: " .. label)
				P.note("game before crash: " .. game_fields())
				P.put("game_before", game_fields())
				P.screenshot("before_crash")
			end,
		},
		{
			wait = 0.5,
			run = function()
				P.put("crash_now", label)
			end,
		},
		{
			until_ = function()
				return false
			end,
			timeout = 120,
		},
	}
end

-- Plays the current ante up to the end of its boss (the PvP blind): skips Small and
-- Big, readies for the boss, plays leftmost-card hands. Picks up from whatever screen
-- it starts on, so the relaunched client can resume with it. crash() (victim, live
-- phase) is asked every frame and ends the step when it says the crash point is here.
local function drive_pvp_blind(crash)
	local cards = P.role == "host" and 5 or 1
	local skipped, readied, played_at = {}, false, nil
	local played_any = false
	return {
		until_ = function()
			P.note_state()
			if crash and crash(played_any) then return true end
			if G.STATE == G.STATES.GAME_OVER then return true end
			if in_any({ "ROUND_EVAL", "SHOP" }) and G.GAME.last_blind and G.GAME.last_blind.boss then return true end
			if G.CONTROLLER.locked or any_lock() then return false end
			if G.STATE == G.STATES.BLIND_SELECT and G.blind_select_opts then
				local deck = G.GAME.blind_on_deck
				if (deck == "Small" or deck == "Big") and not skipped[deck] then
					local skip = find_button(G.blind_select_opts[deck:lower()], "skip_blind")
					if skip then
						skipped[deck] = true
						P.note("skip " .. deck)
						skip:click()
					end
				elseif deck == "Boss" and not readied then
					local opts = G.blind_select_opts.boss
					local button = opts and opts:get_UIE_by_ID("select_blind_button")
					if button and button.config.button == "mp_toggle_ready" then
						readied = true
						if not PVP.GAME.ready_blind then
							P.note("ready for the PvP blind")
							button:click()
						end
					end
				end
			elseif G.STATE == G.STATES.SELECTING_HAND then
				local left = G.GAME.current_round.hands_left
				if left > 0 and left ~= played_at and #G.hand.cards > 0 then
					played_at = left
					G.hand:unhighlight_all()
					for i = 1, math.min(cards, #G.hand.cards) do
						G.hand:add_to_highlighted(G.hand.cards[i], true)
					end
					P.note("play hand, hands_left=" .. left)
					played_any = true
					G.FUNCS.play_cards_from_highlighted()
				end
			end
			return false
		end,
		timeout = 600,
		run = function(S)
			S.check(true, P.role .. " PvP blind driven to state " .. tostring(G.STATE))
		end,
	}
end

-- Crash predicates for drive_pvp_blind.
local function crash_predicate()
	if not is_victim or phase ~= "live" then return nil end
	if crash_at == "pvp_mid" then
		-- One hand played and scored, back at hand selection, round not over.
		return function(played_any)
			return played_any
				and G.STATE == G.STATES.SELECTING_HAND
				and not G.CONTROLLER.locked
				and G.GAME.current_round.hands_left > 0
		end
	elseif crash_at == "pvp_scoring" then
		-- The first hand is mid-scoring animation.
		return function(played_any)
			return played_any and G.STATE == G.STATES.HAND_PLAYED
		end
	end
	return nil
end

-- Cash out of round eval and stop in the shop.
local function reach_shop()
	return {
		until_ = function()
			P.note_state()
			if G.STATE == G.STATES.ROUND_EVAL and not G.CONTROLLER.locked then
				for _, box in ipairs(G.I.UIBOX) do
					local button = box.get_UIE_by_ID and box:get_UIE_by_ID("cash_out_button")
					if button and button.config.button then
						button:click()
						break
					end
				end
			end
			return G.STATE == G.STATES.SHOP and not G.CONTROLLER.locked
		end,
		timeout = 60,
	}
end

-- What both sides do once the victim is back: agree after the first PvP blind,
-- play the next ante's PvP blind as ordinary post-rejoin play, agree again.
local function shared_tail(resume)
	return P.steps(
		resume or {},
		P.sync("pvp1_done", 600),
		P.snapshot("after_pvp_1"),
		{
			wait = 1,
			run = function()
				Probe.mark("after_pvp_1")
				P.screenshot("after_pvp_1")
			end,
		},
		P.next_round(),
		drive_pvp_blind(nil),
		P.sync("pvp2_done", 400),
		P.snapshot("after_pvp_2"),
		{
			wait = 1,
			run = function(S)
				Probe.mark("after_pvp_2")
				P.screenshot("after_pvp_2")
				S.check(not Probe.account_panel_live(), P.role .. " no main-menu account panel over the run (end)")
			end,
		}
	)
end

-- The surviving side's checks on what it saw of the victim.
local function survivor_checks()
	local victim_id
	local saw = { disconnected = false, reconnected = false }
	return {
		{
			until_ = function()
				victim_id = P.get("id_" .. victim)
				return victim_id ~= nil
			end,
			timeout = 30,
			run = function()
				lobby():on(MPAPI.LobbyEvent.PLAYER_DISCONNECTED, function(id)
					if id == victim_id then saw.disconnected = true end
				end)
				lobby():on(MPAPI.LobbyEvent.PLAYER_RECONNECTED, function(id)
					if id == victim_id then saw.reconnected = true end
				end)
			end,
		},
		-- Waits for the victim's relaunch to report it is live again.
		{
			until_ = function()
				P.note_state()
				return P.get("victim_live") ~= nil
			end,
			timeout = 600,
			run = function(S)
				S.check(saw.disconnected, P.role .. " saw the " .. victim .. " disconnect")
				S.check(saw.reconnected, P.role .. " saw the " .. victim .. " reconnect")
				Probe.mark("survivor_saw_victim_live")
			end,
		},
	}
end

local timer_steps
-- The timer crash. Survivor: skip to the PvP, ready, time the victim. Victim: stay at blind
-- select until 3 s are left on the timer running against it, then crash.
local function seconds_since(get_start)
	local started
	return function(seconds)
		if not get_start() then return false end
		started = started or love.timer.getTime()
		return love.timer.getTime() - started >= seconds
	end
end

timer_steps = function(survivor)
	local starting = function()
		return PVP.LOBBY.config.starting_lives
	end
	if is_victim then
		return P.steps({
			until_ = function()
				P.note_state()
				return PVP.GAME.nemesis_timer_started and PVP.GAME.timer and PVP.GAME.timer <= 3
			end,
			timeout = 180,
			run = function(S)
				S.check(true, P.role .. " is being timed (" .. string.format("%.1f", PVP.GAME.timer) .. " s left)")
			end,
		}, crash_here("timer"))
	end
	local after_live = seconds_since(function()
		return P.get("victim_live")
	end)
	return P.steps(
		drive_pvp_blind(function()
			return PVP.GAME.ready_blind
		end),
		{
			until_ = function()
				if PVP.GAME.timer_started then return true end
				if PVP.UI.cam_timer_opponent() then G.FUNCS.mp_timer_button() end
				return false
			end,
			timeout = 30,
			run = function(S)
				Probe.mark("timer_pressed")
				S.check(true, P.role .. " started the Ante timer on the " .. victim)
			end,
		},
		{
			-- Some time after the victim is back, every lives update has landed.
			until_ = function()
				return after_live(12)
			end,
			timeout = 600,
			run = function(S)
				local seen = PVP.GAME.enemy and PVP.GAME.enemy.lives
				S.check(
					seen == starting() - 1,
					("%s sees the %s lost a life to the timer that ran out while it was crashed (%s of %s)"):format(
						P.role, victim, tostring(seen), tostring(starting())
					)
				)
			end,
		},
		survivor[2]
	)
end

local function live_phase()
	local victim_steps = {}
	if is_victim and crash_at == "blind_select" then
		victim_steps = crash_here("blind_select")
	end
	local after_blind = {}
	if is_victim and (crash_at == "pvp_mid" or crash_at == "pvp_scoring") then
		after_blind = crash_here(crash_at)
	elseif is_victim and crash_at == "shop" then
		after_blind = P.steps(reach_shop(), crash_here("shop"))
	end
	-- One instance: both halves share what it saw of the victim.
	local survivor = is_victim and { {}, {} } or survivor_checks()

	return P.steps(
		P.connect(),
		P.lobby(PVP.GamemodeKey.PVP_NEMESIS, function(config)
			config.pvp_start_round = 1
			if crash_at == "timer" then
				config.timer = true
				config.timer_base_seconds = 30
				config.timer_forgiveness = 0
			end
		end),
		{
			run = function()
				P.put("id_" .. P.role, lobby().player_id)
			end,
		},
		P.sync("in_lobby"),
		P.start(),
		P.reach_blind_select(),
		{
			run = function()
				Probe.mark("blind_select_ante1")
			end,
		},
		victim_steps,
		survivor[1],
		crash_at == "timer" and timer_steps(survivor) or P.steps(
			drive_pvp_blind(crash_predicate()),
			after_blind,
			-- Only the survivor gets here: it waits for the victim to come back.
			survivor[2]
		),
		shared_tail(crash_at == "timer" and drive_pvp_blind(nil) or nil)
	)
end

-- The relaunched victim: same account, so the server still holds its seat and
-- the Reconnect prompt comes up. Click it the way a player would.
local function rejoin_phase()
	local clicked_at
	return P.steps(P.connect(), {
		until_ = function()
			return find_button(G.OVERLAY_MENU, "mpapi_reconnect_prompt_reconnect") ~= nil
		end,
		timeout = 60,
		run = function(S)
			S.check(true, P.role .. " Reconnect prompt shown after relaunch")
			Probe.mark("reconnect_prompt_shown")
		end,
	}, {
		wait = 1,
		run = function()
			P.screenshot("reconnect_prompt")
			Probe.mark("reconnect_clicked")
			clicked_at = love.timer.getTime()
			find_button(G.OVERLAY_MENU, "mpapi_reconnect_prompt_reconnect"):click()
		end,
	}, {
		-- Back in the real lobby (not the catch-up's local one), caught up, in a run.
		until_ = function()
			P.note_state()
			local l = lobby()
			return l
				and not l._local_mode
				and l.code == P.get("lobby")
				and not l._catching_up
				and G.STAGE == G.STAGES.RUN
		end,
		timeout = 400,
		run = function(S)
			S.check(true, ("%s live again %.1fs after clicking Reconnect"):format(P.role, love.timer.getTime() - clicked_at))
			Probe.mark("rejoin_live")
		end,
	}, {
		wait = 3, -- Let the handoff's own UI rebuilds land before judging the screen.
		run = function(S)
			P.screenshot("rejoin_live")
			local overlay = Probe.overlay_buttons()
			S.check(not Probe.account_panel_live(), P.role .. " no main-menu account panel over the run after rejoin")
			S.check(#overlay == 0, P.role .. " no overlay left open after rejoin (" .. table.concat(overlay, ",") .. ")")
			S.check(G.HUD ~= nil, P.role .. " run HUD present after rejoin")
			S.check(PVP.GAME.lives and PVP.GAME.lives > 0, P.role .. " has lives after rejoin: " .. tostring(PVP.GAME.lives))
			-- What the run had before the crash, against what it has now.
			local before, after = parse_fields(P.get("game_before")), parse_fields(game_fields())
			P.note("game after rejoin: " .. game_fields())
			for _, key in ipairs(KEPT_FIELDS) do
				S.check(
					before[key] == after[key],
					("%s PVP.GAME.%s kept through the rejoin (before %s, after %s)"):format(
						P.role, key, tostring(before[key]), tostring(after[key])
					)
				)
			end
			P.put("victim_live", 1)
		end,
	}, crash_at == "timer" and {
		wait = 12,
		run = function(S)
			local starting = PVP.LOBBY.config.starting_lives
			S.check(
				PVP.GAME.lives == starting - 1,
				("%s lost a life to the timer that ran out while it was crashed (lives %s of %s, timer %s)"):format(
					P.role, tostring(PVP.GAME.lives), tostring(starting), tostring(PVP.GAME.timer)
				)
			)
		end,
	} or {}, shared_tail(crash_at ~= "shop" and drive_pvp_blind(nil) or nil))
end

if phase == "rejoin" then
	return rejoin_phase()
end
return live_phase()
