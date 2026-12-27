---@diagnostic disable: undefined-field
local awful = require("awful")
local gears = require("gears")
local mocha = require("themes.mocha")
package.cpath = package.cpath .. ";/usr/lib/lua-pam/?.so"
local naughty = require("naughty")
local pam = require("liblua_pam")
local wibox = require("wibox")
local wallpaper = require("lib.wallpaper")
local weather = require("ui.weather")
local notes = require("lib.notes")
local daily_notes = require("lib.daily_notes")
local settings = require("config.settings")
local screenshot = require("lib.screenshot")

local lockscreen = {
	visible = false,
	screen_lock = nil,
	password_widget = nil,
	keygrabber = nil,
}

local function has_mod(modifiers, name)
	for _, m in ipairs(modifiers or {}) do
		if m == name then
			return true
		end
	end
	return false
end

local media_actions = {
	["XF86AudioPlay"] = function()
		awful.spawn({ "playerctl", "play-pause" })
	end,
	["XF86AudioPrev"] = function()
		awful.spawn({ "playerctl", "previous" })
	end,
	["XF86AudioNext"] = function()
		awful.spawn({ "playerctl", "next" })
	end,
	["XF86AudioStop"] = function()
		awful.spawn({ "playerctl", "stop" })
	end,
	["XF86AudioRaiseVolume"] = function()
		awful.spawn({ "pactl", "set-sink-volume", "@DEFAULT_SINK@", "+5%" })
	end,
	["XF86AudioLowerVolume"] = function()
		awful.spawn({ "pactl", "set-sink-volume", "@DEFAULT_SINK@", "-5%" })
	end,
	["XF86AudioMute"] = function()
		awful.spawn({ "pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle" })
	end,
	["XF86AudioMicMute"] = function()
		awful.spawn({ "pactl", "set-source-mute", "@DEFAULT_SOURCE@", "toggle" })
	end,
	["XF86MonBrightnessUp"] = function()
		awful.spawn({ "brightnessctl", "s", "+10%" })
	end,
	["XF86MonBrightnessDown"] = function()
		awful.spawn({ "brightnessctl", "s", "10%-" })
	end,
}

local mocha_colors = {
	mocha.rosewater.hex,
	mocha.flamingo.hex,
	mocha.pink.hex,
	mocha.mauve.hex,
	mocha.red.hex,
	mocha.maroon.hex,
	mocha.peach.hex,
	mocha.yellow.hex,
	mocha.green.hex,
	mocha.teal.hex,
	mocha.sky.hex,
	mocha.sapphire.hex,
	mocha.blue.hex,
	mocha.lavender.hex,
}

