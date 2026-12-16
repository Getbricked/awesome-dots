local wibox = require("wibox")
local gears = require("gears")
local theme = require("themes.theme")
local palette = require("themes.mocha")

local battery_icon = theme.glyph()
local battery_widget = wibox.widget.textbox()
battery_widget.font = theme.font
local battery_pill, battery_bg = theme.pill(
	wibox.widget({ battery_icon, battery_widget, layout = wibox.layout.fixed.horizontal })
)

local icons = { "󰂎", "󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹" }

-- battery + bolt, 10% .. 100%
local charging_icons = {
	"\u{F089C}", "\u{F0086}", "\u{F0087}", "\u{F0088}", "\u{F089D}",
	"\u{F0089}", "\u{F089E}", "\u{F008A}", "\u{F008B}", "\u{F0085}",
}

local bat_path
for _, name in ipairs({ "BAT1", "BAT0", "bat1", "bat0", "BAT" }) do
	local f = io.open("/sys/class/power_supply/" .. name .. "/uevent")
	if f then
		f:close()
		bat_path = name
		break
	end
end

local function ac_online()
	for _, name in ipairs({ "ACAD", "AC", "AC0", "ADP0", "ADP1" }) do
		local f = io.open("/sys/class/power_supply/" .. name .. "/online")
		if f then
			local online = f:read("*l") == "1"
			f:close()
			return online
		end
	end
	return false
end

local function get_color(capacity)
	if capacity >= 60 then
		return palette.green.hex
	elseif capacity >= 20 then
		return palette.yellow.hex
	else
		return palette.red.hex
	end
end

local function update_battery()
	if not bat_path then
		battery_pill.visible = false
		return
	end
	local f = io.open("/sys/class/power_supply/" .. bat_path .. "/uevent")
	if not f then
		battery_pill.visible = false
		return
	end
	local content = f:read("*a")
	f:close()

	local capacity = tonumber(content:match("POWER_SUPPLY_CAPACITY=(%d+)"))
	local status = content:match("POWER_SUPPLY_STATUS=(%w+)")
	if not capacity then
		battery_pill.visible = false
		return
	end
	battery_pill.visible = true

	local icon_idx = math.min(math.floor(capacity / 10) + 1, #icons)
	local icon = icons[icon_idx]

	local color, glyph = get_color(capacity), icon
	-- plugged in (charging, full, or held at a charge limit) -> yellow bolt
	if status == "Charging" or status == "Full" or ac_online() then
		color, glyph = palette.yellow.hex, charging_icons[math.max(1, math.min(10, math.ceil(capacity / 10)))]
	end
	battery_icon:set(glyph, color)
	battery_widget:set_markup(" <span foreground='" .. color .. "'>" .. capacity .. "%</span>")
	battery_bg.bg = color .. "33"
end

update_battery()

gears.timer({
	timeout = 5,
	autostart = true,
	single_shot = false,
	callback = update_battery,
})

return battery_pill
