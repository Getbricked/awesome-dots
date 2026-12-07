local gears = require("gears")
local awful = require("awful")

-- ===== animation config =====
local M = {
	-- per-component switches: false = that animation is instant
	scroll = true, -- focus scroll
	swap = true, -- column swaps / new-window slide
	tag = false, -- tag switch slide
	popup = true, -- dashboard / calendar / notification center

	speed = 0.35, -- layout tween factor: lower = slower/smoother, higher = snappier
	interval = 0.016, -- tick length in seconds (also the popup frame rate)

	popup_frames = 15, -- duration = popup_frames * interval
	popup_easing = "out_cubic", -- "linear" | "out_cubic" | "in_out_cubic" | "out_quint"
}

local easings = {
	linear = function(p)
		return p
	end,
	out_cubic = function(p)
		return 1 - (1 - p) ^ 3
	end,
	in_out_cubic = function(p)
		return p < 0.5 and 4 * p * p * p or 1 - (-2 * p + 2) ^ 3 / 2
	end,
	out_quint = function(p)
		return 1 - (1 - p) ^ 5
	end,
}

local tweens = setmetatable({}, { __mode = "k" })
local offsets = setmetatable({}, { __mode = "k" })

-- Pending geometry transition for a client after a layout reorder (swap).
M.pre_swap = setmetatable({}, { __mode = "k" })

-- Animate obj[field] toward target. Calls on_frame after each update.
-- `group` picks the config switch ("scroll" | "swap" | "tag"; nil = always animate).
function M.tween(obj, field, target, on_frame, group)
	if group and not M[group] then
		obj[field] = target
		local tw = tweens[obj]
		if tw and tw.timer.started then
			tw.timer:stop()
		end
		if on_frame then
			on_frame()
		end
		return
	end

	if math.abs(target - obj[field]) < 1 then
		obj[field] = target
		-- A tween still heading to an older target would drag it away again.
		local tw = tweens[obj]
		if tw and tw.timer.started then
			tw.timer:stop()
		end
		if on_frame then
			on_frame()
		end
		return
	end

	local tw = tweens[obj]
	if not tw then
		tw = { field = field, speed = M.speed }
		tw.timer = gears.timer({
			timeout = M.interval,
			autostart = false,
			callback = function()
				local diff = tw.target - obj[tw.field]
				if math.abs(diff) < 1 then
					obj[tw.field] = tw.target
					tw.timer:stop()
				else
					obj[tw.field] = obj[tw.field] + diff * tw.speed
				end
				if tw.on_frame then
					tw.on_frame()
				end
			end,
		})
		tweens[obj] = tw
	end

	tw.target = target
	tw.on_frame = on_frame
	tw.speed = M.speed
	if not tw.timer.started then
		tw.timer:start()
	end
end

-- Slide a wibox vertically (popups).
function M.slide_y(w, to_y, done)
	w._anim_gen = (w._anim_gen or 0) + 1
	if not M.popup then
		w.y = to_y
		if done then
			done()
		end
		return
	end

	local gen = w._anim_gen
	local ease = easings[M.popup_easing] or easings.in_out_cubic
	local from_y = w.y
	local frame = 0
	local timer
	timer = gears.timer({
		timeout = M.interval,
		autostart = true,
		callback = function()
			if gen ~= w._anim_gen then
				timer:stop()
				return
			end
			frame = frame + 1
			local p = math.min(1, frame / M.popup_frames)
			w.y = math.floor(from_y + (to_y - from_y) * ease(p))
			if p >= 1 then
				timer:stop()
				if done then
					done()
				end
			end
		end,
	})
end

-- Remember a client's geometry before a layout reorder.
function M.mark(c)
	if not c or not c.valid or c.floating then
		return
	end
	local t = c.first_tag
	if t and t.selected then
		M.pre_swap[c] = c:geometry()
	end
end

client.connect_signal("swapped", function(c, other)
	if awesome.startup then
		return
	end
	M.mark(c)
	M.mark(other)
end)

-- A new window must not animate in from its raw rule placement.
client.connect_signal("manage", function(c)
	M.pre_swap[c] = nil
end)

-- Animate pending geometry changes on a layout's p.geometries table.
-- Call after the layout has filled it (works for any layout).
function M.apply(p)
	for c, g in pairs(p.geometries) do
		if not M.swap then
			M.pre_swap[c] = nil
			offsets[c] = nil
		else
			local m = M.pre_swap[c]
			if m then
				M.pre_swap[c] = nil
				local dx, dy = m.x - g.x, m.y - g.y
				local dw, dh = m.width - g.width, m.height - g.height
				local d = math.max(math.abs(dx), math.abs(dy), math.abs(dw), math.abs(dh))
				if d > 1 then
					local off = offsets[c]
					if off then
						off.dx, off.dy, off.dw, off.dh, off.t0, off.t = dx, dy, dw, dh, d, d
					else
						off = { dx = dx, dy = dy, dw = dw, dh = dh, t0 = d, t = d }
						offsets[c] = off
					end
					M.tween(off, "t", 0, function()
						if c.valid then
							awful.layout.arrange(c.screen)
						end
					end)
				end
			end

			local off = offsets[c]
			if off then
				if off.t < 1 then
					offsets[c] = nil
				else
					local s = off.t / off.t0
					g.x, g.y = g.x + off.dx * s, g.y + off.dy * s
					g.width, g.height = g.width + off.dw * s, g.height + off.dh * s
				end
			end
		end
	end
end

return M
