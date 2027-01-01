-- Closed Workshop playtest. MPAPI hides G.title_top.cards while our logo is active;
-- own two standalone Cards instead of editing cards owned by other mods.
if PVP.ENV.workshop_playtest ~= true then return end

local lg = love.graphics
local ink, paper = HEX("11212B"), HEX("FFF6DD")
local red, blue, lime = HEX("FF5266"), HEX("42E5FA"), HEX("DAFF69")
local comments = {
	"TODO: replace temporary logo",
	"Loaded 2 of 1 players",
	"All tests passed (0/0)",
	"MULTIPLAYER_FINAL_v2_REAL_FINAL.lua",
	"Thank you for agreeing to this",
}

local source = NFS.read(PVP.path .. "/assets/unstable.fs")
local ok, shader = pcall(lg.newShader, source)
local words = {}
if not ok then
	sendWarnMessage("Unstable shader unavailable: " .. tostring(shader), "MULTIPLAYER")
	shader = nil
else
	-- The original two word layers are also exact masks for the flattened title.
	for side, name in pairs({ [-1] = "left", [1] = "right" }) do
		local file = "pvp_title_base_" .. name .. ".png"
		local bytes = NFS.read(PVP.path .. "/assets/1x/" .. file)
		words[side] = lg.newImage(love.filesystem.newFileData(bytes, file))
		words[side]:setFilter("nearest", "nearest")
		shader:send(name .. "_word", words[side])
	end
end

local function label(text, x, y, height, colour)
	local font = G.FONTS[1].FONT
	local scale = height / font:getHeight()
	if colour then lg.setColor(colour) end
	lg.print(text, font, x, y, 0, scale, scale, font:getWidth(text) / 2, font:getHeight() / 2)
end

-- Cosmetic RNG only, preserving the old 1/4 gate and 499:350:150:1 pool.
local rng = love.math.newRandomGenerator(os.time())
local function roll()
	local n = rng:random(4000)
	if n <= 499 then return "e_foil" end
	if n <= 849 then return "e_holo" end
	if n <= 999 then return "e_polychrome" end
	if n == 1000 then return "e_negative" end
	return false
end

local function nope(card)
	attention_text({
		text = localize("k_nope_ex"),
		scale = 0.8,
		hold = 0.8,
		major = card,
		backdrop_colour = G.C.SECONDARY_SET.Tarot,
		align = "cm",
		silent = true,
	})
	card:juice_up(0.3, 0.5)
	play_sound("tarot2", 1, 0.4)
	G.E_MANAGER:add_event(Event({
		trigger = "after",
		delay = 0.06 * G.SETTINGS.GAMESPEED,
		blockable = false,
		blocking = false,
		func = function()
			if not card.removed then play_sound("tarot2", 0.76, 0.4) end
			return true
		end,
	}))
end

local function reroll(card)
	local edition = roll()
	card.parent.unstable.idle = nil
	card.parent.unstable.rolls[card.side] = edition
	card:set_edition(edition or nil, true, not edition or G.SETTINGS.reduced_motion)
	if not edition and not G.SETTINGS.reduced_motion then nope(card) end
	if card.children.h_popup then
		card:stop_hover()
		card:hover()
	end
end

local function spring(elapsed)
	return math.exp(-6 * elapsed) * math.cos(20 * elapsed)
end

-- Track the elastic target every frame. Only the word samples that motion at a
-- lower rate; its registration marks and fading impressions run on real time.
local function pull(card, dx, dy, t, dt)
	local distance = math.sqrt(dx * dx + dy * dy)
	local strain = math.min(1, distance / 175)
	local resistance = 0.6 / (1 + distance / 140)
	local p = card.pull or { x = 0, y = 0, live_x = 0, live_y = 0, clock = t - dt, frame = t, phase = 0, trail = {} }
	card.pull = p
	if p.released then
		local scale = spring(t - p.released)
		p.x, p.y = p.x * scale, p.y * scale
		p.live_x, p.live_y = p.x, p.y
		p.released, p.trail = nil, {}
	end
	p.clock = p.clock + dt * (1 - 0.88 * strain)
	local follow = 1 - math.exp(-dt / (0.02 + 0.12 * strain))
	p.live_x = p.live_x + (dx * resistance - p.live_x) * follow
	p.live_y = p.live_y + (dy * resistance - p.live_y) * follow

	-- Give even a sudden yank a few frames of immediate feedback before stalling.
	local travel = p.live_x ^ 2 + p.live_y ^ 2
	if travel > 14 ^ 2 and distance >= 55 then
		local fps = distance >= 165 and 2 or distance >= 105 and 6 or 15
		p.phase = p.phase + dt * fps
		if p.phase < 1 - 1e-8 then return end
		p.phase = math.max(1, p.phase) % 1
		if (p.live_x - p.x) ^ 2 + (p.live_y - p.y) ^ 2 > 4 then
			local echo = #p.trail == 3 and table.remove(p.trail, 1) or {}
			echo.x, echo.y, echo.time, echo.life = p.x, p.y, t, 0.2 + 2 / fps
			table.insert(p.trail, echo)
		end
	else
		p.phase = 0
	end
	p.x, p.y, p.frame = p.live_x, p.live_y, p.clock
