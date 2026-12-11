local awful = require("awful")
local animation = require("lib.animation")
local settings = require("config.settings")

local M = { name = "scrolling" }

local DEFAULT_FACTOR = settings.column_width
local MIN_FACTOR, MAX_FACTOR = 0.2, 1.0

local state = setmetatable({}, { __mode = "k" })
local widths = setmetatable({}, { __mode = "k" })
local slides = setmetatable({}, { __mode = "k" })
local last_tag = setmetatable({}, { __mode = "k" })
local pinned = setmetatable({}, { __mode = "k" })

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

local function clamp(t, total, wa)
	local max_x = math.max(0, total - wa.width)
	local s = get_state(t)
	s.x = math.max(0, math.min(s.x, max_x))
end

local function tiled(t)
	-- Must match layout.parameters' p.clients order exactly: screen client list,
	-- not tag:clients() (a separate append-ordered array).
	return awful.client.tiled(t.screen)
end

-- Which sides of s have another monitor (any distance, any vertical offset).
-- Columns past such a side would land on / be handed to that monitor.
local function neighbors(s)
	local g = s.geometry
	local left, right = false, false
	for o in screen do
		if o ~= s then
			local og = o.geometry
			if og.x + og.width <= g.x then
				left = true
			end
			if og.x >= g.x + g.width then
				right = true
			end
		end
	end
	return left, right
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
	clamp(t, total, wa)

	local x = 0
	local slide = slides[t]
	local sx = slide and slide.v or 0
	local has_left, has_right = neighbors(screen[p.screen])
	local restack = false
	for _, c in ipairs(cls) do
		local cw = col_width(wa, n, c)
		local gx = wa.x + x - s.x + sx
		local pin = false
		-- Past an edge that faces another monitor: park the column at that
		-- edge, under the visible ones, so it never reaches the neighbour.
		if has_left and gx < wa.x then
			gx, pin = wa.x, true
		elseif has_right and gx + cw > wa.x + wa.width then
			gx, pin = wa.x + wa.width - cw, true
		end
		if pin ~= (pinned[c] or false) then
			restack = true
		end
		pinned[c] = pin or nil
		p.geometries[c] = {
			x = gx,
			y = wa.y,
			width = cw,
			height = wa.height,
		}
		x = x + cw
	end
	-- Parked columns go below everything (lower, not raise: floating windows
	-- share the layer). Redo all of them on any change so a column that just
	-- came back into view isn't left under the ones still parked.
	if restack then
		for _, c in ipairs(cls) do
			if pinned[c] then
				c:lower()
			end
		end
	end
	animation.apply(p)
end

local function scroll_to(t, c)
	-- Same gap-adjusted workarea as M.arrange, or the target is unreachable.
	local wa = awful.layout.parameters(t).workarea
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

	animation.tween(s, "x", target, function()
		awful.layout.arrange(t.screen)
	end, "scroll")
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
M.reveal = reveal

-- Insert a new window right after the focused one, like niri does.
client.connect_signal("manage", function(c)
	if awesome.startup then
		return
	end
	if c.floating or c.minimized or c.fullscreen then
		return
	end
	local t = c.first_tag
	if not t or t.layout ~= M or not t.selected then
		return
	end
	local prev = client.focus
	if not prev or prev == c then
		prev = awful.client.focus.history.get(c.screen, 1)
	end
	animation.pre_swap[c] = nil -- a new window must not slide in from its rule placement
	local cls = tiled(t)
	for i, o in ipairs(cls) do
		if o == prev then
			-- setslave already put c last; bubble it left so the tail shifts
			-- right by one column instead of being rotated.
			local target = math.min(i + 1, #cls)
			for j = #cls - 1, target, -1 do
				c:swap(cls[j])
			end
			animation.pre_swap[c] = nil
			break
		end
	end
	-- c got focus before it was placed, so the view is heading to the wrong
	-- column; fix it even if prev is floating and c stayed last.
	if client.focus == c then
		scroll_to(t, c)
	end
end)

-- Slide the workspace in from the direction of travel on tag switch.
tag.connect_signal("property::selected", function(t)
	if not t.selected then
		slides[t] = nil
		return
	end
	local s = t.screen
	local prev = last_tag[s]
	last_tag[s] = t.index
	if awesome.startup or t.layout ~= M then
		return
	end
	local incoming = (prev and t.index < prev) and -1 or 1 -- -1: from left
	local has_left, has_right = neighbors(s)
	if (incoming > 0 and has_right) or (incoming < 0 and has_left) then
		-- Sliding in from that side would draw on the neighbour monitor.
		slides[t] = nil
		return
	end
	local slide = slides[t]
	if not slide then
		slide = { v = 0 }
		slides[t] = slide
	end
	slide.v = (prev and t.index < prev) and -s.workarea.width or s.workarea.width
	animation.tween(slide, "v", 0, function()
		awful.layout.arrange(s)
	end, "tag")
end)

-- Back on this layout after another one: re-lower parked columns.
tag.connect_signal("property::layout", function()
	for c in pairs(pinned) do
		pinned[c] = nil
	end
end)

return M
