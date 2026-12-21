---@diagnostic disable: undefined-global
local awful = require("awful")
local wibox = require("wibox")
local gears = require("gears")
local base = require("wibox.widget.base")
local theme = require("themes.theme")
local palette = require("themes.mocha")
local popup = require("lib.popup")
local passthrough = require("lib.key_passthrough")
local animation = require("lib.animation")
local anim_cfg = require("config.animation")
local daily = require("lib.daily_notes")
local settings = require("config.settings")

local M = {}

local FONT = "Maple Mono NF CN 11"
local FONT_BOLD = "Maple Mono NF CN bold 11"
local FONT_TITLE = "Maple Mono NF CN bold 13"
local FONT_BIG = "Maple Mono NF CN bold 13"
local FONT_SMALL = "Maple Mono NF CN 9"
local FONT_SMALL_BOLD = "Maple Mono NF CN bold 9"
local FONT_CHECK = "Maple Mono NF CN 13"

local C = {
	base = palette.base.hex,
	surface0 = palette.surface0.hex,
	surface1 = palette.surface1.hex,
	surface2 = palette.surface2.hex,
	text = palette.text.hex,
	subtext = palette.subtext0.hex,
	overlay = palette.overlay1.hex,
	overlay0 = palette.overlay0.hex,
	blue = palette.blue.hex,
	green = palette.green.hex,
	red = palette.red.hex,
	lavender = palette.lavender.hex,
}

local PAD = 18
local GAP = 10
local HEADER_H = 30
local STRIP_H = 56
local FOOTER_H = 18
local NAV_W = 24
local CHIP_W = 56
local CHIP_H = 52
local CHIP_GAP = 8
local ROW_H = 32
local ROW_GAP = 6
local CARD_PAD = 10
local CARD_HEADER_H = 14
local CARD_GAP = 4
local CARD_EXTRA = 8 + 8 + CARD_HEADER_H + CARD_GAP
local CHROME_H = 2 * PAD + HEADER_H + STRIP_H + FOOTER_H + 3 * GAP + CARD_EXTRA
local THUMB_W = 4
local THUMB_RESERVE = 10
local SCROLL_STEP = 72
local TITLE = "Daily Notes"

local panel, body, visible, keygrabber

local state = {
	days = {},
	stats = {},
	tasks = {},
	selected_key = daily.today_key(),
	sel = 1,
	edit = nil,
	message = nil,
	strip_offset = 0,
	list_offset = 0,
	content_w = 0,
	strip_w = 0,
	row_w = 0,
	text_w = 0,
	list_h = 0,
	chip_styles = {},
	strip_widget = nil,
	strip_area = nil,
	editor_widgets = nil,
	msg_widget = nil,
	strip_dirty = true,
}

local render

