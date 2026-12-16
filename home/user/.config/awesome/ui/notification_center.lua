---@diagnostic disable: undefined-global
local awful = require("awful")
local gears = require("gears")
local palette = require("themes.mocha")
local theme = require("themes.theme")
local wibox = require("wibox")
local base = require("wibox.widget.base")
local markup = require("naughty.widget._markup").set_markup
local naughty = require("naughty")
local popup = require("lib.popup")
local notifications = require("lib.notifications")
local animation = require("lib.animation")

local M = {}

local PAD = 14
local SPACING = 8
local HEADER_H = 24
local ROW_GAP = 6
local SCROLL_STEP = 60
local REMOVE_W = 24
local THUMB_W = 4
local THUMB_RESERVE = THUMB_W + 4
local BAR_W = 3
local TOP_GAP = 12

local panel, header, header_text, list, area, thumb, view
local visible = false
local content_w = 0
local row_w = 0
local ALPHA = "80"

local function animate_y(to_y, done)
	if not panel then
		return
	end
	animation.slide_y(panel, to_y, done)
end

local function scroll_by(delta)
	if not area then
		return
	end
	local max = area._max or 0
	local offset = math.max(0, math.min(max, area._offset + delta))
	if offset == area._offset then
		return
	end
	area._offset = offset
	area:emit_signal("widget::layout_changed")
	area:emit_signal("scroll::changed")
end

local function scroll_area()
	local w = base.make_widget(nil, nil, { enable_properties = true })
	w._offset = 0
	w._max = 0
	w._child_h = 0

	local function child_height(self, context, width)
		if not self._child then
			return 0
		end
		return select(2, base.fit_widget(self, context, self._child, width, 1e9))
	end

	function w:set_child(c)
		self._child = c
		self:emit_signal("widget::layout_changed")
	end

	function w:fit(context, width, height)
		return width, math.min(child_height(self, context, width), height)
	end

	function w:layout(context, width, height)
		if not self._child then
			return {}
		end
		local h = child_height(self, context, width)
		self._child_h = h
		self._max = math.max(0, h - height)
		if self._offset > self._max then
			self._offset = self._max
		end
		return { base.place_widget_at(self._child, 0, -self._offset, width, h) }
	end

	return w
end

local function scroll_thumb()
	local w = base.make_widget()

	function w:fit(_, width)
		return width, 0
	end

	function w:draw(_, cr, width, height)
		if not area or not area._child_h or area._child_h <= height or area._max <= 0 then
			return
		end
		local thumb_h = math.max(24, height * height / area._child_h)
		local y = (height - thumb_h) * (area._offset / area._max)
		cr:set_source(gears.color(palette.overlay0.hex))
		cr:rectangle(width - THUMB_W, y, THUMB_W, thumb_h)
		cr:fill()
	end

	return w
end

local function pointer_inside_view()
	if not panel or not view then
		return false
	end
	local p = mouse.coords()
	if not p then
		return false
	end
	local left = panel.x + PAD
	local top = panel.y + PAD + HEADER_H + 10
	return p.x >= left
		and p.x <= left + panel.width - 2 * PAD
		and p.y >= top
		and p.y <= top + (view.forced_height or 0)
end

-- one color per app, stable across rebuilds; critical stays red
local app_palette = {
	palette.pink.hex, palette.mauve.hex, palette.red.hex, palette.maroon.hex,
	palette.peach.hex, palette.yellow.hex, palette.green.hex, palette.teal.hex,
	palette.sky.hex, palette.sapphire.hex, palette.blue.hex, palette.lavender.hex,
	palette.rosewater.hex, palette.flamingo.hex,
}