local function create_media_box(compact)
	local function constrain_width(child, width)
		return wibox.widget({
			child,
			strategy = "exact",
			width = width,
			widget = wibox.container.constraint,
		})
	end

	local heading = wibox.widget({
		markup = '<span foreground="' .. mocha.text.hex .. '"><b>Now Playing</b></span>',
		font = "Maple Mono NF CN 13",
		halign = "center",
		widget = wibox.widget.textbox,
	})

	local title_box = wibox.widget({
		markup = '<span foreground="' .. mocha.subtext0.hex .. '">No song playing</span>',
		font = "Maple Mono NF CN 12",
		ellipsize = "end",
		halign = "center",
		widget = wibox.widget.textbox,
	})

	local artist_box = wibox.widget({
		markup = " ",
		font = "Maple Mono NF CN 11",
		ellipsize = "end",
		halign = "center",
		widget = wibox.widget.textbox,
	})

	local play_icon = wibox.widget({
		text = "󰐎",
		font = "JetBrainsMono Nerd Font Mono 16",
		halign = "center",
		valign = "center",
		widget = wibox.widget.textbox,
	})

	local function control_button(icon_widget, command)
		local bg = mocha.surface1.hex .. "cc"
		local hover = mocha.surface2.hex .. "cc"
		local btn = wibox.widget({
			{
				icon_widget,
				halign = "center",
				valign = "center",
				widget = wibox.container.place,
			},
			bg = bg,
			shape = function(cr, w, h)
				gears.shape.rounded_rect(cr, w, h, 8)
			end,
			forced_width = 36,
			forced_height = 36,
			widget = wibox.container.background,
		})
		btn:connect_signal("mouse::enter", function()
			btn.bg = hover
		end)
		btn:connect_signal("mouse::leave", function()
			btn.bg = bg
		end)
		btn:connect_signal("button::press", function(_, _, _, button)
			if button == 1 then
				awful.spawn(command)
			end
		end)
		return btn
	end

	local prev_btn = control_button(
		wibox.widget({
			text = "󰒮",
			font = "JetBrainsMono Nerd Font Mono 16",
			halign = "center",
			valign = "center",
			widget = wibox.widget.textbox,
		}),
		{ "playerctl", "previous" }
	)
	local play_btn = control_button(play_icon, { "playerctl", "play-pause" })
	local next_btn = control_button(
		wibox.widget({
			text = "󰒭",
			font = "JetBrainsMono Nerd Font Mono 16",
			halign = "center",
			valign = "center",
			widget = wibox.widget.textbox,
		}),
		{ "playerctl", "next" }
	)

	local content = wibox.widget({
		heading,
		title_box,
		artist_box,
		{
			{
				prev_btn,
				play_btn,
				next_btn,
				spacing = 8,
				layout = wibox.layout.fixed.horizontal,
			},
			halign = "center",
			widget = wibox.container.place,
		},
		spacing = compact and 6 or 8,
		layout = wibox.layout.fixed.vertical,
	})

	local pad_v = compact and 8 or 14
	local media_box = wibox.widget({
		{
			{
				constrain_width(content, 300),
				halign = "center",
				valign = "center",
				widget = wibox.container.place,
			},
			left = 16,
			right = 16,
			top = pad_v,
			bottom = pad_v,
			widget = wibox.container.margin,
		},
		bg = mocha.surface0.hex .. "cc",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 10)
		end,
		widget = wibox.container.background,
	})

	local function update_media()
		awful.spawn.easy_async({
			"playerctl",
			"-a",
			"metadata",
			"--format",
			"{{playerName}}\t{{status}}\t{{artist}}\t{{title}}",
		}, function(stdout)
			if not lockscreen.visible then
				return
			end
			local chosen
			for line in (stdout or ""):gmatch("[^\n]+") do
				local player, status, artist, title = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t(.*)$")
				if player and title and title ~= "" then
					local entry = { status = status, artist = artist, title = title }
					if status == "Playing" then
						chosen = entry
						break
					end
					if not chosen then
						chosen = entry
					end
				end
			end
			if chosen then
				title_box.markup = '<span foreground="'
					.. mocha.text.hex
					.. '">'
					.. gears.string.xml_escape(chosen.title)
					.. "</span>"
				local artist = chosen.artist or ""
				artist_box.markup = artist ~= ""
						and ('<span foreground="'
							.. mocha.subtext0.hex
							.. '">'
							.. gears.string.xml_escape(artist)
							.. "</span>")
					or " "
				play_icon.text = chosen.status == "Playing" and "󰏤" or "󰐎"
			else
				title_box.markup = '<span foreground="' .. mocha.subtext0.hex .. '">No song playing</span>'
				artist_box.markup = " "
				play_icon.text = "󰐎"
			end
		end)
	end

	local media_timer = gears.timer({
		timeout = 1,
		autostart = true,
		call_now = true,
		single_shot = false,
		callback = update_media,
	})

	return media_box, media_timer
end

