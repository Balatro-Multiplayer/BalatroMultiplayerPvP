-- Play helpers for pair scenarios that drive a real match with the game's own
-- buttons: skip, ready, play leftmost cards, cash out. Used by pair_net_drop.lua.
local D = {}

-- A button by its callback name anywhere inside a UIBox.
function D.find_button(box, name)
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

function D.any_lock()
	for _, held in pairs(G.CONTROLLER.locks or {}) do
		if held then return true end
	end
	return G.CONTROLLER.locked and true or false
end

function D.in_any(states)
	for _, name in ipairs(states) do
		if G.STATE == G.STATES[name] then return true end
	end
	return false
end

-- Plays one hand of the leftmost `cards` cards when hand selection is ready.
-- Returns true when it played.
local function play_leftmost(cards, state, P)
	local left = G.GAME.current_round.hands_left
	if left > 0 and left ~= state.played_at and #G.hand.cards > 0 then
		state.played_at = left
		G.hand:unhighlight_all()
		for i = 1, math.min(cards, #G.hand.cards) do
			G.hand:add_to_highlighted(G.hand.cards[i], true)
		end
		P.note("play hand, hands_left=" .. left)
		G.FUNCS.play_cards_from_highlighted()
		return true
	end
	return false
end

-- Plays the current ante up to the end of its boss (the PvP blind): skips Small
-- and Big (unless play_small, which plays Small with one-card hands, so it fails),
-- readies for the boss, plays leftmost-card hands. Picks up from blind select,
-- round eval or the shop. stop(state) is asked every frame and ends the step
-- when it returns true. Ends on GAME_OVER or after the boss's round eval.
-- opts: { stop = fn, play_small = bool, cards = n, timeout = s, label = text }
function D.drive_pvp_blind(P, opts)
	opts = opts or {}
	-- The strong side plays five cards, the other one, so the shared seed
	-- doesn't tie every PvP (BMP_STRONG_ROLE, default host).
	local strong = os.getenv("BMP_STRONG_ROLE") or "host"
	local cards = opts.cards or (P.role == strong and 5 or 1)
	local s = { skipped = {}, readied = false, played_at = nil, played_any = false, small_played = false }
	return {
		until_ = function()
			P.note_state()
			if opts.stop and opts.stop(s) then return true end
			if G.STATE == G.STATES.GAME_OVER then return true end
			-- Only this drive's own boss ends it: started from the last boss's round
			-- eval or shop, it moves on to the next ante.
			if D.in_any({ "SELECTING_HAND", "HAND_PLAYED", "DRAW_TO_HAND" }) and G.GAME.blind and G.GAME.blind.boss then
				s.boss_seen = true
			end
			if s.boss_seen and D.in_any({ "ROUND_EVAL", "SHOP" }) and G.GAME.last_blind and G.GAME.last_blind.boss then
				return true
			end
			if D.any_lock() then
				-- Say what holds a long lock, so a stalled run explains itself.
				local now = love.timer.getTime()
				s.locked_since = s.locked_since or now
				if now - s.locked_since > 10 and now - (s.lock_noted or 0) > 10 then
					s.lock_noted = now
					local held = {}
					for name, on in pairs(G.CONTROLLER.locks or {}) do
						if on then held[#held + 1] = tostring(name) end
					end
					P.note(("locked %ds: controller=%s locks=%s overlay=%s"):format(
						now - s.locked_since, tostring(G.CONTROLLER.locked), table.concat(held, ","),
						tostring(G.OVERLAY_MENU ~= nil)
					))
				end
				return false
			end
			s.locked_since = nil
			-- A pack from a skip tag: skip it, as a player in a hurry would.
			if G.pack_cards and G.pack_cards.cards and G.pack_cards.cards[1] then
				for _, box in ipairs(G.I.UIBOX) do
					local skip = D.find_button(box, "skip_booster")
					if skip then
						P.note("skip booster pack")
						skip:click()
						return false
					end
				end
				return false
			end
			if G.STATE == G.STATES.ROUND_EVAL then
				for _, box in ipairs(G.I.UIBOX) do
					local button = box.get_UIE_by_ID and box:get_UIE_by_ID("cash_out_button")
					if button and button.config.button then
						button:click()
						break
					end
				end
			elseif G.STATE == G.STATES.SHOP then
				if P.shop_settled() then
					local next_round = G.shop:get_UIE_by_ID("next_round_button")
					if next_round and next_round.config.button then next_round:click() end
				end
			elseif G.STATE == G.STATES.BLIND_SELECT and G.blind_select_opts then
				local deck = G.GAME.blind_on_deck
				if deck == "Small" and opts.play_small then
					local select = not s.small_played and D.find_button(G.blind_select_opts.small, "select_blind")
					if select then
						s.small_played = true
						P.note("select Small (to fail it)")
						select:click()
					end
				elseif (deck == "Small" or deck == "Big") and not s.skipped[deck] then
					local skip = D.find_button(G.blind_select_opts[deck:lower()], "skip_blind")
					if skip then
						s.skipped[deck] = true
						P.note("skip " .. deck)
						skip:click()
					end
				elseif deck == "Boss" and not s.readied then
					local box = G.blind_select_opts.boss
					local button = box and box:get_UIE_by_ID("select_blind_button")
					if button and button.config.button == "mp_toggle_ready" then
						s.readied = true
						if not PVP.GAME.ready_blind then
							P.note("ready for the PvP blind")
							button:click()
						end
					end
				end
			elseif G.STATE == G.STATES.SELECTING_HAND then
				-- Small, when played on purpose, gets one-card hands so it fails.
				local n = (G.GAME.blind and G.GAME.blind:get_type() == "Small") and 1 or cards
				if play_leftmost(n, s, P) then s.played_any = true end
			end
			return false
		end,
		timeout = opts.timeout or 600,
		run = function(S)
			S.check(true, P.role .. " " .. (opts.label or "drive") .. " ended in state " .. tostring(G.STATE))
		end,
	}
end

return D
