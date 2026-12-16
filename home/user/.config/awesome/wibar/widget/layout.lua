local awful = require("awful")
local beautiful = require("beautiful")
local theme = require("themes.theme")
local palette = require("themes.mocha")

local layout_colors = {
	scrolling = palette.blue.hex,
	tile = palette.green.hex,
	floating = palette.yellow.hex,
}

beautiful.layout_tile = theme.layout_tile
beautiful.layout_floating = theme.layout_floating

return function(s)
	local layoutbox = awful.widget.layoutbox({
		screen = s,
		buttons = {
			awful.button({}, 1, function()
				awful.layout.inc(1)
			end),
			awful.button({}, 3, function()
				awful.layout.inc(-1)
			end),
			awful.button({}, 4, function()
				awful.layout.inc(-1)
			end),
			awful.button({}, 5, function()
				awful.layout.inc(1)
			end),
		},
	})

	local pill, bg = theme.pill(layoutbox)
	local function recolor()
		local name = awful.layout.getname(awful.layout.get(s))
		bg.bg = (layout_colors[name] or palette.text.hex) .. "33"
	end
	recolor()
	local function on_tag(t)
		if t.screen == s then
			recolor()
		end
	end
	tag.connect_signal("property::layout", on_tag)
	tag.connect_signal("property::selected", on_tag)

	return pill
end