end

local function place(self, dt)
	local logo = self.parent
	local t = G.SETTINGS.reduced_motion and 0 or G.TIMERS.REAL - logo.unstable.start
	local v = logo.VT
	local x = v.x + (166 + self.side * 143) * v.w / 333 - self.T.w / 2
	local y = v.y + (86 + 2 * math.sin(t * 1.7) * self.side) * v.h / 216 - self.T.h / 2
	-- The controller compares only press and release positions. Don't reroll
	-- when someone pulls the logo out and drags the ace back to its start.
	if self.states.drag.is then
		if Vector_Dist(G.CONTROLLER.cursor_down.T, G.CURSOR.T) >= G.MIN_CLICK_DIST then self.dragged = true end
	else
		self.dragged = false
	end
	if G.SETTINGS.reduced_motion then
		self.pull = nil
	elseif self.states.drag.is and self.dragged then
		pull(self, (self.VT.x - x) * 333 / v.w, (self.VT.y - y) * 216 / v.h, t, dt)
	elseif self.pull then
		self.pull.released = self.pull.released or t
		if t - self.pull.released > 0.8 then self.pull = nil end
	end
	if self.states.drag.is then return end
	self.T.x, self.T.y = x, y
	self.T.r = self.side * 0.15
end

local function unstable_tooltip(self)
	local function line(text)
		return SMODS.localize_box(loc_parse_string(text), { scale = 1 })
	end
	local badge = self.edition and self.edition.type
	return {
		card_type = "Default",
		name = line("{C:dark_edition}Unstable"),
		main = {
			line("{X:mult,C:white} X1.5 {} Mult"),
			line("{C:green}1 in 4{} chance to"),
			line("work as intended"),
			line("{C:inactive}Cannot be sold"),
			line("{C:inactive}(Cosmetic only)"),
		},
		badges = { badge == "holo" and "holographic" or badge },
	}
end

local function align_tooltip(self)
	return {
		major = self,
		parent = self,
		type = self.side == -1 and "cr" or "cl",
		offset = { x = -self.side * 0.2, y = 0 },
		xy_bond = "Strong",
		r_bond = "Weak",
		wh_bond = "Weak",
	}
end

local function make_ace(logo, side)
	local scale = logo.T.w / 333 * 0.66
	local front = side == -1 and G.P_CARDS.S_A or G.P_CARDS.H_A
	local card = Card(0, 0, 71 * scale, 95 * scale, front, G.P_CENTERS.c_base)
	card.parent, card.side = logo, side
	card.generate_UIBox_ability_table = unstable_tooltip
	card.align_h_popup = align_tooltip
	function card:click()
		if not self.dragged and not G.OVERLAY_MENU then reroll(self) end
	end
	place(card, 0)
	card:hard_set_VT()
	local edition = logo.unstable.rolls[side]
	if edition then card:set_edition(edition, true, true) end
	return card
end

local function materialize(card)
	if G.SETTINGS.reduced_motion then
		card.states.visible = true
		return
	end
	card:start_materialize({ G.C.WHITE, card.side == -1 and blue or red }, true, 1.2)
	play_sound("whoosh1", 0.3 + rng:random() * 0.1, 0.2)
	play_sound("crumple" .. rng:random(5), 0.6 + rng:random() * 0.2, 0.35)
end

local function update_aces(state, dt)
	local left, right = unpack(state.aces)
	place(left, dt)
	place(right, dt)
	local controller = G.CONTROLLER
	if G.OVERLAY_MENU or not left.parent.states.visible or controller.dragging.target then
		state.idle = nil
		return
	end

	-- Advance only on the visible menu. Never queue up missed beats behind an overlay.
	local reduced = G.SETTINGS.reduced_motion
	if not left.states.visible then materialize(left) end
	if not right.states.visible then
		state.deal = state.deal - dt
		if reduced or state.deal <= 0 then materialize(right) end
	end
	if state.rolls[-1] == nil or state.rolls[1] == nil then
		state.beat = state.beat - dt
		if reduced or state.beat <= 0 then
			reroll(state.rolls[-1] == nil and left or right)
			state.beat = 0.7 + rng:random() * 0.6
		end
		return
	end

	if left.edition and right.edition then return end
	local cursor = G.CURSOR.T
	local moved = cursor.x ~= state.x or cursor.y ~= state.y or controller.cursor_down.time ~= state.press
	state.x, state.y, state.press = cursor.x, cursor.y, controller.cursor_down.time
	if moved or next(controller.held_keys) or next(controller.held_buttons) then
		state.idle = nil
		return
	end
	state.idle = (state.idle or 25 + rng:random() * 30) - dt
	if state.idle <= 0 then
		local choose_left = right.edition or (not left.edition and rng:random(2) == 1)
		reroll(choose_left and left or right)
	end
