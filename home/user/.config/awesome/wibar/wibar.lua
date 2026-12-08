local awful = require("awful")
local wibox = require("wibox")
local gears = require("gears")
local beautiful = require("beautiful")

local theme = require("themes.theme")
local font = theme.font

local powerdaemon = require("wibar.widget.powerdaemon")
local battery = require("wibar.widget.battery")
local volume_widget = require("wibar.widget.volume")
local network_widget = require("wibar.widget.network")
local create_taglist = require("wibar.widget.tag")
local create_layoutbox = require("wibar.widget.layout")
local calendar = require("wibar.widget.calendar")
local notification_center = require("config.notification_center")

local mytextclock = wibox.widget.textclock()
mytextclock:connect_signal("button::press", function(_, _, _, button)
	if button == 1 then
		calendar.toggle()
	elseif button == 3 then
		notification_center.toggle()
	end
end)

beautiful.tasklist_font = font
beautiful.taglist_font = font
mytextclock.font = font
powerdaemon.font = font
battery.font = font

screen.connect_signal("request::desktop_decoration", function(s)
	s.mytaglist = create_taglist(s)
	s.mylayoutbox = create_layoutbox(s)

	s.mytasklist = awful.widget.tasklist({
		screen = s,
		filter = awful.widget.tasklist.filter.currenttags,
		buttons = {
			awful.button({}, 1, function(c)
				c:activate({ context = "tasklist", action = "toggle_minimization" })
			end),
			awful.button({}, 3, function()
				awful.menu.client_list({ theme = { width = 250 } })
			end),
			awful.button({}, 4, function()
				awful.client.focus.byidx(-1)
			end),
			awful.button({}, 5, function()
				awful.client.focus.byidx(1)
			end),
		},
	})

	s.mywibox = awful.wibar({
		position = "top",
		screen = s,
		bg = "transparent",
		margins = {
			left = 18,
			right = 18,
		},
		shape = function(cr, width, height)
			gears.shape.rounded_rect(cr, width, height, 8)
		end,
		widget = {
			layout = wibox.layout.stack,
			{
				layout = wibox.layout.align.horizontal,
				{
					layout = wibox.layout.fixed.horizontal,
					powerdaemon,
					s.mytaglist,
				},
				nil,
				{
					layout = wibox.layout.fixed.horizontal,
					volume_widget,
					wibox.widget.systray(),
					network_widget,
					battery,
					s.mylayoutbox,
				},
			},
			{
				mytextclock,
				widget = wibox.container.place,
			},
		},
	})
end)

local function update_wibar_visibility(s)
	if not (s and s.mywibox) then
		return
	end
	local fullscreen = false
	for _, cl in ipairs(s.clients) do
		if cl.fullscreen then
			fullscreen = true
			break
		end
	end
	s.mywibox.visible = not fullscreen and not s.wibar_hidden
end

tag.connect_signal("property::selected", function(t)
	update_wibar_visibility(t.screen)
end)

client.connect_signal("property::fullscreen", function(c)
	update_wibar_visibility(c.screen)
end)

client.connect_signal("unmanage", function()
	for s in screen do
		update_wibar_visibility(s)
	end
end)
