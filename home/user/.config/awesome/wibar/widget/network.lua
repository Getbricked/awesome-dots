local awful = require("awful")
local wibox = require("wibox")
local theme = require("themes.theme")
local palette = require("themes.mocha")
local wifi = require("ui.wifi")

local font = theme.font
local network_icon = theme.glyph()
local network_text = wibox.widget.textbox()
network_text.font = font
local network_pill, network_bg = theme.pill(
	wibox.widget({ network_icon, network_text, layout = wibox.layout.fixed.horizontal }),
	palette.sky.hex .. "33"
)

local wifi_icons = { "\u{F091F}", "\u{F0922}", "\u{F0925}", "\u{F0928}" }
local ethernet_icon = "\u{F0200}"
local disconnected_icon = "\u{F092E}"
local function set(glyph, color, text)
	network_icon:set(glyph, color)
	network_text.text = text and (" " .. text) or ""
	network_bg.bg = color .. "33"
end

local function get_wifi_info()
	awful.spawn.easy_async_with_shell(
		"nmcli -t -f IN-USE,SSID,SIGNAL dev wifi list 2>/dev/null | grep '^\\*' | head -1",
		function(stdout)
			local ssid, signal = stdout:match("^%*:(.-):(%d+)")
			if ssid and signal then
				local level = tonumber(signal)
				local idx
				if level >= 75 then
					idx = 4
				elseif level >= 50 then
					idx = 3
				elseif level >= 25 then
					idx = 2
				else
					idx = 1
				end
				-- trim: SSIDs can carry stray spaces (e.g. "🐧 "), which show as a gap
				set(wifi_icons[idx], palette.sky.hex, (ssid:gsub("^%s+", ""):gsub("%s+$", "")))
			else
				set(disconnected_icon, palette.red.hex)
			end
		end
	)
end

local function update_network()
	awful.spawn.easy_async_with_shell(
		"nmcli -t -f TYPE,NAME con show --active 2>/dev/null",
		function(stdout)
			if stdout == "" then
				set(disconnected_icon, palette.red.hex)
			elseif stdout:match("802%-3%-ethernet") then
				set(ethernet_icon, palette.sky.hex)
			else
				get_wifi_info()
			end
		end
	)
end

wifi.set_on_change(update_network)

network_pill:connect_signal("button::press", function(_, _, _, button)
	if button == 1 then
		wifi.toggle()
	elseif button == 3 then
		awful.spawn("kitty -e nmtui", false)
	end
end)

awful.spawn.with_line_callback("nmcli monitor", {
	stdout = function(line)
		if line:match(": connected$") or line:match(": disconnected$") or line:match(": unavailable$") then
			update_network()
		end
	end,
})

update_network()

return network_pill