end

-- Stretch every impression about the same pivot as the word, not the shared atlas.
local function draw_word(side, cx, cy, x, y)
	local sx, sy = 0.75 + math.abs(x) * 0.003, 0.75 + math.abs(y) * 0.004
	lg.draw(words[side], cx + x, cy + y, -side * y * 0.004, sx, sy, (cx - 42) / 0.75, (cy + 20) / 0.75)
end

local function pulled_word(ace, t)
	local p = ace.pull
	local elapsed = p.released and t - p.released or 0
	local scale = spring(elapsed)
	local x, y = p.x * scale, p.y * scale
	local strain = math.min(1, math.sqrt(x * x + y * y) / 38)
	local left = ace.side == -1
	local cx, cy = left and 114 or 224, left and 49 or 94
	local colour = left and blue or red
	-- Leave room for the corners above the event strip, even on a vertical pull.
	local top, bottom = 23 - cy, 102 - cy
	y = math.max(top, math.min(bottom, y))
	local live_x = p.live_x * scale
	local live_y = math.max(top, math.min(bottom, p.live_y * scale))
	local travel = math.sqrt(p.live_x ^ 2 + p.live_y ^ 2)
	local guide = math.min(1, math.max(0, (travel - 13) / 12)) * math.exp(-12 * elapsed)
	if guide > 0 then
		shader:send("layer", 2)
		lg.setShader(shader)
		lg.setColor(1, 1, 1, guide)
		lg.draw(words[ace.side], 42, -20, 0, 0.75)
		lg.setShader()
		lg.setColor(colour[1], colour[2], colour[3], guide)
		lg.setLineWidth(0.55)
		lg.rectangle("line", cx - 56, cy - 20, 112, 40)
		lg.line(cx, cy, cx + live_x, cy + live_y)
		label(left and "P1 / DO NOT MOVE" or "P2 / DO NOT MOVE", cx, cy - 25, 9)
	end

	-- On release, reel the old frames into the rebounding word rather than
	-- leaving a trail in mid-air. No canvases or copies of the screen.
	local spread = math.max(0, 1 - elapsed / 0.26) ^ 2
	if spread > 0 and #p.trail > 0 then
		shader:send("layer", 3)
		lg.setShader(shader)
		for _, echo in ipairs(p.trail) do
			local fade = 1 - (t - echo.time) / echo.life
			if fade > 0 then
				local ey = math.max(top, math.min(bottom, echo.y))
				lg.setColor(colour[1], colour[2], colour[3], fade * spread)
				draw_word(ace.side, cx, cy, x + (echo.x - x) * spread, y + (ey - y) * spread)
			end
		end
		lg.setShader()
	end
	lg.setColor(G.C.WHITE)
	shader:send("layer", 1)
	-- Fast-forward on release, bounding playback speed even after a very long hold.
	shader:send("clock_s", math.min(t, p.frame + elapsed * 3))
	shader:send("strain", strain * ace.side)
	lg.setShader(shader)
	draw_word(ace.side, cx, cy, x, y)
	lg.setShader()

	-- The live corners keep tracking the card even between two frozen frames.
	if guide > 0 then
		lg.setColor(colour[1], colour[2], colour[3], guide)
		lg.setLineWidth(0.9)
		for i = -1, 1, 2 do
			for j = -1, 1, 2 do
				local tx = cx + live_x + i * (59 + math.abs(live_x) * 0.22)
				local ty = cy + live_y + j * (22 + math.abs(live_y) * 0.1)
				lg.line(tx - i * 5, ty, tx, ty, tx, ty - j * 4)
			end
		end
	end
end