local function entry_color(entry)
	if entry.urgency == "critical" then
		return palette.red.hex
	end
	local app = (entry.app_name or ""):lower()
	if app == "" then
		return palette.sky.hex
	end
	local h = 0
	for i = 1, #app do
		h = (h * 31 + app:byte(i)) % 1000003
	end
	return app_palette[(h % #app_palette) + 1]
end

local function is_kde_connect(entry)
	local app = (entry.app_name or ""):lower()
	return app:find("kde connect", 1, true) ~= nil or app:find("kdeconnect", 1, true) ~= nil
end

local function focus_entry(entry)
	if is_kde_connect(entry) then
		return
	end

	local target
	for _, c in ipairs(entry.clients or {}) do
		if c.valid then
			if c == client.focus then
				target = c
				break
			end
			target = target or c
		end
	end

	if not target then
		local app = (entry.app_name or ""):lower()
		if app ~= "" then
			for _, c in ipairs(client.get()) do
				local class = (c.class or ""):lower()
				local instance = (c.instance or ""):lower()
				if
					(class ~= "" and (class:find(app, 1, true) or app:find(class, 1, true)))
					or (instance ~= "" and app:find(instance, 1, true))
				then
					target = c
					break
				end
			end
		end
	end

	if not target then
		return
	end

	if target.minimized then
		target.minimized = false
	end
	target:jump_to()
	M.hide()
end

local function remove_button(index, color)
	local text = wibox.widget.textbox()
	markup(text, "✕", palette.subtext0.hex, "Maple Mono NF CN bold 10")
	text.align = "center"
	text.valign = "center"

	local btn = wibox.widget({
		{
			text,
			width = REMOVE_W,
			height = REMOVE_W,
			widget = wibox.container.constraint,
		},
		bg = color .. "26",
		shape = gears.shape.rounded_rect,
		widget = wibox.container.background,
	})
	btn.forced_width = REMOVE_W
	btn.forced_height = REMOVE_W

	btn:connect_signal("mouse::enter", function()
		btn.bg = palette.red.hex .. "4D"
		markup(text, "✕", palette.red.hex, "Maple Mono NF CN bold 10")
	end)
	btn:connect_signal("mouse::leave", function()
		btn.bg = color .. "26"
		markup(text, "✕", palette.subtext0.hex, "Maple Mono NF CN bold 10")
	end)
	btn:buttons(gears.table.join(awful.button({}, 1, function()
		if pointer_inside_view() then
			notifications.remove(index)
		end
	end)))

	local box = wibox.container.place(btn)
	box.valign = "center"
	box.forced_width = REMOVE_W
	return box
end

local function build_row(entry, index)
	local color = entry_color(entry)

	local title = wibox.widget.textbox()
	markup(title, entry.title, color, "Maple Mono NF CN bold 12")

	local body = wibox.widget.textbox()
	markup(body, entry.text, palette.subtext1.hex, "Maple Mono NF CN 11")

	local meta = wibox.widget.textbox()
	meta.font = "Maple Mono NF CN 9"
	local time_str = os.date("%H:%M", entry.time)
	if entry.app_name ~= "" then
		meta:set_markup(
			"<span foreground='" .. color .. "'>" .. gears.string.xml_escape(entry.app_name)
				.. "</span>  <span foreground='" .. palette.overlay1.hex .. "'>·  " .. time_str .. "</span>"
		)
	else
		meta:set_markup("<span foreground='" .. palette.overlay1.hex .. "'>" .. time_str .. "</span>")
	end

	local content = wibox.widget({
		{
			title,
			{
				body,
				width = math.max(1, content_w - 20),
				strategy = "max",
				widget = wibox.container.constraint,
			},
			meta,
			spacing = 3,
			layout = wibox.layout.fixed.vertical,
		},
		margins = 8,
		widget = wibox.container.margin,
	})
	content.forced_width = content_w
	content:buttons(gears.table.join(awful.button({}, 1, function()
		if pointer_inside_view() then
			focus_entry(entry)
			notifications.remove(index)
		end
	end)))

	local row = wibox.widget({
		{
			{
				forced_width = BAR_W,
				bg = color,
				shape = gears.shape.rounded_rect,
				widget = wibox.container.background,
			},
			content,
			remove_button(index, color),
			spacing = SPACING,
			layout = wibox.layout.fixed.horizontal,
		},
		bg = color .. "21",
		shape = gears.shape.rounded_rect,
		widget = wibox.container.background,
	})
	row.forced_width = row_w

	row:connect_signal("mouse::enter", function()
		row.bg = color .. "3B"
	end)
	row:connect_signal("mouse::leave", function()
		row.bg = color .. "21"
	end)

	return row
end

local function header_button(icon, color)
	local text = wibox.widget.textbox()
	markup(text, icon, color, "JetBrainsMono Nerd Font Mono 12")
	text.align = "center"
	text.valign = "center"

	local btn = wibox.widget({
		{
			text,
			width = REMOVE_W,
			height = REMOVE_W,
			widget = wibox.container.constraint,
		},
		bg = color .. "26",
		shape = gears.shape.rounded_rect,
		widget = wibox.container.background,
	})
	btn.forced_width = REMOVE_W
	btn.forced_height = REMOVE_W

	btn:connect_signal("mouse::enter", function()
		btn.bg = color .. "4D"
	end)
	btn:connect_signal("mouse::leave", function()
		btn.bg = color .. "26"
	end)

	return { widget = btn, text = text }
end

local function rebuild()
	if not list then
		return
	end

	list:reset()
	local history = notifications.get_history()
	for i, entry in ipairs(history) do
		list:add(build_row(entry, i))
	end
	if #history == 0 then
		list:add({
			{
				markup = '<span foreground="' .. palette.overlay1.hex .. '">No notifications</span>',
				align = "center",
				valign = "center",
				widget = wibox.widget.textbox,
			},
			forced_height = 60,
			widget = wibox.container.background,
		})
	end

	header_text:set_markup(string.format(
		'<span foreground="%s"><b>Notifications</b></span>  <span foreground="%s">%d</span>',
		palette.pink.hex,
		palette.green.hex,
		#history
	))

	area:emit_signal("widget::layout_changed")
	area:emit_signal("scroll::changed")
end

local function create()
	if panel then
		return
	end

	list = wibox.widget({
		layout = wibox.layout.fixed.vertical,
		spacing = ROW_GAP,
	})

	area = scroll_area()
	area:set_child(list)

	local clip = wibox.container.background()
	clip.shape = gears.shape.rectangle
	clip:set_widget(area)
	clip:buttons(gears.table.join(
		awful.button({}, 4, function()
			scroll_by(-SCROLL_STEP)
		end),
		awful.button({}, 5, function()
			scroll_by(SCROLL_STEP)
		end)
	))

	thumb = scroll_thumb()
	area:connect_signal("scroll::changed", function()
		thumb:emit_signal("widget::redraw_needed")
	end)

	view = wibox.widget({
		clip,
		thumb,
		layout = wibox.layout.stack,
	})

	header_text = wibox.widget.textbox()
	header_text.font = "Maple Mono NF CN bold 13"
	header_text.valign = "center"

	local dnd = header_button("󰖔", palette.mauve.hex)
	local function refresh_dnd()
		dnd.widget.bg = naughty.suspended and theme.focus or (palette.mauve.hex .. "26")
		markup(
			dnd.text,
			"󰖔",
			naughty.suspended and palette.base.hex or palette.mauve.hex,
			"JetBrainsMono Nerd Font Mono 12"
		)
	end
	dnd.widget:connect_signal("mouse::enter", function()
		if not naughty.suspended then
			dnd.widget.bg = palette.mauve.hex .. "4D"
		end
	end)
	dnd.widget:connect_signal("mouse::leave", refresh_dnd)
	dnd.widget:buttons(gears.table.join(awful.button({}, 1, function()
		naughty.suspended = not naughty.suspended
		refresh_dnd()
	end)))
	naughty.connect_signal("property::suspended", refresh_dnd)
	refresh_dnd()

	local clear = header_button("󰆴", palette.red.hex)
	clear.widget:buttons(gears.table.join(awful.button({}, 1, function()
		notifications.clear()
	end)))

	header = wibox.widget({
		header_text,
		nil,
		{
			dnd.widget,
			clear.widget,
			spacing = 6,
			layout = wibox.layout.fixed.horizontal,
		},
		layout = wibox.layout.align.horizontal,
	})
	header.forced_height = HEADER_H

	panel = wibox({
		screen = awful.screen.focused(),
		ontop = true,
		visible = false,
		bg = "#000000cc",
		border_width = 2,
		border_color = theme.focus,
		type = "dock",
		shape = gears.shape.rounded_rect,
	})

	panel:setup({
		{
			header,
			view,
			spacing = 10,
			layout = wibox.layout.fixed.vertical,
		},
		margins = PAD,
		widget = wibox.container.margin,
	})
end

function M.show()
	create()
	awesome.emit_signal("notification_center::opened")

	local s = awful.screen.focused()
	local geo = s.geometry
	local width = math.floor(geo.width / 4)
	local height = math.floor(geo.height * 0.75)
	local top = s.workarea.y

	panel.screen = s
	panel.width = width
	panel.height = height
	panel.x = geo.x + math.floor((geo.width - width) / 2)
	panel.y = top - height

	view.forced_height = math.max(40, height - 2 * PAD - HEADER_H - 10)
	content_w = math.max(60, width - 2 * PAD - THUMB_RESERVE - BAR_W - 2 * SPACING - REMOVE_W)
	row_w = content_w + BAR_W + 2 * SPACING + REMOVE_W

	area._offset = 0
	rebuild()

	popup.show(panel, M.hide)
	panel.visible = true
	visible = true

	animate_y(top + TOP_GAP)
end

function M.hide()
	if not visible then
		return
	end
	visible = false
	popup.hide()
	local wa = panel.screen.workarea
	animate_y(wa.y - panel.height, function()
		panel.visible = false
	end)
end

function M.toggle()
	if visible then
		M.hide()
	else
		M.show()
	end
end

notifications.on_history_changed = function()
	if visible then
		rebuild()
	end
end

return M
