-- Paint an already laid-out UIBox into a PNG without a graphics context.
-- Coordinates come from Balatro in game units; the canvas works in pixels.
local ffi = require("ffi")
local font_config = G.LANG.font
local output_dir = os.getenv("OUT")
local pixels_per_unit = tonumber(os.getenv("PX") or 70)
assert(
	pixels_per_unit and pixels_per_unit >= 1 and pixels_per_unit <= 300 and pixels_per_unit % 1 == 0,
	"PX must be an integer from 1 to 300"
)

local canvas_width = G.TILE_W * pixels_per_unit
local canvas_height = math.floor(G.TILE_H * pixels_per_unit)
local canvas, pixels

local function create_canvas()
	canvas = love.image.newImageData(canvas_width, canvas_height, "rgba8")
	pixels = ffi.cast("uint8_t*", canvas:getFFIPointer())
	for i = 0, canvas_width * canvas_height - 1 do
		pixels[i * 4] = 84
		pixels[i * 4 + 1] = 70
		pixels[i * 4 + 2] = 74
		pixels[i * 4 + 3] = 255
	end
end

local function blend_pixel(x, y, colour, alpha)
	if x < 0 or y < 0 or x >= canvas_width or y >= canvas_height or alpha <= 0 then return end
	local offset = (y * canvas_width + x) * 4
	pixels[offset] = pixels[offset] + (colour[1] * 255 - pixels[offset]) * alpha
	pixels[offset + 1] = pixels[offset + 1] + (colour[2] * 255 - pixels[offset + 1]) * alpha
	pixels[offset + 2] = pixels[offset + 2] + (colour[3] * 255 - pixels[offset + 2]) * alpha
end

local function draw_rect(x, y, w, h, colour, radius, outline)
	local scale = pixels_per_unit
	radius = math.min((radius or 0) * scale * 0.8, w * scale / 2, h * scale / 2)
	local x0, y0, x1, y1 = x * scale, y * scale, (x + w) * scale, (y + h) * scale

	-- An outline is the outer rounded rectangle minus its inset.
	local function inside(px, py, inset)
		if px < x0 + inset or py < y0 + inset or px > x1 - inset or py > y1 - inset then return false end
		local inner_radius = math.max(radius - inset, 0)
		local cx = px < x0 + radius and x0 + radius or px > x1 - radius and x1 - radius or px
		local cy = py < y0 + radius and y0 + radius or py > y1 - radius and y1 - radius or py
		return (px - cx) ^ 2 + (py - cy) ^ 2 <= math.max(inner_radius, 0.7) ^ 2 + 1e-6 or (cx == px and cy == py)
	end

	for py = math.max(0, math.floor(y0)), math.min(canvas_height - 1, math.ceil(y1)) do
		for px = math.max(0, math.floor(x0)), math.min(canvas_width - 1, math.ceil(x1)) do
			if inside(px + 0.5, py + 0.5, 0) and not (outline and inside(px + 0.5, py + 0.5, outline)) then
				blend_pixel(px, py, colour, colour[4] or 1)
			end
		end
	end
end

local SAMPLES = 3

-- Coverage is the fraction of a destination pixel covered by the glyph's ink.
-- Map a 3×3 grid back into the glyph bitmap and average its alpha values.
-- Sampling only the centre can miss thin strokes when shrinking the font.
local function sample_glyph_coverage(glyph, px, py, origin_x, origin_y, scale)
	local coverage = 0
	local stride = glyph.bytes_per_pixel
	for i = 0, SAMPLES - 1 do
		for j = 0, SAMPLES - 1 do
			local gx = math.floor((px + (i + 0.5) / SAMPLES - origin_x) / scale)
			local gy = math.floor((py + (j + 0.5) / SAMPLES - origin_y) / scale)
			if gx >= 0 and gy >= 0 and gx < glyph.width and gy < glyph.height then
				local alpha_index = (gy * glyph.width + gx) * stride + stride - 1
				coverage = coverage + glyph.pixels[alpha_index] / 255
			end
		end
	end
	return coverage / (SAMPLES * SAMPLES)
end

