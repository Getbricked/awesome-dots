---@diagnostic disable: undefined-global
local wibox = require("wibox")
local gears = require("gears")
local naughty = require("naughty")
local palette = require("themes.mocha")
local notifications = require("lib.notifications")
local notification_center = require("ui.notification_center")

local icon_font = "JetBrainsMono Nerd Font Mono 14"

-- DND indicator, only visible while notifications are suspended
local dnd = wibox.widget({
	{
		text = "\u{F0594}",
		font = icon_font,
		valign = "center",
		widget = wibox.widget.textbox,
	},
	fg = palette.mauve.hex,
	visible = naughty.suspended,
	widget = wibox.container.background,
})
naughty.connect_signal("property::suspended", function()
	dnd.visible = naughty.suspended
end)

-- Bell with a dot in the top-right corner when there are notifications
local badge = wibox.widget({
	{
		bg = palette.blue.hex,
		shape = gears.shape.circle,
		forced_width = 7,
		forced_height = 7,
		widget = wibox.container.background,
	},
	halign = "right",
	valign = "top",
	content_fill_horizontal = false,
	widget = wibox.container.place,
})
local bell = wibox.widget({
	{
		{
			{
				text = "\u{F009A}",
				font = icon_font,
				valign = "center",
				widget = wibox.widget.textbox,
			},
			fg = palette.yellow.hex,
			widget = wibox.container.background,
		},
		right = 4,
		top = 2,
		widget = wibox.container.margin,
	},
	badge,
	layout = wibox.layout.stack,
})

-- Dot = something arrived since the notification center was last opened
local last = #notifications.get_history()
badge.visible = last > 0
awesome.connect_signal("notifications::count", function(n)
	if n > last then
		badge.visible = true
	elseif n == 0 then
		badge.visible = false
	end
	last = n
end)
awesome.connect_signal("notification_center::opened", function()
	badge.visible = false
end)

bell:connect_signal("button::press", function(_, _, _, button)
	if button == 1 then
		notification_center.toggle()
	end
end)

return { dnd = dnd, bell = bell }
