-- compositor ---------------------------------------------------------
local ffi = require("ffi")
local F = G.LANG.font
local OUT = os.getenv("OUT")
local S = tonumber(os.getenv("PX") or 70)
assert(S and S >= 1 and S <= 300 and S % 1 == 0, "PX must be an integer from 1 to 300")
local W, H = G.TILE_W * S, math.floor(G.TILE_H * S)
local cv, buf
local function put(x, y, c, a)
	if x < 0 or y < 0 or x >= W or y >= H or a <= 0 then return end
	local o = (y * W + x) * 4
	buf[o] = buf[o] + (c[1] * 255 - buf[o]) * a
	buf[o + 1] = buf[o + 1] + (c[2] * 255 - buf[o + 1]) * a
	buf[o + 2] = buf[o + 2] + (c[3] * 255 - buf[o + 2]) * a
end
local function rect(x, y, w, h, c, r, line)
	r = math.min((r or 0) * S * 0.8, w * S / 2, h * S / 2)
	local x0, y0, x1, y1 = x * S, y * S, (x + w) * S, (y + h) * S
	local a = c[4] or 1
	local function inside(px, py, i)
		if px < x0 + i or py < y0 + i or px > x1 - i or py > y1 - i then return false end
		local rr = math.max(r - i, 0)
		local cx = px < x0 + r and x0 + r or px > x1 - r and x1 - r or px
		local cy = py < y0 + r and y0 + r or py > y1 - r and y1 - r or py
		return (px - cx) ^ 2 + (py - cy) ^ 2 <= math.max(rr, 0.7) ^ 2 + 1e-6 or (cx == px and cy == py)
	end
	for py = math.max(0, math.floor(y0)), math.min(H - 1, math.ceil(y1)) do
		for px = math.max(0, math.floor(x0)), math.min(W - 1, math.ceil(x1)) do
			if inside(px + 0.5, py + 0.5, 0) and not (line and inside(px + 0.5, py + 0.5, line)) then
				put(px, py, c, a)
			end
		end
	end
end
local function text(f, str, x, y, sc, c, verticalHeight)
	local k = sc * F.FONTSCALE / G.TILESIZE * S
	local pen = F.TEXT_OFFSET.x * k
	local base = (F.TEXT_OFFSET.y + f.r:getAscent()) * k
	local left, top = math.floor(x * S), math.floor((y + (verticalHeight or 0)) * S)
	for _, cp in utf8.codes(str) do
		local gd = f:gl(cp)
		if gd then
			local bw, bh, bx, by = gd.w, gd.h, gd.bx, gd.by
			local gp, gn = gd.p, gd.n
			if bw > 0 then
				local X0, Y0 = pen + bx * k, base - by * k
				for py = math.floor(Y0), math.ceil(Y0 + bh * k) do
					for px = math.floor(X0), math.ceil(X0 + bw * k) do
						local s = 0
						for i = 0, 2 do
							for j = 0, 2 do
								local gx = math.floor((px + (i + 0.5) / 3 - X0) / k)
								local gy = math.floor((py + (j + 0.5) / 3 - Y0) / k)
								if gx >= 0 and gy >= 0 and gx < bw and gy < bh then
									s = s + gp[(gy * bw + gx) * gn + gn - 1] / 255
								end
							end
						end
						-- Vertical labels start at the lower left and run upwards.
						local dx, dy = px, py
						if verticalHeight then
							dx, dy = py, -px - 1
						end
						put(left + dx, top + dy, c, s / 9 * (c[4] or 1))
					end
				end
			end
			pen = pen + gd.adv * k
		end
	end
end
local function draw(e)
	local c = e.config
	local t = e.VT
	if e.UIT == G.UIT.T then
		if c.colour[4] > 0.01 then
			local vertical = c.vert and t.h
			if c.shadow or c.button_UIE then
				text(F.FONT, c.text, t.x, t.y + 0.035, c.scale, { 0, 0, 0, 0.3 }, vertical)
			end
			text(F.FONT, c.text, t.x, t.y, c.scale, c.colour, vertical)
		end
	elseif e.UIT == G.UIT.O then
		-- Generic overlays reserve an empty Moveable for a later hover tip.
		if c.id ~= "overlay_menu_infotip" then error("Unsupported UI object: " .. tostring(c.id)) end
	else
		if (c.colour[4] or 1) > 0.01 then
			if c.shadow then rect(t.x + 0.0, t.y + 0.07, t.w, t.h, { 0, 0, 0, 0.3 }, c.r) end
			if c.emboss then rect(t.x, t.y + c.emboss, t.w, t.h, darken(c.colour, 0.3), c.r) end
			rect(t.x, t.y, t.w, t.h, c.colour, c.r)
		end
		if c.outline then rect(t.x, t.y, t.w, t.h, c.outline_colour, c.r, c.outline * S / 20) end
	end
	for _, ch in ipairs(e.children) do
		draw(ch)
	end
end
local function shoot(name, def)
	cv = love.image.newImageData(W, H, "rgba8")
	buf = ffi.cast("uint8_t*", cv:getFFIPointer())
	for i = 0, W * H - 1 do
		buf[i * 4] = 84
		buf[i * 4 + 1] = 70
		buf[i * 4 + 2] = 74
		buf[i * 4 + 3] = 255
	end
	local b = UIBox({
		definition = def,
		config = { align = "cm", offset = { x = 0, y = 0 }, major = G.ROOM_ATTACH, bond = "Weak" },
	})
	draw(b.UIRoot)
	local panel = b.UIRoot.children[1].VT
	print(name, ("panel %.2f x %.2f at %.2f,%.2f"):format(panel.w, panel.h, panel.x, panel.y))
	local f = assert(io.open(OUT .. "/" .. name .. ".png", "wb"))
	assert(f:write(cv:encode("png"):getString()))
	assert(f:close())
	-- Save the failing render too. Allow a pixel for rounding.
	assert(
		panel.x >= -1 / S
			and panel.y >= -1 / S
			and panel.x + panel.w <= G.TILE_W + 1 / S
			and panel.y + panel.h <= G.TILE_H + 1 / S,
		name .. ": panel extends outside the viewport"
	)
	return b
end
return shoot