local function draw_glyph(glyph, pen, baseline, scale, colour, left, top, vertical)
	if glyph.width == 0 then return end
	local origin_x = pen + glyph.bearing_x * scale
	local origin_y = baseline - glyph.bearing_y * scale
	for py = math.floor(origin_y), math.ceil(origin_y + glyph.height * scale) do
		for px = math.floor(origin_x), math.ceil(origin_x + glyph.width * scale) do
			local coverage = sample_glyph_coverage(glyph, px, py, origin_x, origin_y, scale)
			-- Vertical labels start at the lower left and run upwards.
			local dx, dy = px, py
			if vertical then
				dx, dy = py, -px - 1
			end
			blend_pixel(left + dx, top + dy, colour, coverage * (colour[4] or 1))
		end
	end
end

local function draw_text(text, x, y, scale, colour, vertical_height)
	local font = font_config.FONT
	local pixel_scale = scale * font_config.FONTSCALE / G.TILESIZE * pixels_per_unit
	local pen = font_config.TEXT_OFFSET.x * pixel_scale
	local baseline = (font_config.TEXT_OFFSET.y + font.rasterizer:getAscent()) * pixel_scale
	local left = math.floor(x * pixels_per_unit)
	local top = math.floor((y + (vertical_height or 0)) * pixels_per_unit)

	for _, codepoint in utf8.codes(text) do
		local glyph = font:getGlyph(codepoint)
		if glyph then
			draw_glyph(glyph, pen, baseline, pixel_scale, colour, left, top, vertical_height)
			pen = pen + glyph.advance * pixel_scale
		end
	end
end

local function draw_element(element)
	local config = element.config
	local bounds = element.VT
	local x, y, w, h = bounds.x, bounds.y, bounds.w, bounds.h
	if element.UIT == G.UIT.T then
		if config.colour[4] > 0.01 then
			local vertical_height = config.vert and h
			if config.shadow or config.button_UIE then
				draw_text(config.text, x, y + 0.035, config.scale, { 0, 0, 0, 0.3 }, vertical_height)
			end
			draw_text(config.text, x, y, config.scale, config.colour, vertical_height)
		end
	elseif element.UIT == G.UIT.O then
		-- Generic overlays reserve an empty Moveable for a later hover tip.
		if config.id ~= "overlay_menu_infotip" then error("Unsupported UI object: " .. tostring(config.id)) end
	else
		if (config.colour[4] or 1) > 0.01 then
			if config.shadow then draw_rect(x, y + 0.07, w, h, { 0, 0, 0, 0.3 }, config.r) end
			if config.emboss then draw_rect(x, y + config.emboss, w, h, darken(config.colour, 0.3), config.r) end
			draw_rect(x, y, w, h, config.colour, config.r)
		end
		if config.outline then
			draw_rect(x, y, w, h, config.outline_colour, config.r, config.outline * pixels_per_unit / 20)
		end
	end

	for _, child in ipairs(element.children) do
		draw_element(child)
	end
end

local function layout(definition)
	return UIBox({
		definition = definition,
		config = { align = "cm", offset = { x = 0, y = 0 }, major = G.ROOM_ATTACH, bond = "Weak" },
	})
end

local function save_png(name)
	local file = assert(io.open(output_dir .. "/" .. name .. ".png", "wb"))
	assert(file:write(canvas:encode("png"):getString()))
	assert(file:close())
end

local function check_panel_bounds(name, box)
	local panel = box.UIRoot.children[1].VT
	print(name, ("panel %.2f x %.2f at %.2f,%.2f"):format(panel.w, panel.h, panel.x, panel.y))
	local tolerance = 1 / pixels_per_unit -- One pixel for rounding.
	assert(
		panel.x >= -tolerance
			and panel.y >= -tolerance
			and panel.x + panel.w <= G.TILE_W + tolerance
			and panel.y + panel.h <= G.TILE_H + tolerance,
		name .. ": panel extends outside the viewport"
	)
end

local function render(name, definition)
	create_canvas()
	local box = layout(definition)
	draw_element(box.UIRoot)

	-- Keep the evidence even when the layout fails validation.
	save_png(name)
	check_panel_bounds(name, box)
	return box
end

return render
