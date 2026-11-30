local gears = require("gears")
local awful = require("awful")

local M = {}

local ANIM_FRAMES = 12
local ANIM_INTERVAL = 0.016

local saved_root_keys = nil
local hide_callback = nil

local esc_key = awful.key({}, "Escape", function()
	if hide_callback then
		hide_callback()
	end
end)

function M.show(w, hide_fn)
	saved_root_keys = root.keys()
	root.keys(gears.table.join(saved_root_keys, esc_key))
	hide_callback = hide_fn
	if w then
		w.visible = true
	end
end

function M.hide()
	if saved_root_keys then
		root.keys(saved_root_keys)
		saved_root_keys = nil
	end
	hide_callback = nil
end

-- Slide a wibox vertically with the same easing as the notification center.
function M.animate_y(w, to_y, done)
	w._anim_gen = (w._anim_gen or 0) + 1
	local gen = w._anim_gen
	local from_y = w.y
	local frame = 0
	local timer
	timer = gears.timer({
		timeout = ANIM_INTERVAL,
		autostart = true,
		callback = function()
			if gen ~= w._anim_gen then
				timer:stop()
				return
			end
			frame = frame + 1
			local p = math.min(1, frame / ANIM_FRAMES)
			local eased = 1 - (1 - p) ^ 3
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

return M