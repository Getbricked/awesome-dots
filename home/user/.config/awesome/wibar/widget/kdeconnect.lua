---@diagnostic disable: undefined-global
-- KDE Connect device battery tray (separate pill, right of the SNI systray).
-- Talks to kdeconnectd over D-Bus; shows the first reachable paired device
-- that reports a battery.
local awful = require("awful")
local gears = require("gears")
local wibox = require("wibox")
local lgi = require("lgi")
local Gio, GLib, GObject = lgi.Gio, lgi.GLib, lgi.GObject
local theme = require("themes.theme")
local palette = require("themes.mocha")

local conn = Gio.bus_get_sync(Gio.BusType.SESSION)

local SERVICE = "org.kde.kdeconnect"
local DAEMON_PATH = "/modules/kdeconnect"
local DAEMON_IFACE = "org.kde.kdeconnect.daemon"
local DEVICE_IFACE = "org.kde.kdeconnect.device"
local BATTERY_IFACE = "org.kde.kdeconnect.device.battery"

local DEVICE_GLYPH = "\u{F011C}" -- cellphone

local icons = { "󰂎", "󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹" }
local charging_icons = {
	"\u{F089C}", "\u{F0086}", "\u{F0087}", "\u{F0088}", "\u{F089D}",
	"\u{F0089}", "\u{F089E}", "\u{F008A}", "\u{F008B}", "\u{F0085}",
}

local device_icon = theme.glyph()
local battery_icon = theme.glyph()
local battery_text = wibox.widget.textbox()
battery_text.font = theme.font
battery_text.valign = "center"

local pill, pill_bg = theme.pill(
	wibox.widget({
		device_icon,
		battery_icon,
		battery_text,
		spacing = 4,
		layout = wibox.layout.fixed.horizontal,
	}),
	palette.lavender.hex .. "33"
)
pill.visible = false

local tooltip = awful.tooltip({
	objects = { pill },
	text = "",
	bg = palette.base.hex .. "cc",
	fg = palette.text.hex,
})

pill:connect_signal("button::press", function(_, _, _, button)
	if button == 1 then
		awful.spawn("kdeconnect-app")
	end
end)

local generation = 0

local function get_color(charge)
	if charge >= 60 then
		return palette.green.hex
	elseif charge >= 20 then
		return palette.yellow.hex
	else
		return palette.red.hex
	end
end

local function clear_view()
	pill.visible = false
	tooltip.text = ""
end

local function update_view(device)
	if not device then
		clear_view()
		return
	end
	local charge = math.max(0, math.min(100, math.floor(tonumber(device.charge) or 0)))
	local color, glyph
	if device.charging then
		color = palette.yellow.hex
		glyph = charging_icons[math.max(1, math.min(10, math.ceil(charge / 10)))]
	else
		color = get_color(charge)
		glyph = icons[math.min(math.floor(charge / 10) + 1, #icons)]
	end
	device_icon:set(DEVICE_GLYPH, palette.blue.hex)
	battery_icon:set(glyph, color)
	battery_text.markup = "<span foreground='" .. color .. "'>" .. charge .. "%</span>"
	pill_bg.bg = palette.lavender.hex .. "33"
	pill.visible = true
	tooltip.text = device.name .. " · " .. charge .. "%" .. (device.charging and " · Charging" or "")
end

local function call(service, path, iface, method, params, cb)
	conn:call(service, path, iface, method, params, nil, Gio.DBusCallFlags.NONE, 1500, nil, function(c, res)
		local ok, reply, err = pcall(c.call_finish, c, res)
		if not cb then
			return
		end
		if not ok then
			cb(nil, reply)
		else
			cb(reply, err)
		end
	end)
end

local function fetch_device(id, cb)
	local device_path = "/modules/kdeconnect/devices/" .. id
	call(SERVICE, device_path, "org.freedesktop.DBus.Properties", "GetAll", GLib.Variant("(s)", { DEVICE_IFACE }), function(dreply)
		if not dreply then
			cb(nil)
			return
		end
		local p = dreply.value[1] or {}
		if p.isReachable ~= true or p.isPaired == false then
			cb(nil)
			return
		end
		call(
			SERVICE,
			device_path .. "/battery",
			"org.freedesktop.DBus.Properties",
			"GetAll",
			GLib.Variant("(s)", { BATTERY_IFACE }),
			function(breply)
				if not breply then
					cb(nil)
					return
				end
				local b = breply.value[1] or {}
				if b.hasBattery ~= true then
					cb(nil)
					return
				end
				cb({
					id = id,
					name = p.name or id,
					charge = tonumber(b.charge) or 0,
					charging = b.isCharging == true,
				})
			end
		)
	end)
end

local function refresh()
	generation = generation + 1
	local gen = generation
	call(
		SERVICE,
		DAEMON_PATH,
		DAEMON_IFACE,
		"devices",
		GLib.Variant("(bb)", { true, true }),
		function(reply)
			if gen ~= generation then
				return
			end
			if not reply then
				clear_view()
				return
			end
			local raw = reply.value[1]
			local ids = {}
			if type(raw) == "table" then
				for _, s in ipairs(raw) do
					if type(s) == "string" then
						ids[#ids + 1] = s
					end
				end
			elseif raw and type(raw) == "userdata" then
				for i = 0, #raw - 1 do
					local s = raw:get_child_value(i).value
					if type(s) == "string" then
						ids[#ids + 1] = s
					end
				end
			end
			if #ids == 0 then
				clear_view()
				return
			end
			local pending = #ids
			local results = {}
			for _, id in ipairs(ids) do
				fetch_device(id, function(device)
					if gen ~= generation then
						return
					end
					results[id] = device
					pending = pending - 1
					if pending == 0 then
						local chosen
						for _, did in ipairs(ids) do
							if results[did] then
								chosen = results[did]
								break
							end
						end
						update_view(chosen)
					end
				end)
			end
		end
	)
end

local refresh_timer = gears.timer({
	timeout = 0.05,
	autostart = false,
	single_shot = true,
	callback = refresh,
})

local function schedule_refresh()
	if refresh_timer.started then
		refresh_timer:again()
	else
		refresh_timer:start()
	end
end

conn:signal_subscribe(SERVICE, "org.freedesktop.DBus.Properties", "PropertiesChanged", nil, nil, Gio.DBusSignalFlags.NONE, function()
	schedule_refresh()
end)
conn:signal_subscribe(SERVICE, DAEMON_IFACE, nil, nil, nil, Gio.DBusSignalFlags.NONE, function()
	schedule_refresh()
end)
conn:signal_subscribe(SERVICE, BATTERY_IFACE, nil, nil, nil, Gio.DBusSignalFlags.NONE, function()
	schedule_refresh()
end)
Gio.bus_watch_name_on_connection(
	conn,
	SERVICE,
	Gio.BusNameWatcherFlags.NONE,
	GObject.Closure(function()
		schedule_refresh()
	end),
	GObject.Closure(function()
		generation = generation + 1
		clear_view()
	end)
)

refresh()

return pill
