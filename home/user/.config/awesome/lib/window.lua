local awful = require("awful")
local screen = require("awful.screen")

local M = {}

-- Swap with the neighbour in `dir`; at the edge, move (or swap) across screens.
function M.move(dir, swap)
	local c = client.focus
	if not c or not c.valid then
		return
	end

	awful.client.focus.bydirection(dir, c)
	local target = client.focus

	if target and target ~= c then
		c:swap(target)
		client.focus = c
		c:raise()
		return
	end

	local scr = c.screen
	screen.focus_bydirection(dir, scr)
	local new_scr = screen.focused()
	if new_scr and new_scr ~= scr then
		if swap then
			local tag = new_scr.selected_tag
			local others = tag:clients()
			if #others > 0 then
				local other = others[1]
				local c_screen = c.screen
				c:move_to_screen(other.screen)
				other:move_to_screen(c_screen)
				client.focus = c
				c:raise()
			else
				c:move_to_tag(tag)
				client.focus = c
				c:raise()
			end
		else
			c:move_to_tag(new_scr.selected_tag)
			client.focus = c
			c:raise()
		end
	end
end

return M
