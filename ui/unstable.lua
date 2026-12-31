-- Closed Workshop playtest. MPAPI hides G.title_top.cards while our logo is active;
-- own two draggable Moveables instead of editing cards owned by other mods.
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
	lg.setColor(colour)
	lg.print(text, font, x, y, 0, scale, scale, font:getWidth(text) / 2, font:getHeight() / 2)
end

-- Cosmetic RNG only, preserving the old 1/4 gate and 499:350:150:1 pool.
local rng = love.math.newRandomGenerator(os.time())
local editions = { "foil", "holographic", "polychrome", "negative" }
local function roll()
	local n = rng:random(4000)
	if n <= 499 then return 1 end
	if n <= 849 then return 2 end
	if n <= 999 then return 3 end
	if n == 1000 then return 4 end
	return 0
end

local function tile(atlas, x, y)
	return lg.newQuad(x * atlas.px, y * atlas.py, atlas.px, atlas.py, atlas.image:getDimensions())
end

-- Native drag and popup lifecycle without gameplay Card or edition hooks.
local Ace = Moveable:extend()

function Ace:init(logo, side)
	local scale = logo.T.w / 333 * 0.66
	Moveable.init(self, 0, 0, 71 * scale, 95 * scale)
	self.parent, self.side = logo, side
	self.config.center = G.P_CENTERS.c_base
	self.states.collide.can = true
	self.states.click.can = shader ~= nil
	self.click_timeout = 0.3
	self.zoom = true
	self.CT = self.VT
	self:place()
	self:hard_set_VT()
end

function Ace:click()
	if self.dragged or G.OVERLAY_MENU then return end
	local state = self.parent.unstable
	state.rolls[self.side] = roll()
	state.reveal[self.side] = G.TIMERS.REAL
end

function Ace:place()
	local logo = self.parent
	local t = G.SETTINGS.reduced_motion and 0 or G.TIMERS.REAL - logo.unstable.start
	self.age = G.TIMERS.REAL - logo.unstable.reveal[self.side]
	local revealed = G.SETTINGS.reduced_motion or self.age >= 0
	local edition = shader and revealed and logo.unstable.rolls[self.side] or 0
	if edition ~= self.edition then
		self.edition = edition
		if self.children.h_popup then
			self:stop_hover()
			self:hover()
		end
	end
	local v = logo.VT
	local x = v.x + (166 + self.side * 143) * v.w / 333 - self.T.w / 2
	local y = v.y + (86 + 2 * math.sin(t * 1.7) * self.side) * v.h / 216 - self.T.h / 2
	-- The controller compares only press and release positions. Don't reroll
	-- when someone pulls the logo out and drags the ace back to its start.
	if not self.states.drag.is then self.dragged = false end
	if self.states.drag.is then
		if Vector_Dist(G.CONTROLLER.cursor_down.T, G.CURSOR.T) >= G.MIN_CLICK_DIST then self.dragged = true end
		self.released = nil
		-- Resist long pulls. Keep the word readable even at the edge of the screen.
		local dx, dy = (self.VT.x - x) * 333 / v.w, (self.VT.y - y) * 216 / v.h
		local resistance = 0.6 / (1 + math.sqrt(dx * dx + dy * dy) / 140)
		self.pull_x, self.pull_y = dx * resistance, dy * resistance
	elseif self.pull_x and not self.released then
		self.released = t
	end
	if G.SETTINGS.reduced_motion or (self.released and t - self.released > 0.8) then
		self.pull_x, self.pull_y, self.released = nil, nil, nil
	end
	if self.states.drag.is then return end
	self.T.x, self.T.y = x, y
	self.T.r = self.side * 0.15
end

function Ace:hover()
	if G.debug_tooltip_toggle or G.OVERLAY_MENU or (self.states.drag.is and not G.CONTROLLER.HID.touch) then return end
	self:juice_up(0.05, 0.03)
	play_sound("paper1", 1, 0.35)
	local function line(text)
		return SMODS.localize_box(loc_parse_string(text), { scale = 1 })
	end
	self.ability_UIBox_table = {
		card_type = "Default",
		name = line("{C:dark_edition}Unstable"),
		main = {
			line("{X:mult,C:white} X1.5 {} Mult"),
			line("{C:green}1 in 4{} chance to"),
			line("work as intended"),
			line("{C:inactive}Cannot be sold"),
			line("{C:inactive}(Cosmetic only)"),
			shader and line("{C:attention}Click to reroll") or nil,
		},
		badges = { editions[self.edition] },
	}
	self.config.h_popup = G.UIDEF.card_h_popup(self)
	self.config.h_popup_config = {
		major = self,
		parent = self,
		type = self.side == -1 and "cr" or "cl",
		offset = { x = -self.side * 0.2, y = 0 },
		xy_bond = "Strong",
		r_bond = "Weak",
		wh_bond = "Weak",
	}
	Node.hover(self)
