local gears = require("gears")
local awful = require("awful")

local M = {}

-- Central animation tuning.
M.speed = {
	default = 0.35, -- layout tween factor (lower = slower): scroll, swaps, tag slide
}
M.popup_frames = 14
M.popup_interval = 0.016

local tweens = setmetatable({}, { __mode = "k" })
local offsets = setmetatable({}, { __mode = "k" })

-- Pending geometry transition for a client after a layout reorder (swap).
M.pre_swap = setmetatable({}, { __mode = "k" })

-- Ease-in-out cubic.
function M.ease_in_out_cubic(p)
	return p < 0.5 and 4 * p * p * p or 1 - (-2 * p + 2) ^ 3 / 2
end

-- Animate obj[field] toward target. Calls on_frame after each update.
-- `speed` is the per-tick easing factor (lower = slower/smoother).
function M.tween(obj, field, target, on_frame, speed)
	if math.abs(target - obj[field]) < 1 then
		obj[field] = target
		if on_frame then
			on_frame()
		end
		return
	end

	local tw = tweens[obj]
	if not tw then
		tw = { field = field, speed = M.speed.default }
		tw.timer = gears.timer({
			timeout = M.popup_interval,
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
	tw.speed = speed or M.speed.default
	if not tw.timer.started then
		tw.timer:start()
	end
end

-- Slide a wibox vertically (popups) with ease-in-out.
function M.slide_y(w, to_y, done)
	w._anim_gen = (w._anim_gen or 0) + 1
	local gen = w._anim_gen
	local from_y = w.y
	local frame = 0
	local timer
	timer = gears.timer({
		timeout = M.popup_interval,
		autostart = true,
		callback = function()
			if gen ~= w._anim_gen then
				timer:stop()
				return
			end
			frame = frame + 1
			local p = math.min(1, frame / M.popup_frames)
			local eased = M.ease_in_out_cubic(p)
			w.y = math.floor(from_y + (to_y - from_y) * eased)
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

return M
