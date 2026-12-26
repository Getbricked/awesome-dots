local awful = require("awful")
local wibox = require("wibox")
local gears = require("gears")
local theme = require("themes.theme")
local palette = require("themes.mocha")
local popup = require("lib.popup")
local passthrough = require("lib.key_passthrough")
local animation = require("lib.animation")
local anim_cfg = require("config.animation")
local notes = require("lib.notes")

local M = {}

local FONT = theme.font
local FONT_TITLE = "monospace bold 13"
local FONT_SUB = "monospace bold 10"
local FONT_SMALL = "monospace bold 9"
local ALPHA = "E6"

local C = {
	base = palette.base.hex,
	surface0 = palette.surface0.hex,
	surface1 = palette.surface1.hex,
	surface2 = palette.surface2.hex,
	text = palette.text.hex,
	subtext = palette.subtext0.hex,
	overlay = palette.overlay1.hex,
	blue = palette.blue.hex,
	sky = palette.sky.hex,
	green = palette.green.hex,
	red = palette.red.hex,
	yellow = palette.yellow.hex,
	lavender = palette.lavender.hex,
	pink = palette.pink.hex,
}

local CAL_ICON = "\u{F073}"
local WEEKDAYS = { "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su" }

local panel, visible = nil, false
local keygrabber

local function today_parts()
	local t = os.date("*t")
	return t.year, t.month, t.day
end

local init_y, init_m, init_d = today_parts()

local state = {
	view = "month",
	cur_y = init_y,
	cur_m = init_m,
	selected_y = init_y,
	selected_m = init_m,
	selected_d = init_d,
	notes = {},
	loading = false,
	message = nil,
	help_full = false,
	editor = nil,
	confirm = nil,
	agenda_offset = 0,
	day_note_offset = 0,
	agenda_max = 3,
	day_max = 3,
	data_gen = 0,
	notes_gen = 0,
}

local render, reload_notes, open_editor_new, open_editor_note, save_editor, cancel_editor
local open_confirm, do_confirm, cancel_confirm, back, close_panel, handle_key
local goto_today, change_month, move_selected_days, handle_enter, delete_first_or_confirm
local scroll_agenda, scroll_day_notes, toggle_view

local function esc(s)
	return gears.string.xml_escape(tostring(s or ""))
end

local function margin(child, l, r, t, b)
	return wibox.widget({
		child,
		left = l or 0,
		right = r or 0,
		top = t or 0,
		bottom = b or 0,
		widget = wibox.container.margin,
	})
end

local function card(child, bg_color, radius, pad)
	pad = pad or 10
	local m = type(pad) == "table" and pad or { left = pad, right = pad, top = pad, bottom = pad }
	local inner = margin(
		child,
		m.left or m[1] or 0,
		m.right or m[1] or 0,
		m.top or m[2] or 0,
		m.bottom or m[2] or 0
	)
	return wibox.widget({
		inner,
		bg = bg_color,
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, radius or 10)
		end,
		widget = wibox.container.background,
	})
end

local function textbox(markup, font, opts)
	opts = opts or {}
	local w = wibox.widget.textbox()
	w.markup = markup or ""
	w.font = font or FONT
	w.valign = "center"
	if opts.ellipsize then
		w.ellipsize = opts.ellipsize
	end
	if opts.wrap then
		w.wrap = opts.wrap
	end
	if opts.halign then
		w.halign = opts.halign
	end
	return w
end

local function plain(text, fg, font, opts)
	opts = opts or {}
	local escaped = esc(text)
	local markup = fg and ("<span foreground='" .. fg .. "'>" .. escaped .. "</span>") or escaped
	return textbox(markup, font, opts)
end

local function centered_plain(text, fg, font, opts)
	opts = opts or {}
	opts.halign = "center"
	return plain(text, fg, font, opts)
end

local function glyph(g, color, size)
	local font = "JetBrainsMono Nerd Font Mono " .. tostring(size or 14)
	local markup = "<span font='" .. font .. "' foreground='" .. color .. "'>" .. g .. "</span>"
	return textbox(markup, FONT)
end

local function vbox(children, spacing)
	local l = wibox.layout.fixed.vertical()
	l.spacing = spacing or 0
	for _, c in ipairs(children) do
		if c then
			l:add(c)
		end
	end
	return l
end

local function hbox(children, spacing)
	local l = wibox.layout.fixed.horizontal()
	l.spacing = spacing or 0
	for _, c in ipairs(children) do
		if c then
			l:add(c)
		end
	end
	return l
end

local function place(child, halign, valign)
	return wibox.widget({
		child,
		halign = halign or "center",
		valign = valign or "top",
		widget = wibox.container.place,
	})
end

local function constrain_width(child, width)
	return wibox.widget({
		child,
		strategy = "exact",
		width = width,
		widget = wibox.container.constraint,
	})
end

local function constrain_height(child, height)
	return wibox.widget({
		child,
		strategy = "exact",
		height = height,
		widget = wibox.container.constraint,
	})
end

local function right_align(child)
	local empty1 = wibox.widget.textbox()
	local empty2 = wibox.widget.textbox()
	return wibox.widget({
		empty1,
		empty2,
		child,
		layout = wibox.layout.align.horizontal,
	})
end

local function badge(text, fg, bg, font)
	return card(margin(plain(text, fg, font or FONT_SMALL), 6, 6, 2, 2), bg or (fg .. "26"), 6, 0)
end

local function pill_button(label, opts, onclick)
	opts = opts or {}
	local txt = plain(label, opts.fg or C.text, opts.font or FONT, nil)
	local bgc = opts.bg or (C.surface0 .. ALPHA)
	local hover = opts.hover or (C.surface1 .. ALPHA)
	local content = margin(txt, opts.padx or 9, opts.padx or 9, opts.pady or 5, opts.pady or 5)
	local w = card(content, bgc, opts.radius or 6, 0)
	w:connect_signal("mouse::enter", function()
		w.bg = hover
	end)
	w:connect_signal("mouse::leave", function()
		w.bg = bgc
	end)
	w:connect_signal("button::press", function(_, _, _, button)
		if button == 1 and onclick then
			onclick()
		end
	end)
	return w
end