local function trim(s)
	return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function xml_escape(s)
	return (tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

local function span(text, color, font, bold)
	return '<span foreground="'
		.. color
		.. '">'
		.. (bold and "<b>" or "")
		.. xml_escape(text)
		.. (bold and "</b>" or "")
		.. "</span>"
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

local function refresh_stat(key, tasks)
	local open = 0
	for _, t in ipairs(tasks or {}) do
		if not t.done then
			open = open + 1
		end
	end
	state.stats[key] = { total = #(tasks or {}), open = open }
end

local function save_state(key)
	daily.save(key, state.tasks)
	refresh_stat(key, state.tasks)
	state.strip_dirty = true
end

local function clamp_sel()
	local n = #state.tasks
	if state.sel > n then
		state.sel = math.max(1, n)
	elseif state.sel < 1 then
		state.sel = 1
	end
end

local function current_day_index()
	for i, d in ipairs(state.days) do
		if d.key == state.selected_key then
			return i
		end
	end
	return 1
end

local function ensure_day_visible()
	if state.strip_w <= 0 or #state.days == 0 then
		return
	end
	local idx = current_day_index()
	local x = (idx - 1) * (CHIP_W + CHIP_GAP)
	if x < state.strip_offset then
		state.strip_offset = x
	elseif x + CHIP_W > state.strip_offset + state.strip_w then
		state.strip_offset = x + CHIP_W - state.strip_w
	end
	local total = #state.days * (CHIP_W + CHIP_GAP) - CHIP_GAP
	local max = math.max(0, total - state.strip_w)
	state.strip_offset = math.max(0, math.min(max, state.strip_offset))
end

local function ensure_sel_visible()
	if state.list_h <= 0 then
		return
	end
	local idx = state.sel
	local count = #state.tasks
	local extra = 0
	if state.edit and state.edit.mode == "add" then
		idx = count + 1
		extra = 1
	end
	local pitch = ROW_H + ROW_GAP
	local y = (math.max(1, idx) - 1) * pitch
	if y < state.list_offset then
		state.list_offset = y
	elseif y + ROW_H > state.list_offset + state.list_h then
		state.list_offset = y + ROW_H - state.list_h
	end
	local rows = count + extra
	local total_h = rows > 0 and (rows * pitch - ROW_GAP) or 0
	local max = math.max(0, total_h - state.list_h)
	state.list_offset = math.max(0, math.min(max, state.list_offset))
end

local function select_day_index(idx)
	local day = state.days[idx]
	if not day then
		return
	end
	state.selected_key = day.key
	state.tasks = daily.load(day.key)
	state.sel = 1
	state.edit = nil
	state.message = nil
	state.list_offset = 0
	state.strip_dirty = true
	ensure_day_visible()
	ensure_sel_visible()
	render()
end

local function select_day_delta(delta)
	select_day_index(current_day_index() + delta)
end

local function select_today()
	local key = daily.today_key()
	for i, d in ipairs(state.days) do
		if d.key == key then
			select_day_index(i)
			return
		end
	end
end

local function start_edit(idx)
	local t = state.tasks[idx]
	if not t then
		return
	end
	state.sel = idx
	state.edit = { mode = "edit", idx = idx, time = t.time, text = t.text, field = "text" }
	state.message = nil
	ensure_sel_visible()
	render()
end

local function start_add()
	local now = os.date("*t")
	local mins = math.ceil((now.hour * 60 + now.min) / 15) * 15
	if mins >= 24 * 60 then
		mins = 0
	end
	local time = string.format("%02d:%02d", math.floor(mins / 60), mins % 60)
	state.edit = { mode = "add", time = time, text = "", field = "text" }
	state.message = nil
	ensure_sel_visible()
	render()
end

local function cancel_edit()
	state.edit = nil
	state.message = nil
	render()
end

local function index_of(tasks, target)
	for i, t in ipairs(tasks) do
		if t == target then
			return i
		end
	end
	return nil
end

local function commit_edit()
	local e = state.edit
	if not e then
		return
	end
	local time = daily.normalize_time(e.time)
	if time == nil then
		state.message = "Invalid time (use HH:MM)"
		render()
		return
	end
	local text = trim(e.text)
	if e.mode == "add" then
		if text ~= "" then
			local maxo = 0
			for _, t in ipairs(state.tasks) do
				if (t._order or 0) > maxo then
					maxo = t._order or 0
				end
			end
			local nt = { time = time, done = false, text = text, _order = maxo + 1 }
			table.insert(state.tasks, nt)
			save_state(state.selected_key)
			local ni = index_of(state.tasks, nt)
			if ni then
				state.sel = ni
			else
				clamp_sel()
			end
		end
	else
		local t = state.tasks[e.idx]
		if t then
			if text == "" then
				table.remove(state.tasks, e.idx)
				save_state(state.selected_key)
				state.sel = math.min(e.idx, math.max(1, #state.tasks))
			else
				t.time = time
				t.text = text
				save_state(state.selected_key)
				state.sel = index_of(state.tasks, t) or math.min(e.idx, math.max(1, #state.tasks))
			end
		end
	end
	state.edit = nil
	state.message = nil
	clamp_sel()
	ensure_sel_visible()
	render()
end

local function toggle_selected()
	local t = state.tasks[state.sel]
	if not t then
		return
	end
	t.done = not t.done
	save_state(state.selected_key)
	render()
end

local function delete_selected()
	local idx = state.sel
	if not state.tasks[idx] then
		return
	end
	table.remove(state.tasks, idx)
	save_state(state.selected_key)
	state.sel = math.min(idx, math.max(1, #state.tasks))
	clamp_sel()
	ensure_sel_visible()
	render()
end

local function toggle_task(idx)
	local t = state.tasks[idx]
	if not t then
		return
	end
	state.sel = idx
	t.done = not t.done
	save_state(state.selected_key)
	render()
end

local function delete_task(idx)
	if not state.tasks[idx] then
		return
	end
	table.remove(state.tasks, idx)
	save_state(state.selected_key)
	state.sel = math.min(state.sel, math.max(1, #state.tasks))
	clamp_sel()
	ensure_sel_visible()
	render()
end

local function scroll_list(delta)
	if not state.list_area then
		return
	end
	local a = state.list_area
	local o = math.max(0, math.min(a._max or 0, a._offset + delta))
	if o == a._offset then
		return
	end
	a._offset = o
	state.list_offset = o
	a:emit_signal("widget::layout_changed")
	a:emit_signal("scroll::changed")
end

-- vertical clipped scroll area; fit height is the viewport height
local function vscroll_area(view_h)
	local w = base.make_widget(nil, nil, { enable_properties = true })
	w._offset = 0
	w._max = 0
	w._child_h = 0
	w._view_h = view_h
	w._child = nil

	function w:set_child(c)
		self._child = c
		self:emit_signal("widget::layout_changed")
	end

	function w:fit(_, width)
		self._viewport_w = width
		return width, self._view_h
	end

	function w:layout(context, width, height)
		self._viewport_w = width
		if not self._child then
			return {}
		end
		local h = select(2, base.fit_widget(self, context, self._child, width, 1e9))
		self._child_h = h
		self._max = math.max(0, h - height)
		if self._offset > self._max then
			self._offset = self._max
		end
		state.list_offset = self._offset
		return { base.place_widget_at(self._child, 0, -self._offset, width, h) }
	end

	return w
end

local function hscroll_area()
	local w = base.make_widget(nil, nil, { enable_properties = true })
	w._offset = 0
	w._max = 0
	w._child_w = 0
	w._child = nil

	function w:set_child(c)
		self._child = c
		self:emit_signal("widget::layout_changed")
	end

	function w:fit(_, width)
		self._viewport_w = width
		return width, STRIP_H
	end

	function w:layout(context, width, height)
		self._viewport_w = width
		if not self._child then
			return {}
		end
		local cw = select(1, base.fit_widget(self, context, self._child, 1e9, height))
		self._child_w = cw
		self._max = math.max(0, cw - width)
		if self._offset > self._max then
			self._offset = self._max
		end
		state.strip_offset = self._offset
		return { base.place_widget_at(self._child, -self._offset, 0, cw, height) }
	end

	return w
end

local function header_button(label, color, onclick)
	local text = wibox.widget({
		markup = span(label, color, FONT_SMALL_BOLD, false),
		font = FONT_SMALL_BOLD,
		align = "center",
		valign = "center",
		widget = wibox.widget.textbox,
	})
	local btn = wibox.widget({
		{ text, left = 9, right = 9, top = 4, bottom = 4, widget = wibox.container.margin },
		bg = color .. "26",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 6)
		end,
		widget = wibox.container.background,
	})
	btn:connect_signal("mouse::enter", function()
		btn.bg = color .. "40"
	end)
	btn:connect_signal("mouse::leave", function()
		btn.bg = color .. "26"
	end)
	btn:connect_signal("button::press", function(_, _, _, b)
		if b == 1 then
			onclick()
		end
	end)
	return btn
end

local function nav_button(label, onclick)
	local text = wibox.widget({
		markup = '<span foreground="' .. C.lavender .. '"><b>' .. label .. "</b></span>",
		font = "Maple Mono NF CN bold 13",
		align = "center",
		valign = "center",
		widget = wibox.widget.textbox,
	})
	local btn = wibox.widget({
		text,
		bg = C.lavender .. "26",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 6)
		end,
		forced_width = NAV_W,
		forced_height = 30,
		widget = wibox.container.background,
	})
	btn:connect_signal("mouse::enter", function()
		btn.bg = C.lavender .. "40"
	end)
	btn:connect_signal("mouse::leave", function()
		btn.bg = C.lavender .. "26"
	end)
	btn:connect_signal("button::press", function(_, _, _, b)
		if b == 1 then
			onclick()
		end
	end)
	return btn
end

local function make_chip(day)
	local wd_text = wibox.widget({
		font = FONT_SMALL_BOLD,
		align = "center",
		widget = wibox.widget.textbox,
	})
	local num_text = wibox.widget({
		font = FONT_BIG,
		align = "center",
		widget = wibox.widget.textbox,
	})
	local dot_text = wibox.widget({
		font = FONT_SMALL,
		align = "center",
		widget = wibox.widget.textbox,
	})
	local col = wibox.widget({
		{ wd_text, halign = "center", widget = wibox.container.place },
		{ num_text, halign = "center", widget = wibox.container.place },
		{ dot_text, halign = "center", widget = wibox.container.place },
		spacing = 1,
		layout = wibox.layout.fixed.vertical,
	})
	local chip = wibox.widget({
		{ col, halign = "center", valign = "center", widget = wibox.container.place },
		bg = C.surface0 .. "99",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 6)
		end,
		forced_width = CHIP_W,
		forced_height = CHIP_H,
		widget = wibox.container.background,
	})
	local function style()
		local selected = day.key == state.selected_key
		local is_today = day.key == daily.today_key()
		local stats = state.stats[day.key] or { total = 0, open = 0 }
		local dot_color = stats.total > 0 and (stats.open == 0 and C.green or C.blue) or nil
		wd_text.markup = span(os.date("%a", os.time({ year = day.y, month = day.m, day = day.d, hour = 12 })), is_today and C.base or C.blue, FONT_SMALL_BOLD, true)
		local num_color = (is_today or selected) and (is_today and C.base or C.blue) or C.text
		num_text.markup = span(tostring(day.d), num_color, FONT_BIG, true)
		dot_text.markup = dot_color and ('<span foreground="' .. dot_color .. '">●</span>') or " "
		if is_today then
			chip.bg = C.blue
		elseif selected then
			chip.bg = C.blue .. "33"
		else
			chip.bg = C.surface0 .. "99"
		end
	end
	style()
	chip:connect_signal("mouse::enter", function()
		local is_today = day.key == daily.today_key()
		local selected = day.key == state.selected_key
		if not is_today and not selected then
			chip.bg = C.surface1 .. "99"
		end
	end)
	chip:connect_signal("mouse::leave", function()
		style()
	end)
	chip:connect_signal("button::press", function(_, _, _, b)
		if b == 1 then
			state.selected_key = day.key
			state.tasks = daily.load(day.key)
			state.sel = 1
			state.edit = nil
			state.message = nil
			state.list_offset = 0
			state.strip_dirty = true
			ensure_day_visible()
			ensure_sel_visible()
			render()
		end
	end)
	return chip, style
end

local function time_box(text, color, bold, onclick)
	local font = bold and FONT_BOLD or FONT
	local tb = wibox.widget({
		markup = span(text, color, font, bold),
		font = font,
		valign = "center",
		ellipsize = "end",
		widget = wibox.widget.textbox,
	})
	if onclick then
		tb:connect_signal("button::press", function(_, _, _, b)
			if b == 1 then
				onclick()
			end
		end)
	end
	return wibox.widget({
		tb,
		strategy = "exact",
		width = 48,
		widget = wibox.container.constraint,
	})
end

local function make_task_row(task, idx)
	local selected = state.sel == idx
	local done = task.done
	local time_color = done and C.overlay or C.blue
	local text_color = done and C.overlay or C.text
	local time_str = task.time ~= "" and task.time or "--:--"

	local check = wibox.widget({
		markup = '<span foreground="' .. (done and C.green or C.blue) .. '">' .. (done and "☑" or "☐") .. "</span>",
		font = FONT_CHECK,
		valign = "center",
		widget = wibox.widget.textbox,
	})
	local check_box = wibox.widget({
		{ check, halign = "center", valign = "center", widget = wibox.container.place },
		forced_width = 18,
		widget = wibox.container.background,
	})
	check:connect_signal("button::press", function(_, _, _, b)
		if b == 1 then
			toggle_task(idx)
		end
	end)

	local text = wibox.widget({
		markup = span(task.text, text_color, FONT, false),
		font = FONT,
		valign = "center",
		ellipsize = "end",
		forced_width = math.max(40, state.text_w),
		widget = wibox.widget.textbox,
	})
	text:connect_signal("button::press", function(_, _, _, b)
		if b == 1 then
			start_edit(idx)
		end
	end)

	local del = wibox.widget({
		markup = span("✕", C.overlay, FONT, false),
		font = FONT,
		align = "center",
		valign = "center",
		widget = wibox.widget.textbox,
	})
	del:connect_signal("mouse::enter", function()
		del.markup = span("✕", C.red, FONT, false)
	end)
	del:connect_signal("mouse::leave", function()
		del.markup = span("✕", C.overlay, FONT, false)
	end)
	del:connect_signal("button::press", function(_, _, _, b)
		if b == 1 then
			delete_task(idx)
		end
	end)
	local del_box = wibox.widget({
		{ del, halign = "center", valign = "center", widget = wibox.container.place },
		forced_width = 18,
		widget = wibox.container.background,
	})

	local hbox = wibox.widget({
		time_box(time_str, time_color, true, function()
			start_edit(idx)
		end),
		check_box,
		text,
		del_box,
		spacing = 6,
		layout = wibox.layout.fixed.horizontal,
	})

	local function base_bg()
		if selected then
			return C.blue .. "33"
		end
		return "#00000000"
	end
	local row = wibox.widget({
		{ { hbox, left = 8, right = 8, widget = wibox.container.margin }, valign = "center", widget = wibox.container.place },
		bg = base_bg(),
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 6)
		end,
		forced_width = state.row_w,
		forced_height = ROW_H,
		widget = wibox.container.background,
	})
	row:connect_signal("mouse::enter", function()
		if not selected then
			row.bg = C.surface1 .. "99"
		end
	end)
	row:connect_signal("mouse::leave", function()
		row.bg = base_bg()
	end)
	return row
end

local function editor_markup(kind)
	local e = state.edit
	local text = kind == "time" and e.time or e.text
	local focused = e.field == kind
	local placeholder = kind == "time" and "" or "Task…"
	local shown = text ~= "" and text or placeholder
	local color = text ~= "" and C.text or C.overlay
	local font = kind == "time" and FONT_BOLD or FONT
	return span(shown, color, font, false)
		.. (focused and ('<span foreground="' .. C.blue .. '">▏</span>') or "")
end

local function refresh_editor()
	local w = state.editor_widgets
	if not w or not state.edit then
		return
	end
	w.time.markup = editor_markup("time")
	w.text.markup = editor_markup("text")
	if state.msg_widget then
		state.msg_widget.markup = state.message and span(state.message, C.red, FONT_SMALL_BOLD, true) or ""
	end
end

local function make_editor_row()
	local time_w = math.max(28, 48)
	local text_w = math.max(40, state.row_w - 16 - time_w - 6)
	local time_tb = wibox.widget({
		markup = editor_markup("time"),
		font = FONT_BOLD,
		valign = "center",
		ellipsize = "end",
		forced_width = time_w,
		widget = wibox.widget.textbox,
	})
	local text_tb = wibox.widget({
		markup = editor_markup("text"),
		font = FONT,
		valign = "center",
		ellipsize = "end",
		forced_width = text_w,
		widget = wibox.widget.textbox,
	})
	state.editor_widgets = { time = time_tb, text = text_tb }
	time_tb:connect_signal("button::press", function(_, _, _, b)
		if b == 1 and state.edit then
			state.edit.field = "time"
			refresh_editor()
		end
	end)
	text_tb:connect_signal("button::press", function(_, _, _, b)
		if b == 1 and state.edit then
			state.edit.field = "text"
			refresh_editor()
		end
	end)
	local row_hbox = wibox.widget({
		time_tb,
		text_tb,
		spacing = 6,
		layout = wibox.layout.fixed.horizontal,
	})
	return wibox.widget({
		{ { row_hbox, left = 8, right = 8, widget = wibox.container.margin }, valign = "center", widget = wibox.container.place },
		bg = C.surface1 .. "99",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 6)
		end,
		forced_width = state.row_w,
		forced_height = ROW_H,
		widget = wibox.container.background,
	})
end

local function make_add_row()
	local text = wibox.widget({
		markup = span("+ Add a task…", C.blue, FONT, false),
		font = FONT,
		valign = "center",
		widget = wibox.widget.textbox,
	})
	local row = wibox.widget({
		{ { text, left = 8, right = 8, widget = wibox.container.margin }, valign = "center", widget = wibox.container.place },
		bg = "#00000000",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 6)
		end,
		forced_width = state.row_w,
		forced_height = ROW_H,
		widget = wibox.container.background,
	})
	row:connect_signal("mouse::enter", function()
		row.bg = C.surface1 .. "99"
	end)
	row:connect_signal("mouse::leave", function()
		row.bg = "#00000000"
	end)
	row:connect_signal("button::press", function(_, _, _, b)
		if b == 1 then
			start_add()
		end
	end)
	return row
end

local function build_strip()
	local strip_row = wibox.widget({ spacing = CHIP_GAP, layout = wibox.layout.fixed.horizontal })
	state.chip_styles = {}
	for _, day in ipairs(state.days) do
		local chip, style = make_chip(day)
		state.chip_styles[day.key] = style
		strip_row:add(chip)
	end
	local strip_area = hscroll_area()
	strip_area._offset = state.strip_offset
	strip_area:set_child(strip_row)
	state.strip_area = strip_area
	local strip_clip = wibox.container.background()
	strip_clip.shape = gears.shape.rectangle
	strip_clip:set_widget(strip_area)
	strip_clip.forced_width = state.strip_w
	strip_clip.forced_height = STRIP_H
	strip_clip:buttons(gears.table.join(
		awful.button({}, 4, function()
			select_day_delta(-1)
		end),
		awful.button({}, 5, function()
			select_day_delta(1)
		end)
	))
	state.strip_widget = wibox.widget({
		nav_button("‹", function()
			select_day_delta(-1)
		end),
		strip_clip,
		nav_button("›", function()
			select_day_delta(1)
		end),
		spacing = 8,
		layout = wibox.layout.fixed.horizontal,
		forced_height = STRIP_H,
	})
end

local function update_chips()
	for _, day in ipairs(state.days) do
		local style = state.chip_styles[day.key]
		if style then
			style()
		end
	end
end

local function vcenter(w)
	return wibox.widget({ w, valign = "center", widget = wibox.container.place })
end

render = function()
	ensure_day_visible()
	ensure_sel_visible()
	state.editor_widgets = nil
	state.msg_widget = nil
	if not state.strip_widget then
		build_strip()
		state.strip_dirty = true
	end
	if state.strip_dirty then
		update_chips()
		state.strip_dirty = false
	end
	if state.strip_area then
		state.strip_area._offset = state.strip_offset
	end
	body:reset()

	local y, m, d = daily.parse_date_key(state.selected_key)
	local date_str = y and os.date("%a %d/%m/%Y", os.time({ year = y, month = m, day = d, hour = 12 })) or state.selected_key
	local title = wibox.widget({
		markup = span(TITLE, C.text, FONT_TITLE, true),
		font = FONT_TITLE,
		valign = "center",
		widget = wibox.widget.textbox,
	})
	local date_label = wibox.widget({
		markup = span(date_str, C.blue, FONT_BOLD, true),
		font = FONT_BOLD,
		valign = "center",
		widget = wibox.widget.textbox,
	})
	local header_left = wibox.widget({
		vcenter(title),
		vcenter(date_label),
		spacing = 12,
		layout = wibox.layout.fixed.horizontal,
	})
	local today_btn = header_button("Today", C.green, select_today)
	local header = wibox.widget({
		header_left,
		nil,
		vcenter(today_btn),
		layout = wibox.layout.align.horizontal,
		forced_height = HEADER_H,
	})

	local strip = state.strip_widget

	-- task list card
	local col_header = wibox.widget({
		wibox.widget({
			{
				markup = span("TIME", C.overlay, FONT_SMALL, false),
				font = FONT_SMALL,
				valign = "center",
				widget = wibox.widget.textbox,
			},
			strategy = "exact",
			width = 48,
			widget = wibox.container.constraint,
		}),
		wibox.widget({ forced_width = 18, widget = wibox.container.background }),
		wibox.widget({
			markup = span("TASK", C.overlay, FONT_SMALL, false),
			font = FONT_SMALL,
			valign = "center",
			widget = wibox.widget.textbox,
		}),
		spacing = 6,
		layout = wibox.layout.fixed.horizontal,
		forced_height = CARD_HEADER_H,
	})
	local col_header_wrap = wibox.widget({
		{ col_header, left = 8, right = 8, widget = wibox.container.margin },
		valign = "center",
		widget = wibox.container.place,
	})

	local list = wibox.widget({ spacing = ROW_GAP, layout = wibox.layout.fixed.vertical })
	for idx, task in ipairs(state.tasks) do
		if state.edit and state.edit.mode == "edit" and state.edit.idx == idx then
			list:add(make_editor_row())
		else
			list:add(make_task_row(task, idx))
		end
	end
	if state.edit and state.edit.mode == "add" then
		list:add(make_editor_row())
	else
		if #state.tasks == 0 then
			list:add(wibox.widget({
				{
					markup = span("No tasks yet. Press a to add one", C.subtext, FONT, false),
					font = FONT,
					align = "center",
					widget = wibox.widget.textbox,
				},
				top = 24,
				bottom = 12,
				widget = wibox.container.margin,
			}))
		end
		list:add(make_add_row())
	end

	local list_area = vscroll_area(state.list_h)
	list_area._offset = state.list_offset
	list_area:set_child(list)
	state.list_area = list_area

	local thumb = base.make_widget()
	function thumb:fit(_, width)
		return width, 0
	end
	function thumb:draw(_, cr, width, height)
		if not list_area._child_h or list_area._child_h <= height or list_area._max <= 0 then
			return
		end
		local th = math.max(24, height * height / list_area._child_h)
		local ty = (height - th) * (list_area._offset / list_area._max)
		cr:set_source(gears.color(C.overlay0))
		cr:rectangle(width - THUMB_W, ty, THUMB_W, th)
		cr:fill()
	end
	list_area:connect_signal("scroll::changed", function()
		thumb:emit_signal("widget::redraw_needed")
	end)

	local list_clip = wibox.container.background()
	list_clip.shape = gears.shape.rectangle
	list_clip:set_widget(list_area)
	list_clip.forced_height = state.list_h
	list_clip:buttons(gears.table.join(
		awful.button({}, 4, function()
			scroll_list(-SCROLL_STEP)
		end),
		awful.button({}, 5, function()
			scroll_list(SCROLL_STEP)
		end)
	))
	local list_view = wibox.widget({
		list_clip,
		thumb,
		layout = wibox.layout.stack,
		forced_height = state.list_h,
	})

	local card_inner = wibox.widget({
		col_header_wrap,
		list_view,
		spacing = CARD_GAP,
		layout = wibox.layout.fixed.vertical,
	})
	local tasks_card = wibox.widget({
		{
			card_inner,
			left = CARD_PAD,
			right = CARD_PAD,
			top = 8,
			bottom = 8,
			widget = wibox.container.margin,
		},
		bg = C.surface0 .. "99",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 10)
		end,
		widget = wibox.container.background,
	})

	-- footer
	local hint = wibox.widget({
		markup = span("↑↓ select  Space toggle  Enter edit  a add  d delete  ←→ day  t today  Esc close", C.overlay, FONT_SMALL, false),
		font = FONT_SMALL,
		valign = "center",
		ellipsize = "end",
		widget = wibox.widget.textbox,
	})
	local msg = wibox.widget({
		markup = state.message and span(state.message, C.red, FONT_SMALL, true) or "",
		font = FONT_SMALL_BOLD,
		valign = "center",
		halign = "right",
		widget = wibox.widget.textbox,
	})
	state.msg_widget = msg
	local footer = wibox.widget({
		vcenter(hint),
		nil,
		vcenter(msg),
		layout = wibox.layout.align.horizontal,
		forced_height = FOOTER_H,
	})

	body:add(header)
	body:add(strip)
	body:add(tasks_card)
	body:add(footer)
end

local function handle_edit_key(mods, key)
	local e = state.edit
	if mods.Control or mods.Mod4 or mods.Mod1 then
		return
	end
	if key == "Escape" then
		cancel_edit()
		return
	end
	if key == "Return" or key == "KP_Enter" then
		commit_edit()
		return
	end
	if key == "Tab" or key == "ISO_Left_Tab" then
		e.field = e.field == "time" and "text" or "time"
		state.message = nil
		refresh_editor()
		return
	end
	if key == "BackSpace" then
		if e.field == "time" then
			e.time = drop_last_char(e.time)
		else
			e.text = drop_last_char(e.text)
		end
		state.message = nil
		refresh_editor()
		return
	end
	local ch = key_char(mods, key)
	if ch then
		if e.field == "time" then
			e.time = e.time .. ch
		else
			e.text = e.text .. ch
		end
		state.message = nil
		refresh_editor()
	end
end

local stop_keygrabber, start_keygrabber

local function close_panel()
	stop_keygrabber()
	popup.hide()
	if panel and visible then
		visible = false
		if anim_cfg.daily_notes then
			local wa = panel.screen and panel.screen.workarea or { y = 0 }
			animation.slide_y(panel, (wa.y or 0) - panel.height, function()
				if not visible then
					panel.visible = false
				end
			end, "daily_notes")
		else
			panel.visible = false
		end
	end
end

local function handle_key(mods, key)
	if state.edit then
		handle_edit_key(mods, key)
		return
	end
	if mods.Control or mods.Mod4 or mods.Mod1 then
		return
	end
	if key == "Escape" then
		close_panel()
	elseif key == "Up" then
		if #state.tasks > 0 then
			state.sel = math.max(1, state.sel - 1)
			ensure_sel_visible()
			render()
		end
	elseif key == "Down" then
		if #state.tasks > 0 then
			state.sel = math.min(#state.tasks, state.sel + 1)
			ensure_sel_visible()
			render()
		end
	elseif key == "space" or key == " " or key == "KP_Space" then
		toggle_selected()
	elseif key == "Return" or key == "KP_Enter" then
		if state.tasks[state.sel] then
			start_edit(state.sel)
		end
	elseif key == "a" and not mods.Shift then
		start_add()
	elseif key == "d" or key == "Delete" or key == "BackSpace" then
		delete_selected()
	elseif key == "Left" then
		select_day_delta(-1)
	elseif key == "Right" then
		select_day_delta(1)
	elseif key == "t" and not mods.Shift then
		select_today()
	end
end

stop_keygrabber = function()
	if keygrabber then
		keygrabber:stop()
		keygrabber = nil
	end
end

start_keygrabber = function()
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

local function ensure_panel()
	if panel then
		return
	end
	body = wibox.layout.fixed.vertical()
	body.spacing = GAP
	panel = wibox({
		visible = false,
		ontop = true,
		type = "dock",
		bg = C.base .. "D9",
		border_color = theme.focus,
		border_width = 2,
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 10)
		end,
		x = 0,
		y = -1200,
		width = 1000,
		height = 680,
	})
	panel:setup({
		body,
		margins = PAD,
		widget = wibox.container.margin,
	})
end

local function build_days()
	local days = {}
	local back = settings.daily_notes and settings.daily_notes.days_back or 30
	local ahead = settings.daily_notes and settings.daily_notes.days_ahead or 30
	local now = os.date("*t")
	for i = -back, ahead do
		local t = os.date("*t", os.time({ year = now.year, month = now.month, day = now.day + i, hour = 12 }))
		days[#days + 1] = {
			key = daily.date_key(t.year, t.month, t.day),
			y = t.year,
			m = t.month,
			d = t.day,
		}
	end
	return days
end

local function show_panel()
	ensure_panel()
	local scr = awful.screen.focused() or screen.primary
	local geo = scr.geometry
	local wa = scr.workarea
	local width = math.min(1480, math.max(900, math.floor(geo.width * 0.78)))
	width = math.min(width, geo.width - 40)
	local height = math.min(820, geo.height - 80)
	panel.screen = scr
	panel.width = width
	panel.height = height
	panel.x = geo.x + math.floor((geo.width - width) / 2)

	state.content_w = width - 2 * PAD
	state.strip_w = state.content_w - 2 * NAV_W - 16
	state.row_w = state.content_w - 2 * CARD_PAD - THUMB_RESERVE
	state.text_w = math.max(40, state.row_w - 16 - 48 - 18 - 18 - 18)
	state.list_h = math.max(80, height - CHROME_H)

	state.days = build_days()
	state.stats = {}
	for _, day in ipairs(state.days) do
		refresh_stat(day.key, daily.load(day.key))
	end
	state.selected_key = daily.today_key()
	state.tasks = daily.load(state.selected_key)
	state.sel = 1
	state.edit = nil
	state.message = nil
	state.strip_offset = 0
	state.list_offset = 0
	state.list_area = nil
	state.strip_widget = nil
	state.strip_area = nil
	state.chip_styles = {}
	state.editor_widgets = nil
	state.msg_widget = nil
	state.strip_dirty = true

	local target_y = wa.y + 30
	if anim_cfg.daily_notes then
		panel.y = wa.y - panel.height
	else
		panel.y = target_y
	end
	visible = true
	popup.show(panel, close_panel)
	start_keygrabber()
	render()
	if anim_cfg.daily_notes then
		animation.slide_y(panel, target_y, nil, "daily_notes")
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
