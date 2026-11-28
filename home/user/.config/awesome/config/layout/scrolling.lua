local awful = require("awful")
local animate = require("config.layout.animate")

local M = { name = "scrolling" }

local DEFAULT_FACTOR = 0.5
local MIN_FACTOR, MAX_FACTOR = 0.2, 1.0

local state = setmetatable({}, { __mode = "k" })
local widths = setmetatable({}, { __mode = "k" })

local function get_state(t)
	local s = state[t]
	if not s then
		s = { x = 0 }
		state[t] = s
	end
	return s
end

local function width_of(c)
	return widths[c] or DEFAULT_FACTOR
end

local function col_width(wa, n, c)
	if n == 1 then
		return wa.width
	end
	return math.floor(wa.width * width_of(c))
end

local function clamp(t, total)
	local wa = t.screen.workarea
	local max_x = math.max(0, total - wa.width)
	local s = get_state(t)
	s.x = math.max(0, math.min(s.x, max_x))
end

local function tiled(t)
	local cls = {}
	for _, o in ipairs(t:clients()) do
		if not o.floating and not o.minimized and not o.fullscreen then
			cls[#cls + 1] = o
		end
	end
	return cls
end

function M.arrange(p)
	local t = p.tag or screen[p.screen].selected_tag
	local wa = p.workarea
	local cls = p.clients
	local n = #cls
	local s = get_state(t)

	local total = 0
	for _, c in ipairs(cls) do
		total = total + col_width(wa, n, c)
	end
	clamp(t, total)

	local x = 0
	for _, c in ipairs(cls) do
		local cw = col_width(wa, n, c)
		p.geometries[c] = {
			x = wa.x + x - s.x,
			y = wa.y,
			width = cw,
			height = wa.height,
		}
		x = x + cw
	end
end

local function scroll_to(t, c)
	local wa = t.screen.workarea
	local cls = tiled(t)
	local n = #cls
	local left, cw, idx = 0, 0, nil
	local total = 0
	for i, o in ipairs(cls) do
		local w = col_width(wa, n, o)
		total = total + w
		if o == c then
			idx, cw = i, w
			break
		end
		left = left + w
	end
	if not idx then
		return
	end
	if idx < n then
		for i = idx + 1, n do
			total = total + col_width(wa, n, cls[i])
		end
	end

	local s = get_state(t)
	local target = s.x
	if left < target then
		target = left
	elseif left + cw > target + wa.width then
		target = left + cw - wa.width
	end
	target = math.max(0, math.min(target, math.max(0, total - wa.width)))

	animate.to(s, "x", target, function()
		awful.layout.arrange(t.screen)
	end)
end

function M.adjust(t, delta)
	t = t or awful.screen.focused().selected_tag
	local c = client.focus
	if not c or c.first_tag ~= t then
		return
	end
	if #tiled(t) < 2 then
		return
	end

	widths[c] = math.max(MIN_FACTOR, math.min(MAX_FACTOR, width_of(c) + delta))
	scroll_to(t, c)
end

local function reveal(c)
	local t = c.first_tag
	if not t or t.layout ~= M or not t.selected then
		return
	end
	if c.floating or c.minimized or c.fullscreen then
		return
	end
	scroll_to(t, c)
end

client.connect_signal("focus", reveal)

return M