local function create_lockscreen_calendar(s)
	local function c_margin(child, l, r, t, b)
		return wibox.widget({
			child,
			left = l or 0,
			right = r or 0,
			top = t or 0,
			bottom = b or 0,
			widget = wibox.container.margin,
		})
	end
	local function c_vbox(children, spacing)
		local l = wibox.layout.fixed.vertical()
		l.spacing = spacing or 0
		for _, c in ipairs(children) do
			if c then
				l:add(c)
			end
		end
		return l
	end
	local function c_hbox(children, spacing)
		local l = wibox.layout.fixed.horizontal()
		l.spacing = spacing or 0
		for _, c in ipairs(children) do
			if c then
				l:add(c)
			end
		end
		return l
	end
	local function c_constrain(child, width)
		return wibox.widget({
			child,
			strategy = "exact",
			width = width,
			widget = wibox.container.constraint,
		})
	end

	local function truncate_chars(str, max_chars)
		if max_chars <= 0 then
			return ""
		end
		if utf8 and utf8.len and utf8.len(str) then
			local len = utf8.len(str)
			if not len or len <= max_chars then
				return str
			end
			local cut = utf8.offset(str, max_chars + 1)
			if cut then
				return str:sub(1, cut - 1) .. "…"
			end
		end
		if #str <= max_chars then
			return str
		end
		return str:sub(1, max_chars) .. "…"
	end

	local function collapse(str)
		str = tostring(str or "")
		str = str:gsub("%s+", " ")
		str = str:gsub("^%s+", "")
		str = str:gsub("%s+$", "")
		return str
	end

	local now = os.date("*t")
	local year, month = now.year, now.month
	local compact = (s.geometry and s.geometry.height or 1080) < 900
	local box_w = math.min(380, math.max(280, math.floor((s.geometry.width or 1920) * 0.26)))
	local inner_w = box_w - 32
	local max_entries = compact and 3 or 5

	local title = wibox.widget({
		markup = '<span foreground="'
			.. mocha.text.hex
			.. '"><b>'
			.. os.date("%B %Y", os.time({ year = year, month = month, day = 1, hour = 12 }))
			.. "</b></span>",
		font = "Maple Mono NF CN 13",
		halign = "center",
		widget = wibox.widget.textbox,
	})
	local subtitle = wibox.widget({
		markup = "",
		font = "Maple Mono NF CN 10",
		halign = "center",
		widget = wibox.widget.textbox,
	})
	local list = wibox.layout.fixed.vertical()
	list.spacing = 8
	list:add(wibox.widget({
		markup = '<span foreground="' .. mocha.subtext0.hex .. '">Loading notes...</span>',
		font = "Maple Mono NF CN 11",
		halign = "center",
		widget = wibox.widget.textbox,
	}))

	-- Month grid: weekday header + dates; today filled blue, note days tinted.
	local gap = 3
	local cell_w = math.max(18, math.floor((inner_w - 6 * gap) / 7))
	local cell_h = compact and 22 or 26
	local head_cells = {}
	for _, wd in ipairs({ "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su" }) do
		head_cells[#head_cells + 1] = c_constrain(
			wibox.widget({
				markup = '<span foreground="' .. mocha.overlay1.hex .. '">' .. wd .. "</span>",
				font = "Maple Mono NF CN 9",
				halign = "center",
				widget = wibox.widget.textbox,
			}),
			cell_w
		)
	end
	local offset = (os.date("*t", os.time({ year = year, month = month, day = 1, hour = 12 })).wday + 5) % 7
	local days_in_month = os.date("*t", os.time({ year = year, month = month + 1, day = 0, hour = 12 })).day
	local day_cells = {}
	local grid_rows = {}
	for r = 0, math.ceil((offset + days_in_month) / 7) - 1 do
		local row_cells = {}
		for c = 0, 6 do
			local d = r * 7 + c + 1 - offset
			local cell
			if d >= 1 and d <= days_in_month then
				local is_today = d == now.day
				local num = wibox.widget({
					markup = '<span foreground="'
						.. (is_today and mocha.base.hex or mocha.text.hex)
						.. '">'
						.. d
						.. "</span>",
					font = "Maple Mono NF CN 10",
					halign = "center",
					valign = "center",
					widget = wibox.widget.textbox,
				})
				cell = wibox.widget({
					num,
					bg = is_today and mocha.blue.hex or (mocha.surface0.hex .. "cc"),
					shape = function(cr, w, h)
						gears.shape.rounded_rect(cr, w, h, 6)
					end,
					widget = wibox.container.background,
				})
				day_cells[d] = { cell = cell, num = num, is_today = is_today }
			else
				cell = wibox.widget({ widget = wibox.container.background })
			end
			cell.forced_width = cell_w
			cell.forced_height = cell_h
			row_cells[#row_cells + 1] = cell
		end
		grid_rows[#grid_rows + 1] = c_hbox(row_cells, gap)
	end
	local grid = c_vbox({ c_hbox(head_cells, gap), c_vbox(grid_rows, gap) }, 4)

	local content = c_vbox({ title, grid, subtitle, list }, 8)
	local calendar_box = wibox.widget({
		c_margin(content, 16, 16, 14, 14),
		bg = mocha.surface0.hex .. "cc",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 10)
		end,
		forced_width = box_w,
		widget = wibox.container.background,
	})

	notes.load_all(function(_, map)
		if not lockscreen.visible then
			return
		end
		map = map or {}
		local entries = {}
		for day = 1, days_in_month do
			local key = notes.date_key(year, month, day)
			for _, note in ipairs(notes.for_date(map, key)) do
				entries[#entries + 1] = { key = key, y = year, m = month, d = day, note = note }
			end
		end
		table.sort(entries, function(a, b)
			if a.key ~= b.key then
				return a.key < b.key
			end
			if a.note.mtime ~= b.note.mtime then
				return a.note.mtime < b.note.mtime
			end
			return a.note.id < b.note.id
		end)

		for _, e in ipairs(entries) do
			local info = day_cells[e.d]
			if info and not info.is_today then
				info.cell.bg = mocha.blue.hex .. "40"
				info.num.markup = '<span foreground="' .. mocha.blue.hex .. '"><b>' .. e.d .. "</b></span>"
			end
		end

		list:reset()
		if #entries == 0 then
			subtitle.markup = '<span foreground="' .. mocha.overlay1.hex .. '">0 notes</span>'
			list:add(c_margin(
				wibox.widget({
					markup = '<span foreground="' .. mocha.subtext0.hex .. '">No notes this month</span>',
					font = "Maple Mono NF CN 11",
					halign = "center",
					widget = wibox.widget.textbox,
				}),
				0,
				0,
				6,
				6
			))
			return
		end

		local count_label = tostring(#entries) .. " note" .. (#entries == 1 and "" or "s") .. " this month"
		subtitle.markup = '<span foreground="' .. mocha.overlay1.hex .. '">' .. count_label .. "</span>"
		local max_chars = math.max(20, math.floor((inner_w - 20) / 6))
		for i = 1, math.min(#entries, max_entries) do
			local e = entries[i]
			local note = e.note
			local date_label = os.date("%a %d/%m", os.time({ year = e.y, month = e.m, day = e.d, hour = 12 }))
			local parts = {
				wibox.widget({
					markup = '<span foreground="' .. mocha.blue.hex .. '">' .. date_label .. "</span>",
					font = "Maple Mono NF CN 9",
					halign = "left",
					widget = wibox.widget.textbox,
				}),
				wibox.widget({
					markup = '<span foreground="'
						.. mocha.text.hex
						.. '"><b>'
						.. gears.string.xml_escape(truncate_chars(note.title or "", max_chars))
						.. "</b></span>",
					font = "Maple Mono NF CN 11",
					wrap = "word_char",
					widget = wibox.widget.textbox,
				}),
			}
			local detail = collapse(note.body or "")
			if detail ~= "" then
				parts[#parts + 1] = wibox.widget({
					markup = '<span foreground="'
						.. mocha.subtext0.hex
						.. '">'
						.. gears.string.xml_escape(truncate_chars(detail, max_chars * 2))
						.. "</span>",
					font = "Maple Mono NF CN 10",
					wrap = "word_char",
					widget = wibox.widget.textbox,
				})
			end
			list:add(wibox.widget({
				c_margin(c_vbox(parts, 3), 10, 10, 8, 8),
				bg = mocha.surface1.hex .. "66",
				shape = function(cr, w, h)
					gears.shape.rounded_rect(cr, w, h, 8)
				end,
				widget = wibox.container.background,
			}))
		end
		if #entries > max_entries then
			list:add(wibox.widget({
				markup = '<span foreground="'
					.. mocha.overlay1.hex
					.. '">+'
					.. tostring(#entries - max_entries)
					.. " more notes</span>",
				font = "Maple Mono NF CN 9",
				halign = "center",
				widget = wibox.widget.textbox,
			}))
		end
	end)

	return calendar_box
end

local function create_lockscreen_tasks(s)
	local function t_margin(child, l, r, t, b)
		return wibox.widget({
			child,
			left = l or 0,
			right = r or 0,
			top = t or 0,
			bottom = b or 0,
			widget = wibox.container.margin,
		})
	end
	local function t_vbox(children, spacing)
		local l = wibox.layout.fixed.vertical()
		l.spacing = spacing or 0
		for _, c in ipairs(children) do
			if c then
				l:add(c)
			end
		end
		return l
	end
	local function t_hbox(children, spacing)
		local l = wibox.layout.fixed.horizontal()
		l.spacing = spacing or 0
		for _, c in ipairs(children) do
			if c then
				l:add(c)
			end
		end
		return l
	end
	local function truncate_chars(str, max_chars)
		if max_chars <= 0 then
			return ""
		end
		if utf8 and utf8.len and utf8.len(str) then
			local len = utf8.len(str)
			if not len or len <= max_chars then
				return str
			end
			local cut = utf8.offset(str, max_chars + 1)
			if cut then
				return str:sub(1, cut - 1) .. "…"
			end
		end
		if #str <= max_chars then
			return str
		end
		return str:sub(1, max_chars) .. "…"
	end

	local compact = (s.geometry and s.geometry.height or 1080) < 900
	local box_w = math.min(380, math.max(280, math.floor((s.geometry.width or 1920) * 0.26)))
	local inner_w = box_w - 32
	local max_entries = compact and 3 or 5
	local key = daily_notes.today_key()
	local y, m, d = daily_notes.parse_date_key(key)
	local date_label = y and os.date("%a %d/%m", os.time({ year = y, month = m, day = d, hour = 12 })) or ""
	local tasks = daily_notes.load(key)
	local done_count = 0
	for _, t in ipairs(tasks) do
		if t.done then
			done_count = done_count + 1
		end
	end

	local title = wibox.widget({
		markup = '<span foreground="'
			.. mocha.text.hex
			.. '"><b>Tasks · '
			.. date_label
			.. "</b></span>",
		font = "Maple Mono NF CN 13",
		halign = "center",
		widget = wibox.widget.textbox,
	})
	local subtitle = wibox.widget({
		markup = '<span foreground="' .. mocha.overlay1.hex .. '">'
			.. done_count
			.. "/"
			.. #tasks
			.. " done</span>",
		font = "Maple Mono NF CN 10",
		halign = "center",
		widget = wibox.widget.textbox,
	})
	local list = wibox.layout.fixed.vertical()
	list.spacing = 8
	if #tasks == 0 then
		list:add(t_margin(
			wibox.widget({
				markup = '<span foreground="' .. mocha.subtext0.hex .. '">No tasks today</span>',
				font = "Maple Mono NF CN 11",
				halign = "center",
				widget = wibox.widget.textbox,
			}),
			0,
			0,
			6,
			6
		))
	else
		local max_chars = math.max(14, math.floor((inner_w - 64) / 6))
		for i = 1, math.min(#tasks, max_entries) do
			local t = tasks[i]
			local time_color = t.done and mocha.overlay1.hex or mocha.blue.hex
			local text_color = t.done and mocha.overlay1.hex or mocha.text.hex
			local time_str = t.time ~= "" and t.time or "--:--"
			local time = wibox.widget({
				{
					markup = '<span foreground="' .. time_color .. '"><b>' .. time_str .. "</b></span>",
					font = "Maple Mono NF CN 10",
					halign = "left",
					widget = wibox.widget.textbox,
				},
				strategy = "exact",
				width = 42,
				widget = wibox.container.constraint,
			})
			local check = wibox.widget({
				markup = '<span foreground="'
					.. (t.done and mocha.green.hex or mocha.blue.hex)
					.. '">'
					.. (t.done and "☑" or "☐")
					.. "</span>",
				font = "Maple Mono NF CN 11",
				widget = wibox.widget.textbox,
			})
			local text = wibox.widget({
				markup = '<span foreground="'
					.. text_color
					.. '">'
					.. gears.string.xml_escape(truncate_chars(t.text, max_chars))
					.. "</span>",
				font = "Maple Mono NF CN 11",
				wrap = "word_char",
				widget = wibox.widget.textbox,
			})
			list:add(wibox.widget({
				t_margin(t_hbox({ time, check, text }, 6), 10, 10, 8, 8),
				bg = mocha.surface1.hex .. "66",
				shape = function(cr, w, h)
					gears.shape.rounded_rect(cr, w, h, 8)
				end,
				widget = wibox.container.background,
			}))
		end
		if #tasks > max_entries then
			list:add(wibox.widget({
				markup = '<span foreground="'
					.. mocha.overlay1.hex
					.. '">+'
					.. tostring(#tasks - max_entries)
					.. " more tasks</span>",
				font = "Maple Mono NF CN 9",
				halign = "center",
				widget = wibox.widget.textbox,
			}))
		end
	end

	local content = t_vbox({ title, subtitle, list }, 8)
	return wibox.widget({
		t_margin(content, 16, 16, 14, 14),
		bg = mocha.surface0.hex .. "cc",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 10)
		end,
		forced_width = box_w,
		widget = wibox.container.background,
	})
end

local function create_lockscreen_ui(s)
	-- Main container with wallpaper
	local lock_container = wibox({
		screen = s,
		visible = false,
		ontop = true,
		type = "splash",
		x = s.geometry.x,
		y = s.geometry.y,
		width = s.geometry.width,
		height = s.geometry.height,
		bg = mocha.base.hex,
	})

	-- Wallpaper widget
	local wallpaper_widget = nil
	if gears.filesystem.file_readable(wallpaper.wallpaper_for(s)) then
		wallpaper_widget = wibox.widget({
			image = wallpaper.wallpaper_for(s),
			resize = true,
			widget = wibox.widget.imagebox,
		})
	end

	-- Clock widget
	local clock_widget = wibox.widget({
		format = '<span foreground="' .. mocha.text.hex .. '">%H:%M</span>',
		font = "Maple Mono NF CN 48",
		halign = "center",
		widget = wibox.widget.textclock,
	})

	-- Date widget
	local date_widget = wibox.widget({
		format = '<span foreground="' .. mocha.subtext1.hex .. '">' .. (settings.date_format or "%a %d/%m") .. "</span>",
		font = "Maple Mono NF CN 16",
		halign = "center",
		widget = wibox.widget.textclock,
	})

	-- User label
	local user_label = wibox.widget({
		markup = '<span foreground="' .. mocha.lavender.hex .. '">' .. (os.getenv("USER") or "user") .. "</span>",
		font = "Maple Mono NF CN 20",
		halign = "center",
		widget = wibox.widget.textbox,
	})

	local indicator_color = mocha.surface0.hex .. "cc"
	local indicator_widget = wibox.widget({
		{
			{
				text = "",
				font = "JetBrainsMono Nerd Font Mono 48",
				halign = "center",
				widget = wibox.widget.textbox,
			},
			id = "lock_icon",
			widget = wibox.container.place,
		},
		bg = indicator_color,
		shape = gears.shape.circle,
		forced_width = 100,
		forced_height = 100,
		id = "indicator_bg",
		widget = wibox.container.background,
	})

	-- Status message
	local status_message = wibox.widget({
		markup = "",
		font = "Maple Mono NF CN 12",
		halign = "center",
		widget = wibox.widget.textbox,
	})

	-- Container for the whole lock UI with semi-transparent background
	local ui_container = wibox.widget({
		{
			clock_widget,
			date_widget,
			{
				height = 50,
				widget = wibox.container.background,
			},
			user_label,
			{
				height = 30,
				widget = wibox.container.background,
			},
			indicator_widget,
			{
				height = 20,
				widget = wibox.container.background,
			},
			status_message,
			layout = wibox.layout.fixed.vertical,
		},
		bg = mocha.surface0.hex .. "cc",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 20)
		end,
		widget = wibox.container.background,
	})

	local compact = (s.geometry and s.geometry.height or 1080) < 900
	local media_box, media_timer = create_media_box(compact)
	local vmargin = compact and 20 or 50
	local calendar_box = nil
	local tasks_box = nil
	if (s.geometry.width or 0) >= 1000 then
		calendar_box = create_lockscreen_calendar(s)
		tasks_box = create_lockscreen_tasks(s)
	end

	-- Weather, lock block and media player; the outer place keeps the whole
	-- column centered and fixed.vertical keeps all three boxes aligned.
	local column = wibox.widget({
		weather.create_box(true, "cc"),
		ui_container,
		media_box,
		spacing = compact and 10 or 16,
		layout = wibox.layout.fixed.vertical,
	})

	local stack = wibox.layout.stack()
	if wallpaper_widget then
		stack:add(wibox.widget({
			wallpaper_widget,
			valign = "center",
			halign = "center",
			widget = wibox.container.place,
		}))
	end
	-- expand="outside": the column keeps its width and stays centered; the left
	-- slot gets the remaining half, and centering the calendar in it makes the
	-- gap edge->calendar equal to calendar->column at any screen/box size.
	local left_slot = calendar_box
			and wibox.widget({
				calendar_box,
				valign = "center",
				halign = "center",
				widget = wibox.container.place,
			})
		or nil
	local middle_slot = wibox.widget({
		{
			column,
			top = vmargin,
			bottom = vmargin,
			widget = wibox.container.margin,
		},
		valign = "center",
		halign = "center",
		widget = wibox.container.place,
	})
	local right_slot = tasks_box
			and wibox.widget({
				tasks_box,
				valign = "center",
				halign = "center",
				widget = wibox.container.place,
			})
		or nil
	local row = wibox.layout.align.horizontal(left_slot, middle_slot, right_slot)
	row.expand = "outside"
	stack:add(row)

	if wallpaper_widget then
		lock_container:set_widget(stack)
	else
		lock_container:set_widget(wibox.widget({
			stack,
			widget = wibox.container.background,
			bg = mocha.base.hex,
		}))
	end

	return lock_container, indicator_widget, status_message, media_timer
end

local function authenticate(password)
	if not pam or not pam.auth_current_user then
		naughty.notification({
			title = "Cannot load PAM module",
			urgency = "critical",
		})
		return false
	end

	local ok, result = pcall(function()
		return pam.auth_current_user(password)
	end)

	if not ok then
		naughty.notification({
			title = "PAM Error",
			urgency = "critical",
		})
		return false
	end

	return result
end

function lockscreen.show()
	if lockscreen.visible then
		return
	end

	lockscreen.visible = true
	lockscreen.paused = false

	-- Close anything a popup may have left open above the lock.
	for _, name in ipairs({
		"config.dashboard",
		"wibar.widget.calendar",
		"config.notification_center",
		"config.keybinds_help",
	}) do
		local ok, mod = pcall(require, name)
		if ok and mod and mod.hide then
			pcall(mod.hide)
		end
	end
	-- Only one X keyboard grab can exist; a stale one would swallow the password.
	if awful.keygrabber.current_instance then
		pcall(function()
			awful.keygrabber.current_instance:stop()
		end)
	end
	-- No notification popups over the lock.
	lockscreen.naughty_was_suspended = naughty.suspended
	naughty.suspended = true

	-- Store current screen
	local current_screen = awful.screen.focused()

	-- Create lockscreen for each screen
	lockscreen.screens = {}
	lockscreen.password = ""

	---@diagnostic disable-next-line: undefined-global
	for s in screen do
		local lock_ui, indicator_widget, status_widget, media_timer = create_lockscreen_ui(s)
		lock_ui.visible = true

		table.insert(lockscreen.screens, {
			ui = lock_ui,
			indicator_widget = indicator_widget,
			status_widget = status_widget,
			media_timer = media_timer,
		})

		if s == current_screen then
			lockscreen.main_screen = #lockscreen.screens
		end
	end

	local function update_status(message, is_error)
		if not lockscreen.screens then
			return
		end
		for _, screen_lock in ipairs(lockscreen.screens) do
			pcall(function()
				if is_error then
					screen_lock.status_widget.markup = '<span foreground="'
						.. mocha.red.hex
						.. '">'
						.. message
						.. "</span>"
				else
					screen_lock.status_widget.markup = '<span foreground="'
						.. mocha.green.hex
						.. '">'
						.. message
						.. "</span>"
				end
			end)
		end
	end

	local function update_indicator()
		if not lockscreen.screens then
			return
		end
		for _, screen_lock in ipairs(lockscreen.screens) do
			pcall(function()
				if screen_lock.indicator_widget then
					local random_color = mocha_colors[math.random(#mocha_colors)]
					while random_color == screen_lock.indicator_widget.fg do
						random_color = mocha_colors[math.random(#mocha_colors)]
					end
					screen_lock.indicator_widget.fg = random_color
				end
			end)
		end
	end

	local function try_unlock()
		update_status("Unlocking btw...", false)
		local ok = pcall(function()
			if authenticate(lockscreen.password) then
				lockscreen.hide()
			else
				lockscreen.password = ""
				update_indicator()
				update_status("Wrong password!", true)
			end
		end)
		if not ok then
			-- Fail closed: keep the lockscreen and the keyboard grab.
			lockscreen.password = ""
			update_indicator()
			update_status("Unlock error, try again", true)
		end
	end

	update_indicator()

	lockscreen.monitor_off_timer = gears.timer({
		timeout = 10,
		autostart = false,
		single_shot = true,
		callback = function()
			awful.spawn.with_shell("xset dpms force off")
		end,
	})

	local function start_keygrabber()
		if not lockscreen.keygrabber or lockscreen.paused or not lockscreen.visible then
			return
		end
		pcall(function()
			lockscreen.keygrabber:start()
		end)
		if lockscreen.keygrabber.grabber then
			return
		end
		-- Another client still holds the keyboard; retry shortly.
		gears.timer.start_new(0.5, function()
			if not lockscreen.visible or not lockscreen.keygrabber or lockscreen.paused then
				return false
			end
			pcall(function()
				lockscreen.keygrabber:start()
			end)
			return lockscreen.keygrabber.grabber == nil
		end)
	end

	local function resume_keygrabber()
		if not lockscreen.visible or lockscreen.paused then
			return
		end
		start_keygrabber()
		local t = lockscreen.monitor_off_timer
		if t then
			if t.started then
				t:again()
			else
				t:start()
			end
		end
	end

	local function interactive_screenshot()
		lockscreen.paused = true
		if lockscreen.monitor_off_timer then
			lockscreen.monitor_off_timer:stop()
		end
		if lockscreen.keygrabber then
			pcall(function()
				lockscreen.keygrabber:stop()
			end)
		end
		local resumed = false
		local function resume()
			if resumed then
				return
			end
			resumed = true
			gears.timer.delayed_call(function()
				lockscreen.paused = false
				resume_keygrabber()
			end)
		end
		local ok, ss = pcall(screenshot.interactive)
		if not ok or not ss then
			resume()
			return
		end
		ss:connect_signal("snipping::cancelled", resume)
		ss:connect_signal("file::saved", resume)
	end

	lockscreen.keygrabber = awful.keygrabber({
		autostart = false,
		stop_key = nil,
		stop_event = nil,
		keypressed_callback = function(self, modifiers, key, event)
			local t = lockscreen.monitor_off_timer
			if t then
				if t.started then
					t:again()
				else
					t:start()
				end
			end
			if key == "Print" then
				screenshot.fullscreen()
			elseif key:lower() == "s" and has_mod(modifiers, "Mod4") and has_mod(modifiers, "Shift") then
				interactive_screenshot()
			elseif key:lower() == "s" and has_mod(modifiers, "Mod4") and has_mod(modifiers, "Control") then
				screenshot.fullscreen()
			elseif media_actions[key] then
				media_actions[key]()
			elseif key == "BackSpace" then
				if #lockscreen.password > 0 then
					lockscreen.password = lockscreen.password:sub(1, -2)
					update_indicator()
				end
			elseif #key == 1 then
				lockscreen.password = lockscreen.password .. key
				update_indicator()
			end
		end,
		keyreleased_callback = function(self, modifiers, key, event)
			if key == "Return" or key == "KP_Enter" then
				try_unlock()
			end
		end,
		stop_callback = function(self)
			if lockscreen.paused then
				return
			end
			naughty.notification({
				title = "Session Manager",
				message = "Welcome back " .. os.getenv("USER"),
				app_icon = "im-user-online",
			})
			awful.spawn({ "physlock", "-L" })
		end,
		start_callback = function(self)
			if lockscreen.paused then
				return
			end
			awful.spawn({ "physlock", "-l" })
		end,
	})

	start_keygrabber()
	lockscreen.monitor_off_timer:start()
	-- Blank again if the mouse wakes the monitor (the timer only sees keys)
	awful.spawn("xset dpms 30 30 30", false)
end

function lockscreen.hide()
	if not lockscreen.visible then
		return
	end

	lockscreen.visible = false
	lockscreen.paused = false
	awful.spawn("xset dpms 0 0 0", false)
	if lockscreen.keygrabber then
		pcall(function()
			lockscreen.keygrabber:stop()
		end)
		lockscreen.keygrabber = nil
	end

	if lockscreen.screens then
		for _, screen_lock in ipairs(lockscreen.screens) do
			pcall(function()
				if screen_lock.media_timer then
					screen_lock.media_timer:stop()
					screen_lock.media_timer = nil
				end
				if screen_lock.ui then
					screen_lock.ui.visible = false
					screen_lock.ui:destroy()
					screen_lock.ui = nil
				end
			end)
		end
		lockscreen.screens = {}
		lockscreen.screens = nil
	end

	if lockscreen.monitor_off_timer then
		lockscreen.monitor_off_timer:stop()
		lockscreen.monitor_off_timer = nil
	end

	lockscreen.password = ""
	lockscreen.main_screen = nil

	if lockscreen.naughty_was_suspended ~= nil then
		naughty.suspended = lockscreen.naughty_was_suspended
		lockscreen.naughty_was_suspended = nil
	end

	collectgarbage("collect")
end

-- Lock before every suspend, whatever triggered it.
awful.spawn.with_line_callback({
	"dbus-monitor",
	"--system",
	"type='signal',interface='org.freedesktop.login1.Manager',member='PrepareForSleep'",
}, {
	stdout = function(line)
		if line:find("boolean true", 1, true) then
			lockscreen.show()
		end
	end,
})

return lockscreen
