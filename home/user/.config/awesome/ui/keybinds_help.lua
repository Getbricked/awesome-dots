---@diagnostic disable: undefined-global
local awful = require("awful")
local gears = require("gears")
local theme = require("themes.theme")
local palette = require("themes.mocha")
local wibox = require("wibox")
local popup = require("lib.popup")
local xresources = require("beautiful.xresources")
local dpi = xresources.apply_dpi

local M = {}

local box = nil
local visible = false

-- {title, {{keys, action}, ...}}; keys == "" renders an indented plain line
local sections_left = {
	{ "Launchers", {
		{ "Mod + Return", "Terminal" },
		{ "Mod + d", "App launcher (rofi)" },
		{ "Mod + e", "File manager (thunar)" },
		{ "Mod + b", "Browser (about:blank)" },
		{ "Mod + v", "Volume control (pavucontrol)" },
		{ "Mod + Alt + v", "Clipboard menu (clipmenu)" },
	} },
	{ "Windows", {
		{ "Mod + f", "Toggle fullscreen" },
		{ "Mod + q", "Close window gracefully" },
		{ "Mod + Shift + q", "Force kill window (SIGKILL)" },
		{ "Mod + space", "Toggle floating / centered" },
		{ "Mod + Shift + space", "Cycle tiling layouts" },
		{ "Mod + s", "Stream-park current tag" },
	} },
	{ "Focus & Navigation", {
		{ "Alt + Tab", "Window switcher (current tag, hold Alt)" },
		{ "Mod + Tab", "Tag switcher (occupied tags, hold Mod)" },
		{ "Mod + Arrows", "Focus window in direction" },
		{ "Mod + Escape", "Jump to previous tag" },
	} },
	{ "Tags (Workspaces)", {
		{ "Mod + 1-9", "Switch to tag N" },
		{ "Mod + Shift + 1-9", "Move window to tag N and switch" },
		{ "Mod + Ctrl + Shift + 1-9", "Toggle window on tag N" },
	} },
	{ "Layouts", {
		{ "Mod + Numpad 1-9", "Set layout by index" },
	} },
	{ "Mouse", {
		{ "", "Right-click on desktop: app launcher (rofi)" },
		{ "", "Left-click date/time: calendar" },
		{ "", "Right-click date/time: notification center" },
		{ "", "Scroll on desktop: previous/next tag" },
		{ "", "Mod + Left click: move window" },
		{ "", "Mod + Right click: resize window" },
	} },
}

local sections_right = {
	{ "Resize & Master", {
		{ "Mod + Shift + Left/Right", "Master width / resize window" },
		{ "Mod + Shift + Up/Down", "Master clients / resize window" },
	} },
	{ "Swap & Move Between Screens", {
		{ "Mod + Alt + Left/Right", "Swap window with neighbor (cross-screen)" },
		{ "Mod + Ctrl + Left/Right", "Move window to adjacent tag/screen" },
	} },
	{ "Media & Hardware", {
		{ "Brightness Up/Down", "Brightness +/-10%" },
		{ "Audio Raise/Lower", "Volume +/-5%" },
		{ "Audio Mute / MicMute", "Toggle mute" },
		{ "Audio Play/Pause", "Play/Pause (playerctl)" },
		{ "Audio Prev/Next", "Previous/Next track" },
		{ "Audio Stop", "Stop playback" },
		{ "Touchpad Toggle", "Disable touchpad" },
		{ "WLAN / Bluetooth", "Toggle Wi-Fi / restart Bluetooth" },
		{ "Sleep", "Suspend" },
	} },
	{ "Screen Capture", {
		{ "Print / Mod + Ctrl + s", "Fullscreen screenshot (clipboard)" },
		{ "Mod + Shift + s", "Interactive screenshot (clipboard)" },
	} },
	{ "System", {
		{ "Mod + Ctrl + r", "Restart AwesomeWM" },
		{ "Mod + Ctrl + q", "Quit AwesomeWM" },
		{ "Mod + l", "Lock screen" },
		{ "Mod + n", "Daily notes" },
		{ "Mod + Shift + n", "Nightmode menu" },
		{ "Mod + a", "Dashboard" },
		{ "Mod + p", "Notification center" },
		{ "Mod + c", "Calendar" },
		{ "Mod + w", "Wallpaper picker" },
		{ "Mod + Shift + b", "Toggle top bar (wibar)" },
		{ "Mod + h", "This help" },
	} },
}

local function esc(s)
	return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local section_colors = {
	palette.pink.hex,
	palette.peach.hex,
	palette.green.hex,
	palette.sky.hex,
	palette.mauve.hex,
	palette.yellow.hex,
	palette.red.hex,
	palette.teal.hex,
	palette.lavender.hex,
	palette.maroon.hex,
	palette.blue.hex,
	palette.rosewater.hex,
}

local function column_markup(sections, color_offset)
	local parts = {}
	for si, sec in ipairs(sections) do
		local color = section_colors[((si - 1 + color_offset) % #section_colors) + 1]
		parts[#parts + 1] = string.format(
			'<span foreground="%s" size="larger"><b>%s</b></span>\n',
			color,
			esc(sec[1])
		)
		for _, row in ipairs(sec[2]) do
			if row[1] == "" then
				parts[#parts + 1] = string.format(
					'  <span foreground="%s">%s</span>\n',
					palette.subtext0.hex,
					esc(row[2])
				)
			else
				parts[#parts + 1] = string.format(
					'<span foreground="%s"><b>%s</b></span>  <span foreground="%s">%s</span>\n',
					color,
					esc(row[1] .. string.rep(" ", math.max(1, 26 - #row[1]))),
					palette.text.hex,
					esc(row[2])
				)
			end
		end
		parts[#parts + 1] = "\n"
	end
	return table.concat(parts)
end

local function create()
	local s = awful.screen.focused()
	local geo = s.geometry
	local width = math.floor(geo.width * 0.6)
	local height = math.floor(geo.height * 0.7)

	box = wibox({
		screen = s,
		width = width,
		height = height,
		x = math.floor(geo.width / 2 - width / 2),
		y = math.floor(geo.height / 2 - height / 2),
		ontop = true,
		visible = false,
		bg = "#000000cc",
		fg = "#ffffff",
		border_width = 2,
		border_color = theme.focus,
		type = "dock",
		shape = gears.shape.rounded_rect,
	})

	local function text_widget(markup)
		return {
			{
				markup = markup,
				font = "monospace 10",
				widget = wibox.widget.textbox,
			},
			fg = "#ffffff",
			widget = wibox.container.background,
		}
	end

	box:setup({
		{
			{
				text_widget(column_markup(sections_left, 0)),
				text_widget(column_markup(sections_right, #sections_left)),
				spacing = dpi(24),
				layout = wibox.layout.fixed.horizontal,
			},
			halign = "center",
			valign = "top",
			widget = wibox.container.place,
		},
		margins = dpi(20),
		widget = wibox.container.margin,
	})
end

function M.show()
	if not box then
		create()
	end
	popup.show(box, M.hide)
	box.visible = true
	visible = true
end

function M.hide()
	if box then
		box.visible = false
	end
	popup.hide()
	visible = false
end

function M.toggle()
	if visible then
		M.hide()
	else
		M.show()
	end
end

return M
