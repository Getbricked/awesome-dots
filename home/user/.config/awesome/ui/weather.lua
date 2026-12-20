---@diagnostic disable: undefined-global
local awful = require("awful")
local gears = require("gears")
local wibox = require("wibox")
local palette = require("themes.mocha")
local settings = require("config.settings")

local weather = {}

local font = "Maple Mono NF CN "
local icon_font = "JetBrainsMono Nerd Font Mono "

-- wttr.in (WWO) weather codes -> nerd font icons
local icons = {
	sunny = "\u{F0599}",
	partly = "\u{F0595}",
	cloudy = "\u{F0590}",
	fog = "\u{F0591}",
	rain = "\u{F0597}",
	pour = "\u{F0596}",
	thunder = "\u{F0593}",
	snow = "\u{F0598}",
}
local code_icon = {
	["113"] = "sunny",
	["116"] = "partly",
	["119"] = "cloudy", ["122"] = "cloudy",
	["143"] = "fog", ["248"] = "fog", ["260"] = "fog",
	["176"] = "rain", ["263"] = "rain", ["266"] = "rain", ["293"] = "rain", ["296"] = "rain", ["353"] = "rain",
	["299"] = "pour", ["302"] = "pour", ["305"] = "pour", ["308"] = "pour", ["356"] = "pour", ["359"] = "pour",
	["200"] = "thunder", ["386"] = "thunder", ["389"] = "thunder", ["392"] = "thunder", ["395"] = "thunder",
}
local function icon_for(code)
	return icons[code_icon[code] or (tonumber(code) and tonumber(code) >= 179 and "snow") or "cloudy"]
end

local jq_filter = [[
.current_condition[0] as $c | .nearest_area[0] as $a |
([$c.temp_C, $c.FeelsLikeC, $c.humidity, $c.windspeedKmph, $c.weatherCode,
  $c.weatherDesc[0].value, $a.areaName[0].value] | @tsv),
(.weather[] | [.date, .mintempC, .maxtempC, .hourly[4].weatherCode] | @tsv)
]]

local function text(size, color, props)
	local w = wibox.widget.textbox()
	w.font = font .. size
	props = props or {}
	for k, v in pairs(props) do
		w[k] = v
	end
	return wibox.widget({ w, fg = color, widget = wibox.container.background }), w
end

local function day_label(date)
	local y, m, d = date:match("(%d+)-(%d+)-(%d+)")
	if not y then
		return date
	end
	return os.date("%a %d/%m", os.time({ year = y, month = m, day = d, hour = 12 }))
end

-- Build a weather card. With fetch=true it does a single fetch (no timer),
-- for screens that come and go (lockscreen).
function weather.create_box(fetch, bg_alpha)
	local cfg = settings.weather or {}

	local icon_box, icon = text(40, palette.blue.hex, { text = icons.cloudy, valign = "center" })
	icon.font = icon_font .. 48
	local temp_box, temp = text(26, palette.text.hex, { text = "--°C" })
	local desc_box, desc = text(11, palette.subtext0.hex, { text = "Loading…" })
	local area_box, area = text(11, palette.subtext0.hex)
	local stats_box, stats = text(11, palette.text.hex)

	local days = wibox.widget({ spacing = 6, layout = wibox.layout.fixed.vertical })

	local function day_row(date, min, max, code)
		local d = text(11, palette.text.hex, { text = day_label(date) })
		local i = text(14, palette.blue.hex, { text = icon_for(code), halign = "center" })
		i.widget.font = icon_font .. 16
		local r = text(11, palette.text.hex, { text = min .. "° / " .. max .. "°", halign = "right" })
		return wibox.widget({
			d,
			i,
			r,
			expand = "none",
			layout = wibox.layout.align.horizontal,
		})
	end

	local function update(stdout)
		local lines = {}
		for line in stdout:gmatch("[^\n]+") do
			lines[#lines + 1] = gears.string.split(line, "\t")
		end
		local c = lines[1]
		if not c or #c < 7 then
			if temp.text == "--°C" then
				desc.text = "Unavailable"
			end
			return
		end
		icon.text = icon_for(c[5])
		temp.text = c[1] .. "°C"
		desc.text = c[6]
		area.text = c[7]
		stats.text = "Feels like " .. c[2] .. "°C   \u{F058E} " .. c[3] .. "%   \u{F059D} " .. c[4] .. " km/h"
		days:reset()
		for n = 2, #lines do
			local d = lines[n]
			if #d >= 4 then
				days:add(day_row(d[1], d[2], d[3], d[4]))
			end
		end
	end

	local url = "https://wttr.in/" .. (cfg.location or "") .. "?format=j1"
	local function fetch_now()
		awful.spawn.easy_async_with_shell(
			"curl -sf -m 10 '" .. url .. "' | jq -r '" .. jq_filter .. "'",
			update
		)
	end
	if fetch then
		fetch_now()
	else
		gears.timer({
			timeout = cfg.interval or 1800,
			autostart = true,
			call_now = true,
			callback = fetch_now,
		})
	end

	return wibox.widget({
		{
			{
				text(13, palette.text.hex, { markup = "<b>Weather</b>" }),
				{
					icon_box,
					{
						temp_box,
						desc_box,
						area_box,
						layout = wibox.layout.fixed.vertical,
					},
					spacing = 16,
					layout = wibox.layout.fixed.horizontal,
				},
				stats_box,
				days,
				spacing = 12,
				layout = wibox.layout.fixed.vertical,
			},
			margins = 16,
			widget = wibox.container.margin,
		},
		bg = palette.surface0.hex .. (bg_alpha or "99"),
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 10)
		end,
		widget = wibox.container.background,
	})
end

function weather.create()
	return weather.create_box(false)
end

return weather
