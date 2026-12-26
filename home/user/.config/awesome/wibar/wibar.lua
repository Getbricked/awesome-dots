local awful = require("awful")
local wibox = require("wibox")
local gears = require("gears")
local beautiful = require("beautiful")

local theme = require("themes.theme")
local settings = require("config.settings")
local font = theme.font

local powerdaemon = require("wibar.widget.powerdaemon")
local battery = require("wibar.widget.battery")
local volume_widget = require("wibar.widget.volume")
local bluetooth_widget = require("wibar.widget.bluetooth")
local network_widget = require("wibar.widget.network")
local create_taglist = require("wibar.widget.tag")
local create_layoutbox = require("wibar.widget.layout")
local calendar = require("ui.calendar")
local dashboard = require("ui.dashboard")
local notif_widget = require("wibar.widget.notification")
local tray_widget = require("wibar.widget.systray")
local kdeconnect_widget = require("wibar.widget.kdeconnect")

local mytextclock = wibox.widget.textclock()
mytextclock:connect_signal("button::press", function(_, _, _, button)
	if button == 1 then
		calendar.toggle()
	elseif button == 3 then
		dashboard.toggle()
	end
end)

beautiful.tasklist_font = font
beautiful.taglist_font = font
mytextclock.font = font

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
		-- same inset as tiled windows (2 * gap from the screen edge)
		margins = { left = 2 * settings.gap, right = 2 * settings.gap },
		shape = function(cr, width, height)
			gears.shape.rounded_rect(cr, width, height, 6) -- same radius as item pills
		end,
		widget = {
			layout = wibox.layout.stack,
			{
				layout = wibox.layout.align.horizontal,
				{
					layout = wibox.layout.fixed.horizontal,
					powerdaemon,
					(theme.pill(s.mytaglist, theme.focus .. "33")),
				},
				nil,
				{
					layout = wibox.layout.fixed.horizontal,
					volume_widget,
					tray_widget,
					{ -- fallback for XEmbed-only apps; no gap while it's empty
						wibox.widget.systray(),
						left = 6,
						draw_empty = false,
						widget = wibox.container.margin,
					},
					kdeconnect_widget,
					bluetooth_widget,
					network_widget,
					battery,
					s.mylayoutbox,
				},
			},
			{
				-- "outside": clock keeps its width and stays exactly centered
				{
					{
						notif_widget.dnd,
						right = 8,
						widget = wibox.container.margin,
					},
					halign = "right",
					widget = wibox.container.place,
				},
				mytextclock,
				{
					{
						notif_widget.bell,
						left = 8,
						widget = wibox.container.margin,
					},
					halign = "left",
					widget = wibox.container.place,
				},
				expand = "outside",
				layout = wibox.layout.align.horizontal,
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