local function hint_chip(key, label, onclick)
	local keycap = card(margin(plain(key, C.text, FONT_SMALL), 4, 4, 1, 1), C.surface1 .. ALPHA, 4, 0)
	local lbl = plain(label, C.subtext, FONT_SMALL)
	local content = hbox({ keycap, lbl }, 4)
	local bgc = C.surface0 .. ALPHA
	local hover = C.surface1 .. ALPHA
	local w = card(margin(content, 4, 6, 2, 2), bgc, 6, 0)
	if onclick then
		w:connect_signal("mouse::enter", function()
			w.bg = hover
		end)
		w:connect_signal("mouse::leave", function()
			w.bg = bgc
		end)
		w:connect_signal("button::press", function(_, _, _, button)
			if button == 1 then
				onclick()
			end
		end)
	end
	return w
end

local function header_button(label, fg, onclick)
	fg = fg or C.text
	return pill_button(label, {
		fg = fg,
		bg = fg .. "26",
		hover = fg .. "40",
		font = FONT_SUB,
		padx = 8,
		pady = 4,
	}, onclick)
end

local function nav_button(label, onclick)
	return pill_button(label, {
		fg = C.lavender,
		bg = C.lavender .. "26",
		hover = C.lavender .. "40",
		font = FONT_TITLE,
		padx = 8,
		pady = 2,
	}, onclick)
end

local function modal_width()
	return math.max(360, math.min(600, (panel and panel.width or 1000) - 160))
end

local function drop_last_char(s)
	if s == "" then
		return s
	end
	if utf8 and utf8.len and utf8.len(s) then
		local pos = utf8.offset(s, -1)
		if pos then
			return s:sub(1, pos - 1)
		end
	end
	return s:sub(1, -2)
end

local function truncate_chars(s, max_chars)
	if max_chars <= 0 then
		return ""
	end
	if utf8 and utf8.len and utf8.len(s) then
		local len = utf8.len(s)
		if not len or len <= max_chars then
			return s
		end
		local cut = utf8.offset(s, max_chars + 1)
		if cut then
			return s:sub(1, cut - 1) .. "…"
		end
	end
	if #s <= max_chars then
		return s
	end
	return s:sub(1, max_chars) .. "…"
end

local keysym_char = {
	space = " ",
	exclam = "!",
	quotedbl = '"',
	numbersign = "#",
	dollar = "$",
	percent = "%",
	ampersand = "&",
	apostrophe = "'",
	parenleft = "(",
	parenright = ")",
	asterisk = "*",
	plus = "+",
	comma = ",",
	minus = "-",
	period = ".",
	slash = "/",
	colon = ":",
	semicolon = ";",
	less = "<",
	equal = "=",
	greater = ">",
	question = "?",
	at = "@",
	bracketleft = "[",
	backslash = "\\",
	bracketright = "]",
	asciicircum = "^",
	underscore = "_",
	grave = "`",
	braceleft = "{",
	bar = "|",
	braceright = "}",
	asciitilde = "~",
	KP_Add = "+",
	KP_Subtract = "-",
	KP_Multiply = "*",
	KP_Divide = "/",
	KP_Decimal = ".",
}

local function key_char(mods, key)
	if keysym_char[key] then
		return keysym_char[key]
	end
	if #key == 1 then
		if mods.Shift and key:match("%l") then
			return key:upper()
		end
		return key
	end
	return nil
end

local function days_in_month(y, m)
	local t = os.date("*t", os.time({ year = y, month = m + 1, day = 0, hour = 12 }))
	return t.day
end

local function weekday_monday(y, m, d)
	local t = os.date("*t", os.time({ year = y, month = m, day = d, hour = 12 }))
	return (t.wday + 5) % 7
end

local function add_days(y, m, d, delta)
	local t = os.date("*t", os.time({ year = y, month = m, day = d + delta, hour = 12 }))
	return t.year, t.month, t.day
end

local function shift_month(y, m, delta)
	m = m + delta
	while m < 1 do
		m = m + 12
		y = y - 1
	end
	while m > 12 do
		m = m - 12
		y = y + 1
	end
	return y, m
end

local function format_month(y, m)
	return os.date("%B %Y", os.time({ year = y, month = m, day = 1, hour = 12 }))
end

local function format_date_long(y, m, d)
	return os.date("%A, %d %B %Y", os.time({ year = y, month = m, day = d, hour = 12 }))
end

local function format_date_short(y, m, d)
	return os.date("%a %d/%m", os.time({ year = y, month = m, day = d, hour = 12 }))
end

local function month_cells(y, m)
	local offset = weekday_monday(y, m, 1)
	local cells = {}
	for i = 0, 41 do
		local cy, cm, cd = add_days(y, m, 1, i - offset)
		cells[#cells + 1] = {
			y = cy,
			m = cm,
			d = cd,
			key = notes.date_key(cy, cm, cd),
			in_month = (cy == y and cm == m),
		}
	end
	return cells
end

local function notes_for(key)
	return notes.for_date(state.notes, key)
end

local function preview_of(note)
	local body = (note.body or ""):gsub("%s+", " ")
	body = notes.trim(body)
	return body
end

local function is_selected(y, m, d)
	return state.selected_y == y and state.selected_m == m and state.selected_d == d
end

local function is_today(y, m, d)
	local ty, tm, td = today_parts()
	return ty == y and tm == m and td == d
end

local function set_message(text, color)
	state.message = { text = text, color = color or C.subtext }
	render()
end

local function set_selected(y, m, d, sync_month)
	state.selected_y, state.selected_m, state.selected_d = y, m, d
	if sync_month then
		state.cur_y, state.cur_m = y, m
	end
	state.day_note_offset = 0
end

local function close_editor()
	state.editor = nil
	state.view = "month"
	state.confirm = nil
end

reload_notes = function(after)
	state.notes_gen = (state.notes_gen or 0) + 1
	local gen = state.notes_gen
	local dg = state.data_gen
	state.loading = true
	notes.load_all(function(err, map)
		if dg ~= state.data_gen or gen ~= state.notes_gen then
			return
		end
		state.loading = false
		if err then
			state.message = { text = "Could not load notes: " .. tostring(err), color = C.red }
		else
			state.notes = map or {}
		end
		if after then
			after()
		end
		render()
	end)
end

