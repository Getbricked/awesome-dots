local gears = require("gears")

local M = {}

local tweens = setmetatable({}, { __mode = "k" })

-- Animate obj[field] toward target. Calls on_frame after each update.
function M.to(obj, field, target, on_frame)
	if math.abs(target - obj[field]) < 1 then
		obj[field] = target
		if on_frame then
			on_frame()
		end
		return
	end

	local tw = tweens[obj]
	if not tw then
		tw = { field = field }
		tw.timer = gears.timer({
			timeout = 0.016,
			autostart = false,
			callback = function()
				local diff = tw.target - obj[tw.field]
				if math.abs(diff) < 1 then
					obj[tw.field] = tw.target
					tw.timer:stop()
				else
					obj[tw.field] = obj[tw.field] + diff * 0.35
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
	if not tw.timer.started then
		tw.timer:start()
	end
end

return M
