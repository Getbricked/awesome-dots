-- Focus follows mouse, but only when the pointer itself moved: the layout sliding
-- a window under a still pointer also emits mouse::enter.
local still = {}
screen.connect_signal("arrange", function()
	still = mouse.coords()
end)
client.connect_signal("mouse::enter", function(c)
	local p = mouse.coords()
	if p.x == still.x and p.y == still.y then
		return
	end
	c:activate({ context = "mouse_enter", raise = false })
end)
