local D = os.getenv("DUMP") .. "/"
local R = os.getenv("GAME") .. "/Resources/Balatro/"
local M = os.getenv("PVP_DIR") .. "/"
local utf8 = require("utf8")
local ffi = require("ffi")
io.stdout:setvbuf("no")
local function rd(p)
	local f = assert(io.open(p, "rb"), p)
	local s = f:read("*a")
	f:close()
	return s
end
local function load_(p)
	local s = rd(p):gsub("^=%[[^\n]*\n", "")
	local f = assert(loadstring(s, "@" .. p))
	return f()
end
-- fonts --------------------------------------------------------------
local function font(path, size)
	local r = love.font.newRasterizer(love.filesystem.newFileData(rd(path), path), size)
	local f = { r = r, g = {} }
	function f:gl(c)
		local g = self.g[c]
		if g == nil then
			if not r:hasGlyphs(utf8.char(c)) then
				io.stderr:write(("Missing m6x11plus glyph: U+%04X (%s)\n"):format(c, utf8.char(c)))
			end
			local ok, x = pcall(r.getGlyphData, r, c)
			if ok then
				local w, h = x:getDimensions()
				local bx, by = x:getBearing()
				g = {
					d = x, -- Keep the glyph alive while its raw pointer is cached.
					p = ffi.cast("uint8_t*", x:getFFIPointer()),
					n = w * h > 0 and x:getSize() / (w * h) or 1,
					w = w,
					h = h,
					bx = bx,
					by = by,
					adv = x:getAdvance(),
				}
			else
				g = false
			end
			self.g[c] = g
		end
		return g
	end
	function f:getWidth(t)
		local w = 0
		for _, c in utf8.codes(tostring(t)) do
			local g = self:gl(c)
			if g then w = w + g.adv end
		end
		return w
	end
	function f:getHeight()
		return r:getHeight()
	end
	return f
end
-- globals ------------------------------------------------------------
love.graphics = setmetatable({
	newText = function(f, t)
		return { set = function() end }
	end,
}, {
	__index = function()
		return function() end
	end,
})
SMODS = setmetatable({
	Mods = {},
	merge_defaults = function(a, b)
		for k, v in pairs(b or {}) do
			if a[k] == nil then a[k] = v end
		end
		return a
	end,
}, {
	__index = function()
		return function() end
	end,
})
Object = nil
load_(R .. "engine/object.lua")
G = {
	TILESIZE = 20,
	TILESCALE = 3.65,
	TILE_W = 20,
	TILE_H = 11.5,
	CARD_W = 2.4 * 35 / 41,
	CARD_H = 2.4 * 47 / 41,
	FRAMES = { DRAW = 1, MOVE = 1 },
	TIMERS = { REAL = 0, TOTAL = 0, UPTIME = 0 },
	SETTINGS = { reduced_motion = true, GRAPHICS = { shadows = "On" }, paused = true },
	I = setmetatable({}, {
		__index = function(t, k)
			t[k] = {}
			return t[k]
		end,
	}),
	ARGS = {},
	FUNCS = {},
	UIDEF = {},
	STATES = {},
	STAGES = {},
	E_MANAGER = { add_event = function() end },
	GAME = {},
	real_dt = 0.01,
	exp_times = { xy = 0, scale = 0, r = 0, max_vel = 1 },
	ID = 1,
	P_CENTERS = {},
	ASSET_ATLAS = {},
	NO_MOD_CURSOR_STACK = true,
	CONTROLLER = setmetatable(
		{ locks = {}, focused = {}, hovering = {}, dragging = {}, cursor_down = {}, HID = {}, collision_list = {} },
		{
			__index = function()
				return function() end
			end,
		}
	),
	DRAW_HASH = {},
	MOVEABLES = {},
	STAGE_OBJECTS = { {} },
	STAGE = 1,
}
G.HIGHLIGHT_H = 0.2 * G.CARD_H
local g = rd(D .. "globals.lua") -- colours & UIT straight from the game
HEX = function(hex)
	if #hex <= 6 then hex = hex .. "FF" end
	local _, _, r, gg, b, a = hex:find("(%x%x)(%x%x)(%x%x)(%x%x)")
	return { tonumber(r, 16) / 255, tonumber(gg, 16) / 255, tonumber(b, 16) / 255, tonumber(a, 16) / 255 }
end
local cs = g:match("self%.C = (%b{})")
G.C = assert(loadstring("return " .. cs))()
local us = g:match("self%.UIT = (%b{})")
G.UIT = assert(loadstring("return " .. us))()
G.C.UI = G.C.UI or {}
for _, f in ipairs({ "node", "moveable", "sprite", "ui", "text" }) do
	load_(D .. "engine/" .. f .. ".lua")
end
load_(D .. "functions/misc_functions.lua")
-- Avoid running unrelated mods' top-level patches in the Lovely dump.
local function load_functions(file, signatures)
	local source = rd(D .. "functions/" .. file .. ".lua")
	for _, signature in ipairs(signatures) do
		local start = assert(source:find("\n" .. signature, 1, true), "Cannot find " .. signature)
		local stop = assert(source:find("\nend", start, true))
		assert(loadstring(source:sub(start, stop + 3), signature))()
	end
end
load_functions("UI_definitions", {
	"function create_UIBox_generic_options(",
	"function create_option_cycle(",
	"function create_toggle(",
	"function UIBox_button(",
	"function create_text_input(",
})
load_(D .. "cardarea.lua")
format_ui_value = tostring
function utf8.chars(str)
	local t = {}
	for _, c in utf8.codes(str) do
		t[#t + 1] = utf8.char(c)
	end
	return ipairs(t)
end
_G.utf8 = utf8
play_sound = function() end
add_to_drawhash = function() end
G.ROOM = Moveable({ T = { x = 0, y = 0, w = 20, h = 11.5 } })
G.ROOM.jiggle = 0
G.ROOM_ATTACH = Moveable({ T = { x = 0, y = 0, w = 20, h = 11.5 } })
local F = {
	file = "m6x11plus",
	TEXT_HEIGHT_SCALE = 0.83,
	TEXT_OFFSET = { x = 10, y = -20 },
	FONTSCALE = 0.1,
	squish = 1,
	DESCSCALE = 1,
}
F.FONT = font(R .. "resources/fonts/m6x11plus.ttf", 200)
G.LANG = { font = F }
return { dump = D, resources = R, mod = M, read = rd, load_functions = load_functions }