local function build_agenda_groups()
	local ty, tm, td = today_parts()
	local today_key = notes.date_key(ty, tm, td)
	local keyset = {}
	for key, list in pairs(state.notes) do
		if #list > 0 and key >= today_key then
			keyset[key] = true
		end
		for _, n in ipairs(list) do
			if n.repeat_yearly then
				local okey = notes.yearly_occurrence_key(key, ty, tm, td)
				if okey and okey >= today_key then
					keyset[okey] = true
				end
			end
		end
	end
	local keys = {}
	for key in pairs(keyset) do
		keys[#keys + 1] = key
	end
	table.sort(keys)
	local groups = {}
	for _, key in ipairs(keys) do
		local y, m, d = notes.parse_date_key(key)
		local list = notes_for(key)
		if y and #list > 0 then
			groups[#groups + 1] = {
				key = key,
				y = y,
				m = m,
				d = d,
				notes = list,
			}
		end
	end
	return groups
end

local function render_header()
	local left = hbox({
		glyph(CAL_ICON, C.blue, 16),
		plain("Calendar", C.text, FONT_TITLE),
	}, 8)

	local center = hbox({
		header_button("Today", C.green, function()
			goto_today()
		end),
		nav_button("‹", function()
			change_month(-1)
		end),
		plain(format_month(state.cur_y, state.cur_m), C.text, FONT_TITLE),
		nav_button("›", function()
			change_month(1)
		end),
	}, 8)

	local function view_btn(label, target)
		local selected = state.view == target
		local fg = selected and C.blue or C.subtext
		local bg = selected and (C.blue .. "26") or (C.surface0 .. ALPHA)
		local hover = selected and (C.blue .. "40") or (C.surface1 .. ALPHA)
		return pill_button(label, {
			fg = fg,
			bg = bg,
			hover = hover,
			font = FONT_SUB,
			padx = 9,
			pady = 4,
		}, function()
			state.view = target
			if target == "agenda" then
				state.agenda_offset = 0
			end
			state.message = nil
			render()
		end)
	end

	local right = hbox({
		view_btn("Month", "month"),
		view_btn("Agenda", "agenda"),
		header_button("Close", C.subtext, function()
			close_panel()
		end),
	}, 6)

	local row = wibox.widget({
		left,
		place(center, "center", "center"),
		right,
		layout = wibox.layout.align.horizontal,
	})
	return constrain_height(row, 30)
end

local function render_mini_month(sidebar_w)
	local inner_w = sidebar_w - 24
	local gap = 2
	local cell_w = math.max(16, math.floor((inner_w - 6 * gap) / 7))
	local cell_h = 22

	local title = plain(format_month(state.cur_y, state.cur_m), C.text, FONT_SUB)
	local head_cells = {}
	for _, wd in ipairs(WEEKDAYS) do
		head_cells[#head_cells + 1] = constrain_width(centered_plain(wd, C.overlay, FONT_SMALL), cell_w)
	end
	local head = hbox(head_cells, gap)

	local rows = {}
	local cells = month_cells(state.cur_y, state.cur_m)
	for r = 0, 5 do
		local row_cells = {}
		for c = 0, 6 do
			local cell = cells[r * 7 + c + 1]
			if cell and cell.in_month then
				local sel = is_selected(cell.y, cell.m, cell.d)
				local today = is_today(cell.y, cell.m, cell.d)
				local has_notes = #notes_for(cell.key) > 0
				local bgc
				local fg
				if today then
					bgc = C.blue
					fg = C.base
				elseif sel then
					bgc = C.blue .. "4D"
					fg = C.text
				elseif has_notes then
					bgc = C.blue .. "26"
					fg = C.blue
				else
					bgc = C.base .. "4D"
					fg = C.subtext
				end
				local hover = C.surface1 .. ALPHA
				local cell_widget = card(
					margin(centered_plain(tostring(cell.d), fg, FONT_SMALL), 0, 0, 0, 0),
					bgc,
					5,
					0
				)
				cell_widget.forced_width = cell_w
				cell_widget.forced_height = cell_h
				local cy, cm, cd = cell.y, cell.m, cell.d
				cell_widget:connect_signal("mouse::enter", function()
					if not sel and not today then
						cell_widget.bg = hover
					end
				end)
				cell_widget:connect_signal("mouse::leave", function()
					if not sel and not today then
						cell_widget.bg = bgc
					end
				end)
				cell_widget:connect_signal("button::press", function(_, _, _, button)
					if button == 1 then
						set_selected(cy, cm, cd, true)
						state.view = "month"
						render()
					end
				end)
				row_cells[#row_cells + 1] = cell_widget
			else
				local blank = wibox.widget({
					bg = C.base .. "00",
					widget = wibox.container.background,
				})
				blank.forced_width = cell_w
				blank.forced_height = cell_h
				row_cells[#row_cells + 1] = blank
			end
		end
		rows[#rows + 1] = hbox(row_cells, gap)
	end

	local content = vbox({
		title,
		head,
		vbox(rows, gap),
	}, 6)
	return card(margin(content, 12, 12, 12, 12), C.surface0 .. ALPHA, 10, 0)
end

local function render_upcoming(sidebar_w)
	local inner_w = sidebar_w - 24
	local rows = {}
	local ty, tm, td = today_parts()
	for offset = 0, 13 do
		local y, m, d = add_days(ty, tm, td, offset)
		local key = notes.date_key(y, m, d)
		local list = notes_for(key)
		for _, note in ipairs(list) do
			if #rows >= 5 then
				break
			end
			local text = truncate_chars(format_date_short(y, m, d) .. "  " .. note.title, math.max(10, math.floor((inner_w - 16) / 6)))
			local row_tb = plain(text, C.text, FONT_SMALL, { ellipsize = "end" })
			local row = card(margin(row_tb, 7, 7, 4, 4), C.base .. "66", 5, 0)
			local ry, rm, rd = y, m, d
			row:connect_signal("button::press", function(_, _, _, button)
				if button == 1 then
					set_selected(ry, rm, rd, true)
					state.view = "month"
					render()
				end
			end)
			row:connect_signal("mouse::enter", function()
				row.bg = C.surface1 .. ALPHA
			end)
			row:connect_signal("mouse::leave", function()
				row.bg = C.base .. "66"
			end)
			rows[#rows + 1] = row
		end
		if #rows >= 5 then
			break
		end
	end

	local body
	if #rows == 0 then
		body = plain("No upcoming notes", C.overlay, FONT_SMALL)
	else
		body = vbox(rows, 4)
	end
	return card(margin(vbox({
		plain("Upcoming", C.text, FONT_SUB),
		body,
	}, 8), 12, 12, 12, 12), C.surface0 .. ALPHA, 10, 0)
end

local function render_sidebar(sidebar_w)
	local legend = card(margin(hbox({
		plain("●", C.blue, FONT_SMALL),
		plain("Local notes · ~/.notes", C.subtext, FONT_SMALL),
	}, 6), 12, 12, 9, 9), C.surface0 .. ALPHA, 10, 0)
	return vbox({
		render_mini_month(sidebar_w),
		render_upcoming(sidebar_w),
		legend,
	}, 10)
end

local function render_day_cell(cell, cell_w, cell_h)
	local key = cell.key
	local list = notes_for(key)
	local sel = is_selected(cell.y, cell.m, cell.d)
	local today = is_today(cell.y, cell.m, cell.d)
	local dim = not cell.in_month

	local day_fg
	if today then
		day_fg = C.base
	elseif sel then
		day_fg = C.blue
	elseif dim then
		day_fg = C.overlay
	else
		day_fg = C.text
	end

	local day_text
	if today then
		day_text = card(
			margin(centered_plain(tostring(cell.d), day_fg, FONT_SUB), 5, 5, 1, 1),
			C.blue,
			12,
			0
		)
	else
		day_text = centered_plain(tostring(cell.d), day_fg, FONT_SUB)
	end

	local top_row = hbox({ day_text }, 0)
	local children = { top_row }

	if not dim and #list > 0 then
		local max_chips = cell_h >= 100 and 2 or 1
		local max_chars = math.max(4, math.floor((cell_w - 26) / 6))
		for i = 1, math.min(max_chips, #list) do
			local note = list[i]
			local title = truncate_chars(note.title, max_chars)
			local chip_text = plain(title, C.text, FONT_SMALL)
			local chip = card(margin(chip_text, 4, 4, 2, 2), C.blue .. "26", 4, 0)
			chip:connect_signal("mouse::enter", function()
				chip.bg = C.blue .. "40"
			end)
			chip:connect_signal("mouse::leave", function()
				chip.bg = C.blue .. "26"
			end)
			local n_date = note.date_key
			local n_id = note.id
			local n_content = note.content
			local n_note = note
			chip:connect_signal("button::press", function(_, _, _, button)
				if button == 1 then
					set_selected(cell.y, cell.m, cell.d, true)
					open_editor_note(n_note, n_date)
				end
			end)
			children[#children + 1] = chip
		end
		if #list > max_chips then
			children[#children + 1] = plain("+" .. tostring(#list - max_chips) .. " more", C.overlay, FONT_SMALL)
		end
	end

	local content = vbox(children, 2)
	local bgc
	local hover
	if sel then
		bgc = C.blue .. "33"
		hover = bgc
	elseif dim then
		bgc = C.base .. "66"
		hover = C.surface1 .. ALPHA
	else
		bgc = C.surface0 .. ALPHA
		hover = C.surface1 .. ALPHA
	end

	local cell_widget = card(content, bgc, 8, { left = 6, right = 6, top = 4, bottom = 4 })
	cell_widget.forced_width = cell_w
	cell_widget.forced_height = cell_h

	cell_widget:connect_signal("mouse::enter", function()
		if not sel then
			cell_widget.bg = hover
		end
	end)
	cell_widget:connect_signal("mouse::leave", function()
		if not sel then
			cell_widget.bg = bgc
		end
	end)
	local cy, cm, cd = cell.y, cell.m, cell.d
	cell_widget:connect_signal("button::press", function(_, _, _, button)
		if button == 1 then
			set_selected(cy, cm, cd, true)
			state.view = "month"
			render()
		end
	end)
	return cell_widget
end

local function render_month_main(main_w, body_h)
	local gap = 4
	local cell_w = math.max(36, math.floor((main_w - 6 * gap) / 7))
	local cell_h = math.max(48, math.floor((body_h - 20 - 4 - 5 * gap) / 6))

	local head_cells = {}
	for _, wd in ipairs(WEEKDAYS) do
		head_cells[#head_cells + 1] = constrain_width(centered_plain(wd, C.subtext, FONT_SMALL), cell_w)
	end
	local head = hbox(head_cells, gap)

	local cells = month_cells(state.cur_y, state.cur_m)
	local rows = {}
	for r = 0, 5 do
		local row_cells = {}
		for c = 0, 6 do
			local cell = cells[r * 7 + c + 1]
			row_cells[#row_cells + 1] = render_day_cell(cell, cell_w, cell_h)
		end
		rows[#rows + 1] = hbox(row_cells, gap)
	end

	return vbox({
		head,
		vbox(rows, gap),
	}, 4)
end

local function render_agenda_main(main_w, body_h)
	local groups = build_agenda_groups()
	local max_groups = math.max(2, math.floor(body_h / 96))
	state.agenda_max = max_groups
	local max_offset = math.max(0, #groups - max_groups)
	if state.agenda_offset > max_offset then
		state.agenda_offset = max_offset
	end
	if state.agenda_offset < 0 then
		state.agenda_offset = 0
	end

	local children = {}
	if #groups == 0 then
		children[#children + 1] = card(
			margin(vbox({
				plain("No upcoming notes", C.text, FONT_TITLE),
				plain("Press n in Month view to add a note.", C.subtext, FONT_SUB),
			}, 8), 18, 18, 16, 16),
			C.surface0 .. ALPHA,
			10,
			0
		)
		return vbox(children, 8)
	end

	local last = math.min(#groups, state.agenda_offset + max_groups)
	for i = state.agenda_offset + 1, last do
		local g = groups[i]
		local note_cards = {}
		local max_chars = math.max(12, math.floor((main_w - 80) / 6))
		for _, note in ipairs(g.notes) do
			local title_tb = plain(truncate_chars(note.title, max_chars), C.text, FONT_SUB, { ellipsize = "end" })
			local body_preview = preview_of(note)
			local parts = { title_tb }
			if body_preview ~= "" then
				parts[#parts + 1] = plain(truncate_chars(body_preview, max_chars + 10), C.subtext, FONT_SMALL, { ellipsize = "end" })
			end
			local row_content = vbox(parts, 3)
			local row = card(margin(row_content, 10, 10, 7, 7), C.surface1 .. ALPHA, 8, 0)
			local g_y, g_m, g_d = g.y, g.m, g.d
			row:connect_signal("mouse::enter", function()
				row.bg = C.surface2 .. ALPHA
			end)
			row:connect_signal("mouse::leave", function()
				row.bg = C.surface1 .. ALPHA
			end)
			row:connect_signal("button::press", function(_, _, _, button)
				if button == 1 then
					set_selected(g_y, g_m, g_d, true)
					state.view = "month"
					state.message = nil
					render()
				end
			end)
			note_cards[#note_cards + 1] = row
		end
		local group = card(margin(vbox({
			plain(format_date_long(g.y, g.m, g.d), C.blue, FONT_SUB),
			vbox(note_cards, 6),
		}, 8), 14, 14, 12, 12), C.surface0 .. ALPHA, 10, 0)
		group:connect_signal("button::press", function(_, _, _, button)
			if button == 5 then
				scroll_agenda(1)
			elseif button == 4 then
				scroll_agenda(-1)
			end
		end)
		children[#children + 1] = group
	end
	if #groups > max_groups then
		children[#children + 1] = plain("j/k or wheel to scroll", C.overlay, FONT_SMALL)
	end
	return vbox(children, 8)
end

local function render_message_banner(msg)
	local color = msg.color or C.subtext
	return card(
		margin(plain(msg.text, color, FONT_SMALL, { wrap = "word_char" }), 8, 8, 5, 5),
		color .. "26",
		6,
		0
	)
end

local function render_day_panel(day_w, body_h)
	local key = notes.date_key(state.selected_y, state.selected_m, state.selected_d)
	local list = notes_for(key)
	local max_visible = math.max(2, math.floor((body_h - 150) / 68))
	state.day_max = max_visible
	local max_offset = math.max(0, #list - max_visible)
	if state.day_note_offset > max_offset then
		state.day_note_offset = max_offset
	end
	if state.day_note_offset < 0 then
		state.day_note_offset = 0
	end

	local title_row = plain(
		format_date_long(state.selected_y, state.selected_m, state.selected_d),
		C.text,
		FONT_TITLE
	)

	local add_row = hbox({
		pill_button("+ Add note", {
			fg = C.blue,
			bg = C.blue .. "26",
			hover = C.blue .. "40",
			font = FONT_SUB,
		}, function()
			open_editor_new(state.selected_y, state.selected_m, state.selected_d)
		end),
	}, 0)

	local children = { title_row, add_row }
	if state.message then
		children[#children + 1] = render_message_banner(state.message)
	end

	if state.loading and #list == 0 then
		children[#children + 1] = card(
			margin(plain("Loading notes...", C.subtext, FONT_SUB), 14, 14, 12, 12),
			C.base .. "66",
			8,
			0
		)
	elseif #list == 0 then
		children[#children + 1] = card(
			margin(vbox({
				plain("No notes for this day", C.text, FONT_SUB),
				plain("Press n or click Add note.", C.subtext, FONT_SMALL),
			}, 5), 14, 14, 12, 12),
			C.base .. "66",
			8,
			0
		)
	else
		local note_cards = {}
		local first = state.day_note_offset + 1
		local last = math.min(#list, state.day_note_offset + max_visible)
		for i = first, last do
			local note = list[i]
			local title_tb = plain(note.title, C.text, FONT_SUB, { ellipsize = "end" })
			local delete_btn = pill_button("Delete", {
				fg = C.red,
				bg = C.red .. "26",
				hover = C.red .. "40",
				font = FONT_SMALL,
				padx = 6,
				pady = 2,
			}, function()
				open_confirm("delete", note.date_key, note.id, "Delete note?", "This note will be permanently deleted.", "Delete", state.view)
			end)
			local empty = wibox.widget.textbox()
			local top = wibox.widget({
				empty,
				title_tb,
				delete_btn,
				layout = wibox.layout.align.horizontal,
			})
			local parts = { top }
			local body_preview = preview_of(note)
			local preview_tb
			if body_preview ~= "" then
				preview_tb = plain(truncate_chars(body_preview, 140), C.subtext, FONT_SMALL, { ellipsize = "end" })
				parts[#parts + 1] = preview_tb
			end
			local note_card = card(margin(vbox(parts, 4), 10, 10, 8, 8), C.surface1 .. ALPHA, 8, 0)
			note_card:connect_signal("mouse::enter", function()
				note_card.bg = C.surface2 .. ALPHA
			end)
			note_card:connect_signal("mouse::leave", function()
				note_card.bg = C.surface1 .. ALPHA
			end)
			local function open_edit()
				open_editor_note(note, note.date_key)
			end
			title_tb:connect_signal("button::press", function(_, _, _, button)
				if button == 1 then
					open_edit()
				end
			end)
			if preview_tb then
				preview_tb:connect_signal("button::press", function(_, _, _, button)
					if button == 1 then
						open_edit()
					end
				end)
			end
			note_card:connect_signal("button::press", function(_, _, _, button)
				if button == 4 then
					scroll_day_notes(-1)
				elseif button == 5 then
					scroll_day_notes(1)
				end
			end)
			note_cards[#note_cards + 1] = note_card
		end
		children[#children + 1] = vbox(note_cards, 8)
		if #list > max_visible then
			children[#children + 1] = plain("wheel to scroll notes", C.overlay, FONT_SMALL)
		end
	end

	local panel_bg = card(margin(vbox(children, 10), 14, 14, 14, 14), C.surface0 .. ALPHA, 10, 0)
	panel_bg:connect_signal("button::press", function(_, _, _, button)
		if button == 4 then
			scroll_day_notes(-1)
		elseif button == 5 then
			scroll_day_notes(1)
		end
	end)
	return panel_bg
end

local function render_main_body()
	local inner_w = (panel and panel.width or 1000) - 40
	local inner_h = (panel and panel.height or 700) - 32
	local footer_h = state.help_full and 40 or 24
	local body_h = math.max(260, inner_h - 30 - footer_h - 4)
	local gap = 14
	local full = inner_w >= 880
	local sidebar_w = full and 230 or 0
	local day_w = full and 310 or 240
	local main_w = inner_w - day_w - gap - (sidebar_w > 0 and (sidebar_w + gap) or 0)
	if main_w < 260 then
		main_w = 260
	end

	local main_content
	if state.view == "agenda" then
		main_content = render_agenda_main(main_w, body_h)
	else
		main_content = render_month_main(main_w, body_h)
	end

	local middle = margin(main_content, 0, 0, 0, 0)
	if sidebar_w > 0 then
		local sidebar = margin(constrain_width(render_sidebar(sidebar_w), sidebar_w), 0, gap, 0, 0)
		local day_panel = margin(constrain_width(render_day_panel(day_w, body_h), day_w), gap, 0, 0, 0)
		local body = wibox.widget({
			sidebar,
			main_content,
			day_panel,
			layout = wibox.layout.align.horizontal,
		})
		return body
	else
		local day_panel = margin(constrain_width(render_day_panel(day_w, body_h), day_w), gap, 0, 0, 0)
		local empty = wibox.widget.textbox()
		return wibox.widget({
			empty,
			main_content,
			day_panel,
			layout = wibox.layout.align.horizontal,
		})
	end
end

local function render_editor_modal()
	local ed = state.editor
	if not ed then
		return place(wibox.widget.textbox(), "center", "top")
	end
	local title = plain(ed.mode == "edit" and "Edit note" or "New note", C.text, FONT_TITLE)
	local date_label = plain(format_date_long(ed.date_y, ed.date_m, ed.date_d), C.subtext, FONT_SUB)
	local cursor = "<span foreground='" .. C.blue .. "'><b>▌</b></span>"
	local field_markup
	if ed.content == "" then
		field_markup = "<span foreground='" .. C.overlay .. "'>Write a note...</span> " .. cursor
	else
		field_markup = "<span foreground='" .. C.text .. "'>" .. esc(ed.content) .. "</span>" .. cursor
	end
	local field = textbox(field_markup, FONT, { wrap = "word_char" })
	local field_card = card(margin(field, 12, 12, 10, 10), C.surface1 .. ALPHA, 8, 0)

	local repeat_btn = pill_button("Repeat yearly: " .. (ed.repeat_yearly and "On" or "Off"), {
		fg = ed.repeat_yearly and C.green or C.subtext,
		bg = ed.repeat_yearly and (C.green .. "26") or (C.surface1 .. ALPHA),
		hover = ed.repeat_yearly and (C.green .. "40") or (C.surface2 .. ALPHA),
		font = FONT_SUB,
	}, function()
		ed.repeat_yearly = not ed.repeat_yearly
		render()
	end)
	local content = {
		title,
		date_label,
		field_card,
		hbox({ repeat_btn, plain("Shows on this date every year", C.overlay, FONT_SMALL) }, 8),
	}
	if ed.error then
		content[#content + 1] = render_message_banner({ text = ed.error, color = C.red })
	end

	local buttons = {}
	if ed.mode == "edit" and ed.id then
		buttons[#buttons + 1] = pill_button("Delete", {
			fg = C.red,
			bg = C.red .. "26",
			hover = C.red .. "40",
			font = FONT_SUB,
		}, function()
			open_confirm("delete", ed.date_key, ed.id, "Delete note?", "This note will be permanently deleted.", "Delete", "editor")
		end)
	end
	buttons[#buttons + 1] = pill_button("Cancel", {
		fg = C.subtext,
		bg = C.surface1 .. ALPHA,
		hover = C.surface2 .. ALPHA,
		font = FONT_SUB,
	}, function()
		cancel_editor()
	end)
	buttons[#buttons + 1] = pill_button("Save", {
		fg = C.blue,
		bg = C.blue .. "26",
		hover = C.blue .. "40",
		font = FONT_SUB,
	}, function()
		save_editor()
	end)
	content[#content + 1] = right_align(hbox(buttons, 8))

	local modal = card(margin(vbox(content, 12), 18, 18, 16, 16), C.surface0 .. ALPHA, 10, 0)
	return place(constrain_width(modal, modal_width()), "center", "top")
end

local function render_confirm_modal()
	local c = state.confirm or { kind = "discard" }
	local title, body, label, fg
	if c.kind == "delete" then
		title = c.title or "Delete note?"
		body = c.body or "This note will be permanently deleted."
		label = c.confirm_label or "Delete"
		fg = C.red
	else
		title = c.title or "Discard changes?"
		body = c.body or "Your edits will be lost."
		label = c.confirm_label or "Discard"
		fg = C.red
	end
	local content = {
		plain(title, C.text, FONT_TITLE, { wrap = "word_char" }),
		plain(body, C.subtext, FONT_SUB, { wrap = "word_char" }),
		right_align(hbox({
			pill_button("Cancel", {
				fg = C.subtext,
				bg = C.surface1 .. ALPHA,
				hover = C.surface2 .. ALPHA,
				font = FONT_SUB,
			}, function()
				cancel_confirm()
			end),
			pill_button(label, {
				fg = fg,
				bg = fg .. "26",
				hover = fg .. "40",
				font = FONT_SUB,
			}, function()
				do_confirm()
			end),
		}, 8)),
	}
	local modal = card(margin(vbox(content, 12), 18, 18, 16, 16), C.surface0 .. ALPHA, 10, 0)
	return place(constrain_width(modal, modal_width()), "center", "top")
end

local function render_footer()
	local items = {}
	if state.view == "editor" then
		items[#items + 1] = hint_chip("Enter", "Newline", nil)
		items[#items + 1] = hint_chip("Ctrl+Enter", "Save", function()
			save_editor()
		end)
		items[#items + 1] = hint_chip("Ctrl+R", "Yearly", function()
			if state.editor then
				state.editor.repeat_yearly = not state.editor.repeat_yearly
				render()
			end
		end)
		items[#items + 1] = hint_chip("Esc", "Cancel", function()
			cancel_editor()
		end)
	elseif state.view == "confirm" then
		local label = "Confirm"
		if state.confirm then
			if state.confirm.kind == "delete" then
				label = "Delete"
			else
				label = "Discard"
			end
		end
		items[#items + 1] = hint_chip("Enter", label, function()
			do_confirm()
		end)
		items[#items + 1] = hint_chip("Esc", "Cancel", function()
			cancel_confirm()
		end)
	elseif state.view == "agenda" then
		items[#items + 1] = hint_chip("j/k", "Scroll", function()
			scroll_agenda(1)
		end)
		items[#items + 1] = hint_chip("a", "Month", function()
			toggle_view()
		end)
		items[#items + 1] = hint_chip("t", "Today", function()
			goto_today()
		end)
		items[#items + 1] = hint_chip("?", "Help", function()
			state.help_full = not state.help_full
			render()
		end)
		items[#items + 1] = hint_chip("Esc", "Close", function()
			close_panel()
		end)
	else
		items[#items + 1] = hint_chip("↑↓←→", "Move", nil)
		items[#items + 1] = hint_chip("n", "New", function()
			open_editor_new(state.selected_y, state.selected_m, state.selected_d)
		end)
		items[#items + 1] = hint_chip("Enter", "Edit", function()
			handle_enter()
		end)
		items[#items + 1] = hint_chip("d", "Delete", function()
			delete_first_or_confirm()
		end)
		items[#items + 1] = hint_chip("PgUp/PgDn", "Month", nil)
		items[#items + 1] = hint_chip("t", "Today", function()
			goto_today()
		end)
		items[#items + 1] = hint_chip("a", "Agenda", function()
			toggle_view()
		end)
		items[#items + 1] = hint_chip("?", "Help", function()
			state.help_full = not state.help_full
			render()
		end)
		items[#items + 1] = hint_chip("Esc", "Close", function()
			close_panel()
		end)
	end

	local line1 = hbox(items, 6)
	if state.help_full and (state.view == "month" or state.view == "agenda") then
		local extra = plain(
			"PgUp/PgDn: month  ·  j/k: scroll agenda/notes  ·  q: close  ·  Ctrl+Enter: save note",
			C.overlay,
			FONT_SMALL
		)
		return vbox({ line1, extra }, 4)
	end
	return line1
end

render = function()
	if not panel then
		return
	end
	local header = render_header()
	local mid
	if state.view == "editor" then
		mid = render_editor_modal()
	elseif state.view == "confirm" then
		mid = render_confirm_modal()
	else
		mid = render_main_body()
	end
	local bottom = render_footer()
	local content = wibox.widget({
		header,
		mid,
		bottom,
		layout = wibox.layout.align.vertical,
	})
	panel:set_widget(margin(content, 20, 20, 16, 16))
end

open_editor_new = function(y, m, d)
	state.editor = {
		mode = "new",
		date_y = y,
		date_m = m,
		date_d = d,
		date_key = notes.date_key(y, m, d),
		id = nil,
		content = "",
		original = "",
		repeat_yearly = false,
		original_repeat = false,
		error = nil,
	}
	state.confirm = nil
	state.view = "editor"
	state.message = nil
	render()
end

open_editor_note = function(note, date_key)
	local y, m, d = notes.parse_date_key(date_key)
	if not y then
		return
	end
	state.editor = {
		mode = "edit",
		date_y = y,
		date_m = m,
		date_d = d,
		date_key = date_key,
		id = note.id,
		content = note.content or "",
		original = note.content or "",
		repeat_yearly = note.repeat_yearly == true,
		original_repeat = note.repeat_yearly == true,
		error = nil,
	}
	state.confirm = nil
	state.view = "editor"
	state.message = nil
	render()
end

save_editor = function()
	local ed = state.editor
	if not ed then
		return
	end
	if notes.trim(ed.content) == "" then
		ed.error = "Note cannot be empty"
		render()
		return
	end
	local dg = state.data_gen
	notes.save(ed.date_key, ed.id, ed.content, ed.repeat_yearly == true, function(ok, result)
		if dg ~= state.data_gen then
			return
		end
		if not ok then
			ed.error = result or "Could not save note"
			render()
			return
		end
		set_selected(ed.date_y, ed.date_m, ed.date_d, true)
		state.editor = nil
		state.view = "month"
		state.message = nil
		reload_notes()
	end)
end

cancel_editor = function()
	local ed = state.editor
	if not ed then
		state.view = "month"
		render()
		return
	end
	if ed.content ~= ed.original or ed.repeat_yearly ~= ed.original_repeat then
		open_confirm("discard", nil, nil, "Discard changes?", "Your edits will be lost.", "Discard", "editor")
	else
		close_editor()
		render()
	end
end

open_confirm = function(kind, date_key, id, title, body, confirm_label, return_view)
	state.confirm = {
		kind = kind,
		date_key = date_key,
		id = id,
		title = title,
		body = body,
		confirm_label = confirm_label,
		return_view = return_view or state.view,
	}
	state.view = "confirm"
	render()
end

cancel_confirm = function()
	local c = state.confirm
	state.confirm = nil
	if c and c.return_view then
		state.view = c.return_view
	else
		state.view = "month"
	end
	render()
end

do_confirm = function()
	local c = state.confirm
	if not c then
		return
	end
	state.confirm = nil
	if c.kind == "discard" then
		close_editor()
		render()
		return
	end
	if c.kind == "delete" then
		local from_editor = c.return_view == "editor"
		if from_editor then
			state.editor = nil
		end
		local dg = state.data_gen
		notes.delete(c.date_key, c.id, function(ok, err)
			if dg ~= state.data_gen then
				return
			end
			if not ok then
				state.view = "month"
				state.message = { text = "Could not delete note: " .. tostring(err), color = C.red }
				render()
				return
			end
			state.view = "month"
			state.message = nil
			reload_notes()
		end)
	end
end

goto_today = function()
	local y, m, d = today_parts()
	set_selected(y, m, d, true)
	state.view = "month"
	state.agenda_offset = 0
	state.message = nil
	render()
end

change_month = function(delta)
	local ny, nm = shift_month(state.cur_y, state.cur_m, delta)
	state.cur_y, state.cur_m = ny, nm
	local nd = state.selected_d
	local dim = days_in_month(ny, nm)
	if nd > dim then
		nd = dim
	end
	state.selected_y, state.selected_m, state.selected_d = ny, nm, nd
	state.day_note_offset = 0
	state.message = nil
	render()
end

move_selected_days = function(delta)
	local y, m, d = add_days(state.selected_y, state.selected_m, state.selected_d, delta)
	set_selected(y, m, d, true)
	state.view = "month"
	state.message = nil
	render()
end

toggle_view = function()
	if state.view == "agenda" then
		state.view = "month"
	else
		state.view = "agenda"
		state.agenda_offset = 0
	end
	state.message = nil
	render()
end

scroll_agenda = function(delta)
	local groups = build_agenda_groups()
	local max_offset = math.max(0, #groups - (state.agenda_max or 3))
	state.agenda_offset = math.max(0, math.min(max_offset, state.agenda_offset + delta))
	render()
end

scroll_day_notes = function(delta)
	local key = notes.date_key(state.selected_y, state.selected_m, state.selected_d)
	local list = notes_for(key)
	local max_offset = math.max(0, #list - (state.day_max or 3))
	state.day_note_offset = math.max(0, math.min(max_offset, state.day_note_offset + delta))
	render()
end

handle_enter = function()
	if state.view == "month" then
		local key = notes.date_key(state.selected_y, state.selected_m, state.selected_d)
		local list = notes_for(key)
		if #list > 0 then
			open_editor_note(list[1], key)
		else
			open_editor_new(state.selected_y, state.selected_m, state.selected_d)
		end
	elseif state.view == "agenda" then
		local groups = build_agenda_groups()
		local g = groups[state.agenda_offset + 1]
		if g then
			set_selected(g.y, g.m, g.d, true)
			state.view = "month"
			render()
		end
	end
end

delete_first_or_confirm = function()
	local key = notes.date_key(state.selected_y, state.selected_m, state.selected_d)
	local list = notes_for(key)
	if #list == 0 then
		set_message("No notes for this day", C.subtext)
		return
	end
	local note = list[1]
	open_confirm("delete", note.date_key, note.id, "Delete note?", "This note will be permanently deleted.", "Delete", "month")
end

handle_key = function(modifiers, key)
	local view = state.view
	local ctrl = modifiers.Control
	local alt = modifiers.Mod1 or modifiers.Mod4

	if view == "editor" then
		local ed = state.editor
		if not ed then
			state.view = "month"
			render()
			return
		end
		if ctrl and (key == "Return" or key == "KP_Enter" or key == "s") then
			save_editor()
		elseif ctrl and key == "r" then
			ed.repeat_yearly = not ed.repeat_yearly
			render()
		elseif key == "Escape" then
			cancel_editor()
		elseif key == "BackSpace" then
			ed.content = drop_last_char(ed.content)
			ed.error = nil
			render()
		elseif key == "Return" or key == "KP_Enter" then
			ed.content = ed.content .. "\n"
			ed.error = nil
			render()
		elseif not ctrl and not alt then
			local ch = key_char(modifiers, key)
			if ch then
				ed.content = ed.content .. ch
				ed.error = nil
				render()
			end
		end
		return
	end

	if view == "confirm" then
		if key == "Return" or key == "KP_Enter" or key == "l" then
			do_confirm()
		elseif key == "Escape" or key == "h" then
			cancel_confirm()
		end
		return
	end

	if key == "Escape" or key == "h" then
		if view == "agenda" then
			state.view = "month"
			render()
		else
			close_panel()
		end
		return
	end
	if key == "q" then
		close_panel()
		return
	end
	if key == "question" or key == "?" then
		state.help_full = not state.help_full
		render()
		return
	end
	if key == "t" then
		goto_today()
		return
	end
	if key == "a" then
		toggle_view()
		return
	end
	if key == "Prior" or key == "Page_Up" then
		change_month(-1)
		return
	end
	if key == "Next" or key == "Page_Down" then
		change_month(1)
		return
	end

	if view == "month" then
		if key == "Left" then
			move_selected_days(-1)
		elseif key == "Right" then
			move_selected_days(1)
		elseif key == "Up" or key == "k" then
			move_selected_days(-7)
		elseif key == "Down" or key == "j" then
			move_selected_days(7)
		elseif key == "Return" or key == "KP_Enter" or key == "l" then
			handle_enter()
		elseif key == "n" then
			open_editor_new(state.selected_y, state.selected_m, state.selected_d)
		elseif key == "d" then
			delete_first_or_confirm()
		end
	elseif view == "agenda" then
		if key == "Up" or key == "k" then
			scroll_agenda(-1)
		elseif key == "Down" or key == "j" then
			scroll_agenda(1)
		elseif key == "Return" or key == "KP_Enter" or key == "l" then
			handle_enter()
		end
	end
end

local function ensure_panel()
	if panel then
		return
	end
	panel = wibox({
		visible = false,
		ontop = true,
		type = "dock",
		bg = C.base .. ALPHA,
		border_color = theme.focus,
		border_width = 2,
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 10)
		end,
		x = 0,
		y = -1200,
		width = 1000,
		height = 700,
	})
end

local function position_panel()
	local scr = awful.screen.focused()
	if not scr then
		return nil
	end
	local wa = scr.workarea
	local width = math.min(1480, math.max(900, math.floor(wa.width * 0.78)))
	if width > wa.width - 40 then
		width = math.max(320, wa.width - 40)
	end
	local height = math.min(820, wa.height - 60)
	if height < 420 then
		height = math.max(280, wa.height - 24)
	end
	panel.screen = scr
	panel.width = width
	panel.height = height
	panel.x = wa.x + math.floor((wa.width - width) / 2)
	return scr, wa
end

local function stop_keygrabber()
	if keygrabber then
		keygrabber:stop()
		keygrabber = nil
	end
end

local function start_keygrabber()
	stop_keygrabber()
	keygrabber = awful.keygrabber({
		autostart = false,
		keypressed_callback = function(_, modifiers, key)
			if passthrough.forward(modifiers, key, stop_keygrabber, start_keygrabber, function()
				return visible
			end) then
				return
			end
			handle_key(passthrough.modset(modifiers), key)
		end,
	})
	keygrabber:start()
end

back = function()
	if state.view == "editor" then
		cancel_editor()
	elseif state.view == "confirm" then
		cancel_confirm()
	elseif state.view == "agenda" then
		state.view = "month"
		render()
	else
		close_panel()
	end
end

local function show_panel()
	ensure_panel()
	local scr, wa = position_panel()
	if not scr then
		return
	end
	local ty, tm, td = today_parts()
	state.cur_y, state.cur_m = ty, tm
	state.selected_y, state.selected_m, state.selected_d = ty, tm, td
	state.view = "month"
	state.message = nil
	state.help_full = false
	state.editor = nil
	state.confirm = nil
	state.agenda_offset = 0
	state.day_note_offset = 0
	state.notes = {}
	state.loading = true
	state.data_gen = state.data_gen + 1
	visible = true
	if anim_cfg.calendar then
		panel.y = wa.y - panel.height
	else
		panel.y = 30
	end
	popup.show(panel, close_panel)
	start_keygrabber()
	render()
	reload_notes()
	if anim_cfg.calendar then
		animation.slide_y(panel, 30, nil, "calendar")
	end
end

close_panel = function()
	state.data_gen = state.data_gen + 1
	state.notes_gen = (state.notes_gen or 0) + 1
	stop_keygrabber()
	popup.hide()
	if panel and visible then
		visible = false
		if anim_cfg.calendar then
			local wa = panel.screen and panel.screen.workarea or { y = 0 }
			animation.slide_y(panel, (wa.y or 0) - panel.height, function()
				if not visible then
					panel.visible = false
				end
			end, "calendar")
		else
			panel.visible = false
		end
	end
end

function M.toggle()
	if visible then
		close_panel()
	else
		show_panel()
	end
end

function M.show()
	if not visible then
		show_panel()
	end
end

function M.hide()
	if visible then
		close_panel()
	end
end

return M
