local wibox = require("wibox")
local lgi = require("lgi")
local Pango, PangoCairo = lgi.Pango, lgi.PangoCairo
local gears = require("gears")
local spawn = require("awful.spawn")
local palette = require("themes.mocha")
local notifications = require("lib.notifications")

local icons = {
	performance = "\u{F04C5}",
	balanced = "\u{F0F85}",
	["power-saver"] = "\u{F0F86}",
}

local profiles = { "performance", "balanced", "power-saver" }

local colors = {
	performance = palette.peach.hex,
	balanced = palette.yellow.hex,
	["power-saver"] = palette.green.hex,
}

local names = {
	performance = "Performance",
	balanced = "Balanced",
	["power-saver"] = "Power saver",
}

-- Draws the glyph centered on its ink (visible pixels), not the font's line
-- box, so it sits exactly in the middle of the pill.
local ppd_icon = wibox.widget.base.make_widget()
ppd_icon.glyph, ppd_icon.color = "", palette.text.hex
local icon_font = Pango.FontDescription.from_string("JetBrainsMono Nerd Font Mono 17")

function ppd_icon:fit(_, _, height)
	return height, height
end

function ppd_icon:draw(_, cr, width, height)
	local layout = PangoCairo.create_layout(cr)
	layout:set_font_description(icon_font)
	layout:set_text(self.glyph, -1)
	local ink = layout:get_pixel_extents()
	cr:set_source(gears.color(self.color))
	cr:move_to((width - ink.width) / 2 - ink.x, (height - ink.height) / 2 - ink.y)
	PangoCairo.show_layout(cr, layout)
end
-- tinted pill behind the icon, colored per profile
local ppd_bg = wibox.widget({
	{
		ppd_icon,
		left = 4,
		right = 4,
		widget = wibox.container.margin,
	},
	shape = function(cr, w, h)
		gears.shape.rounded_rect(cr, w, h, 6)
	end,
	widget = wibox.container.background,
})
local ppd_widget = wibox.widget({
	ppd_bg,
	widget = wibox.container.margin,
})
local last_profile

local function update_ppd()
	spawn.easy_async("powerprofilesctl get", function(stdout)
		if not stdout or stdout == "" then
			ppd_widget.visible = false
			return
		end
		local profile = stdout:match("^%s*(.-)%s*$")
		local icon = icons[profile] or icons.balanced
		local color = colors[profile] or palette.text.hex

		ppd_widget.visible = true
		ppd_icon.glyph, ppd_icon.color = icon, color
		ppd_icon:emit_signal("widget::redraw_needed")
		ppd_bg.bg = color .. "33"

		if last_profile and profile ~= last_profile then
			notifications.notify("power_mode", "Power mode", icon .. " " .. (names[profile] or profile))
		end
		last_profile = profile
	end)
end

update_ppd()

spawn.with_line_callback({
	"dbus-monitor",
	"--session",
	"sender=net.hadess.PowerProfiles,type=signal,interface=org.freedesktop.DBus.Properties,member=PropertiesChanged",
}, {
	stdout = function(line)
		if line:match("ActiveProfile") then
			update_ppd()
		end
	end,
})

ppd_widget:connect_signal("button::press", function(_, _, _, button)
	if button ~= 1 then
		return
	end
	spawn.easy_async("powerprofilesctl get", function(stdout)
		local current = stdout:match("^%s*(.-)%s*$")
		local idx
		for i, p in ipairs(profiles) do
			if p == current then
				idx = i
				break
			end
		end
		local next_idx = idx and (idx % #profiles) + 1 or 2
		spawn.easy_async("powerprofilesctl set " .. profiles[next_idx], function()
			update_ppd()
		end)
	end)
end)

return ppd_widget
