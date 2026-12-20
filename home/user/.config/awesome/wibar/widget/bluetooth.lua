local awful = require("awful")
local wibox = require("wibox")
local gears = require("gears")
local theme = require("themes.theme")
local palette = require("themes.mocha")
local bluetooth = require("ui.bluetooth")

local bt_icon = theme.glyph()
local bt_pill, bt_bg = theme.pill(bt_icon, palette.blue.hex .. "33")

local BT_ICON = "\u{F00AF}"
local BT_OFF = "\u{F00B2}"

local function set(glyph, color, bg_color)
	bt_icon:set(glyph, color)
	bt_bg.bg = bg_color or (color .. "33")
end

local function update_bluetooth()
	awful.spawn.easy_async({ "bluetoothctl", "show" }, function(stdout, _, _, _)
		local out = stdout or ""
		if out:match("Powered:%s*yes") then
			set(BT_ICON, palette.blue.hex, palette.blue.hex .. "33")
		else
			set(BT_OFF, palette.red.hex, palette.red.hex .. "66")
		end
	end)
end

bluetooth.set_on_change(update_bluetooth)

bt_pill:connect_signal("button::press", function(_, _, _, button)
	if button == 1 then
		bluetooth.toggle()
	elseif button == 3 then
		awful.spawn("blueman-manager", false)
	end
end)

gears.timer({
	timeout = 5,
	autostart = true,
	single_shot = false,
	callback = update_bluetooth,
})

update_bluetooth()

return bt_pill
