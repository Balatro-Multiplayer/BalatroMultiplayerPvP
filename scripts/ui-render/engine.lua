-- Boot enough of Balatro to let its own layout engine construct UIBoxes.
-- The game decides where things go. The compositor decides how to draw them.
local dump = os.getenv("DUMP") .. "/"
local resources = os.getenv("GAME") .. "/Resources/Balatro/"
local mod = os.getenv("PVP_DIR") .. "/"
local utf8 = require("utf8")
local ffi = require("ffi")
io.stdout:setvbuf("no")

local function read_file(path)
	local file = assert(io.open(path, "rb"), path)
	local contents = file:read("*a")
	file:close()
	return contents
end

local function load_game_file(path)
	local source = read_file(path):gsub("^=%[[^\n]*\n", "")
	return assert(loadstring(source, "@" .. path))()
end

local function read_glyph(rasterizer, codepoint)
	local character = utf8.char(codepoint)
	if not rasterizer:hasGlyphs(character) then
		io.stderr:write(("Missing m6x11plus glyph: U+%04X (%s)\n"):format(codepoint, character))
	end
	local ok, data = pcall(rasterizer.getGlyphData, rasterizer, codepoint)
	if not ok then return false end

	local width, height = data:getDimensions()
	local bearing_x, bearing_y = data:getBearing()
	return {
		data = data, -- Owns the memory referenced by pixels.
		pixels = ffi.cast("uint8_t*", data:getFFIPointer()),
		bytes_per_pixel = width * height > 0 and data:getSize() / (width * height) or 1,
		width = width,
		height = height,
		bearing_x = bearing_x,
		bearing_y = bearing_y,
		advance = data:getAdvance(),
	}
end

-- Balatro measures text through love.graphics.Font. With graphics disabled,
-- use the CPU rasterizer for both layout metrics and the compositor's glyphs.
local function create_headless_font(path, size)
	local rasterizer = love.font.newRasterizer(love.filesystem.newFileData(read_file(path), path), size)
	local font = { rasterizer = rasterizer, glyphs = {} }

	function font:getGlyph(codepoint)
		if self.glyphs[codepoint] == nil then self.glyphs[codepoint] = read_glyph(rasterizer, codepoint) end
		return self.glyphs[codepoint]
	end

	function font:getWidth(text)
		local width = 0
		for _, codepoint in utf8.codes(tostring(text)) do
			local glyph = self:getGlyph(codepoint)
			if glyph then width = width + glyph.advance end
		end
		return width
	end

	function font:getHeight()
		return rasterizer:getHeight()
	end

	return font
end

local function install_headless_stubs()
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
end

local function load_game_object()
	Object = nil
	load_game_file(resources .. "engine/object.lua")
end

local function initialise_game_state()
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
end

-- Read just the tables used for layout without executing the game's startup.
local function extract_table(source, name)
	local literal = assert(source:match("self%." .. name .. " = (%b{})"), "Missing G." .. name .. " in globals.lua")
	return assert(loadstring("return " .. literal))()
end

local function load_ui_constants()
	local globals = read_file(dump .. "globals.lua")
	HEX = function(hex)
		if #hex <= 6 then hex = hex .. "FF" end
		local red, green, blue, alpha = hex:match("(%x%x)(%x%x)(%x%x)(%x%x)")
		return {
			tonumber(red, 16) / 255,
			tonumber(green, 16) / 255,
			tonumber(blue, 16) / 255,
			tonumber(alpha, 16) / 255,
		}
	end
	G.C = extract_table(globals, "C")
	G.UIT = extract_table(globals, "UIT")
	G.C.UI = G.C.UI or {}
end

-- Avoid running unrelated mods' top-level patches in the Lovely dump.
local function load_functions(file, signatures)
	local source = read_file(dump .. "functions/" .. file .. ".lua")
	for _, signature in ipairs(signatures) do
		local start = assert(source:find("\n" .. signature, 1, true), "Cannot find " .. signature)
		local stop = assert(source:find("\nend", start, true))
		assert(loadstring(source:sub(start, stop + 3), signature))()
	end
end

local function load_layout_engine()
	for _, module in ipairs({ "node", "moveable", "sprite", "ui", "text" }) do
		load_game_file(dump .. "engine/" .. module .. ".lua")
	end
	load_game_file(dump .. "functions/misc_functions.lua")
	load_functions("UI_definitions", {
		"function create_UIBox_generic_options(",
		"function UIBox_button(",
		"function create_text_input(",
	})
	format_ui_value = tostring
	function utf8.chars(str)
		local characters = {}
		for _, codepoint in utf8.codes(str) do
			characters[#characters + 1] = utf8.char(codepoint)
		end
		return ipairs(characters)
	end
	_G.utf8 = utf8
	play_sound = function() end
	add_to_drawhash = function() end
end

local function initialise_room()
	G.ROOM = Moveable({ T = { x = 0, y = 0, w = 20, h = 11.5 } })
	G.ROOM.jiggle = 0
	G.ROOM_ATTACH = Moveable({ T = { x = 0, y = 0, w = 20, h = 11.5 } })
end

local function initialise_font()
	local font_config = {
		file = "m6x11plus",
		TEXT_HEIGHT_SCALE = 0.83,
		TEXT_OFFSET = { x = 10, y = -20 },
		FONTSCALE = 0.1,
		squish = 1,
		DESCSCALE = 1,
	}
	font_config.FONT = create_headless_font(resources .. "resources/fonts/m6x11plus.ttf", 200)
	G.LANG = { font = font_config }
end

local function boot()
	install_headless_stubs()
	load_game_object()
	initialise_game_state()
	load_ui_constants()
	load_layout_engine()
	initialise_room()
	initialise_font()

	return { resources = resources, mod = mod, load_functions = load_functions }
end

return boot()