local function title(sprite, state)
	local reduced = G.SETTINGS.reduced_motion
	local t = reduced and 0 or G.TIMERS.REAL - state.start
	local phase = t % 13
	local drift = 0
	if not reduced and phase < 1.2 then
		-- Overshoot, stall on the wrong frame, then reconcile.
		drift = phase < 0.35 and 0.08 - phase * 0.29 or phase < 0.65 and -0.021 or 0.012 * (1.2 - phase)
	end
	prep_draw(sprite, 1)
	lg.scale(sprite.VT.w / 333, sprite.VT.h / 216)
	-- Registration marks left behind by the "temporary" title.
	for _, x in ipairs({ 52, 280 }) do
		for _, y in ipairs({ 25, 115 }) do
			lg.setColor(0.75, 1, 0.97, 0.42 + math.abs(drift) * 7)
			lg.rectangle("fill", x - 3, y, 7, 0.6)
			lg.rectangle("fill", x, y - 3, 0.6, 7)
		end
	end
	if shader then
		shader:send("clock_s", t)
		shader:send("drift", drift)
		shader:send("detached", { state.aces[1].pull and 1 or 0, state.aces[2].pull and 1 or 0 })
		shader:send("layer", 0)
		lg.setShader(shader)
	end
	lg.setColor(G.C.WHITE)
	lg.draw(sprite.atlas.image, sprite.sprite, 42, -20, 0, 0.75)
	lg.setShader()
	if shader then
		for _, ace in ipairs(state.aces) do
			if ace.pull then pulled_word(ace, t) end
		end
	end
	lg.setColor(ink)
	lg.rectangle("fill", 49, 120, 234, 25, 3)
	lg.setColor(lime)
	lg.rectangle("fill", 51, 122, 85, 20, 2)
	label("UNSTABLE", 93 + 1 + drift * 70, 132, 19, red)
	label("UNSTABLE", 93 - 1 - drift * 70, 132, 19, blue)
	label("UNSTABLE", 93, 132, 19, ink)
	label("WORKSHOP PLAYTEST #1", 209, 132, 14, paper)
	local subtitle = "Your experience may differ from your opponent's."
	label(subtitle, 166, 154, 11, ink)
	label(subtitle, 166, 153, 11, paper)
	local note = comments[1 + math.floor(t / 9) % #comments]
	label(note, 166, 169, 9, ink)
	label(note, 166, 168, 9, blue)
	lg.pop()
	-- Game:draw renders the dragged target last, above the rest of the menu.
	for _, ace in ipairs(state.aces) do
		if G.CONTROLLER.dragging.target ~= ace then ace:draw() end
	end
end

local function stamp(y, state)
	lg.scale(G.TILESCALE * G.TILESIZE)
	if state and not G.SETTINGS.reduced_motion then
		local lobby = MPAPI.get_current_lobby()
		local paired = lobby and #lobby:get_players() >= 2
		if paired and not state.paired then state.sync = G.TIMERS.REAL end
		state.paired = paired
		local elapsed = G.TIMERS.REAL - (state.sync or state.start)
		local offset = math.min(1, math.max(0, elapsed - 2)) * (0.03 + 0.025 * math.sin(elapsed * 2))
		label("CLOSED PLAYTEST / 01", G.TILE_W / 2 - offset, y, 0.24, red)
		label("CLOSED PLAYTEST / 01", G.TILE_W / 2 + offset, y, 0.24, blue)
	end
	label("CLOSED PLAYTEST / 01", G.TILE_W / 2, y + 0.025, 0.24, ink)
	label("CLOSED PLAYTEST / 01", G.TILE_W / 2, y, 0.24, lime)
end

-- Hook only the current instances. The API replaces the sprite on focus changes.
local update = Game.update
function Game:update(dt)
	update(self, dt)
	local logo = G.SPLASH_LOGO
	if logo and logo._mpapi_title == "mp_pvp_title" and not logo.unstable then
		local start = G.TIMERS.REAL
		local state = {
			start = start,
			rolls = {}, -- nil until rolled; false remembers a miss across page changes.
			beat = 1.8 + rng:random() * 0.6,
		}
		logo.unstable = state
		local draw = logo.draw
		function logo:draw()
			if not self.states.visible then return end
			lg.push("all")
			local page = MPAPI.pages.current_key()
			if page == "pvp_main_menu" and state.aces then
				title(self, state)
			else
				draw(self)
			end
			stamp(0.23, page == "pvp_lobby" and state)
			lg.pop()
		end
	end
	if logo and logo.unstable then
		local state = logo.unstable
		if MPAPI.pages.current_key() == "pvp_main_menu" then
			if not state.aces then
				state.aces = { make_ace(logo, -1), make_ace(logo, 1) }
				-- Node:remove cascades to children when MPAPI swaps the title.
				logo.children.spade, logo.children.heart = state.aces[1], state.aces[2]
				if not state.deal then
					state.deal = 0.25 + rng:random() * 0.15
					state.aces[1].states.visible = false
					state.aces[2].states.visible = false
				end
			end
			update_aces(state, dt)
		elseif state.aces then
			state.idle = nil
			for _, ace in ipairs(state.aces) do
				ace:remove()
			end
			logo.children.spade, logo.children.heart, state.aces = nil, nil, nil
		end
	end
	local hud = G.HUD
	if hud and not hud.unstable and MPAPI.is_active(PVP.id) then
		hud.unstable = true
		local draw = hud.draw
		function hud:draw(...)
			draw(self, ...)
			if self.states.visible and not G.OVERLAY_MENU then
				lg.push("all")
				stamp(G.TILE_H - 0.17)
				lg.pop()
			end
		end
	end
end