end

function Ace:draw()
	local state, side, edition = self.parent.unstable, self.side, self.edition
	local base, deck = G.ASSET_ATLAS.centers, G.ASSET_ATLAS.cards_1
	if not (base and deck and base.image and deck.image) then return end
	if state.base ~= base.image or state.deck ~= deck.image then
		state.base, state.deck = base.image, deck.image
		-- Fixed vanilla atlas coordinates, independent of modded suit/rank definitions.
		state.blank = tile(base, 1, 0)
		state[-1] = tile(deck, 12, 3)
		state[1] = tile(deck, 12, 0)
	end
	local pop = not G.SETTINGS.reduced_motion and self.age >= 0 and self.age < 0.8
	lg.push("all")
	prep_draw(self, 1)
	lg.translate(self.VT.w / 2, self.VT.h / 2)
	lg.scale(self.VT.w / 71 * (1 + (pop and 0.12 * math.exp(-self.age * 7) or 0)))
	lg.setColor(ink)
	lg.rectangle("fill", -36, -44, 72, 96, 5)
	lg.setColor(side == 1 and red or blue)
	lg.rectangle("fill", -37, -49, 74, 98, 5)
	if shader then
		shader:send("edition", edition)
		shader:send("sheet", { base.image:getWidth() / base.px, base.image:getHeight() / base.py })
		lg.setShader(shader)
	end
	lg.setColor(paper)
	lg.draw(base.image, state.blank, -35.5, -47.5)
	lg.setShader()
	lg.setColor(G.C.WHITE)
	if edition == 4 then
		shader:send("edition", 5)
		lg.setShader(shader)
	end
	lg.draw(deck.image, state[side], -35.5, -47.5)
	lg.setShader()
	if pop and edition == 0 then
		label("Nope!", 0, -57, 19, ink)
		label("Nope!", 0, -59, 19, lime)
	end
	lg.pop()
	lg.pop()
	add_to_drawhash(self)
end

local function pulled_word(ace, t)
	local elapsed = ace.released and t - ace.released or 0
	local spring = math.exp(-6 * elapsed) * math.cos(20 * elapsed)
	local x, y = ace.pull_x * spring, ace.pull_y * spring
	local strain = math.min(1, math.sqrt(x * x + y * y) / 38)
	local left = ace.side == -1
	local cx, cy = left and 114 or 224, left and 49 or 94
	-- The lower word can tuck behind the event strip, but not over the tagline.
	y = math.max(23 - cy, math.min(115 - cy, y))
	if strain > 0.55 then
		local colour = left and blue or red
		shader:send("edition", -3)
		lg.setShader(shader)
		lg.draw(words[ace.side], 42, -20, 0, 0.75)
		lg.setShader()
		lg.setColor(colour)
		lg.setLineWidth(0.55)
		lg.rectangle("line", cx - 56, cy - 20, 112, 40)
		lg.line(cx, cy, cx + x, cy + y)
		label(left and "P1 / DO NOT MOVE" or "P2 / DO NOT MOVE", cx, cy - 25, 9, colour)
	end
	lg.setColor(G.C.WHITE)
	shader:send("edition", -2)
	shader:send("strain", strain * ace.side)
	lg.setShader(shader)
	-- Stretch around the word's own centre, not the centre of the shared atlas.
	local sx, sy = 0.75 + math.abs(x) * 0.003, 0.75 + math.abs(y) * 0.004
	lg.draw(words[ace.side], cx + x, cy + y, -ace.side * y * 0.004, sx, sy, (cx - 42) / 0.75, (cy + 20) / 0.75)
	lg.setShader()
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
		shader:send("detached", { state.aces[1].pull_x and 1 or 0, state.aces[2].pull_x and 1 or 0 })
		shader:send("edition", -1)
		shader:send("sheet", { 1, 1 })
		lg.setShader(shader)
	end
	lg.setColor(G.C.WHITE)
	lg.draw(sprite.atlas.image, sprite.sprite, 42, -20, 0, 0.75)
	lg.setShader()
	if shader then
		for _, ace in ipairs(state.aces) do
			if ace.pull_x then pulled_word(ace, t) end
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
			rolls = { [-1] = roll(), [1] = roll() },
			reveal = { [-1] = start + 2, [1] = start + 3 },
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
				state.aces = { Ace(logo, -1), Ace(logo, 1) }
				-- Node:remove cascades to children when MPAPI swaps the title.
				logo.children.spade, logo.children.heart = state.aces[1], state.aces[2]
			else
				for _, ace in ipairs(state.aces) do
					ace:place()
				end
			end
		elseif state.aces then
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
