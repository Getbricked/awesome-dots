local awful = require("awful")
local wibox = require("wibox")
local gears = require("gears")
local theme = require("themes.theme")
local palette = require("themes.mocha")
local popup = require("lib.popup")
local passthrough = require("lib.key_passthrough")
local animation = require("lib.animation")

local M = {}

local FONT = theme.font
local FONT_TITLE = "monospace bold 13"
local FONT_SUB = "monospace bold 10"
local FONT_SMALL = "monospace bold 9"
local ALPHA = "E6" -- 0.9 opacity Mocha surfaces

local C = {
	base = palette.base.hex,
	surface0 = palette.surface0.hex,
	surface1 = palette.surface1.hex,
	surface2 = palette.surface2.hex,
	text = palette.text.hex,
	subtext = palette.subtext0.hex,
	overlay = palette.overlay1.hex,
	blue = palette.blue.hex,
	green = palette.green.hex,
	red = palette.red.hex,
	yellow = palette.yellow.hex,
}

local BT_ICON = "\u{F00AF}"
local BT_CONNECT = "\u{F00B1}"
local BT_OFF = "\u{F00B2}"
local SCRIPT_PATH = (os.getenv("HOME") or "") .. "/.config/awesome/scripts/bluetooth-repair.sh"

local panel, visible = nil, false
local keygrabber, busy_timer
local spinner_label, modal_busy_label
local on_change_cb

local state = {
	view = "list",
	adapter = nil,
	available = {},
	connected = {},
	paired = {},
	paired_list = {},
	baseline = {},
	scanning = false,
	loading = false,
	scan_busy = false,
	busy_dots = 0,
	selected = 1,
	list_offset = 0,
	selected_paired = 1,
	paired_offset = 0,
	detail_offset = 0,
	filter = "",
	filter_active = false,
	device_details = nil,
	details_from = "list",
	confirm = nil,
	result = nil,
	connecting_text = nil,
	message = nil,
	help_full = false,
	data_gen = 0,
	action_gen = 0,
}

local refresh_all, toggle_power, open_paired, open_device_details, open_info
local activate_selected, back, close_panel, render, open_confirm, cancel_confirm
local do_confirm, do_repair, connect_device, pair_device
local handle_key, move_selection, scroll_by

local function notify_change()
	if on_change_cb then
		on_change_cb()
	end
end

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
	return w
end

local function plain(text, fg, font, opts)
	opts = opts or {}
	local escaped = esc(text)
	local markup = fg and ("<span foreground='" .. fg .. "'>" .. escaped .. "</span>") or escaped
	return textbox(markup, font, opts)
end

local function glyph(g, color, size)
	local font = "JetBrainsMono Nerd Font Mono " .. tostring(size or 14)
	local markup = "<span font='" .. font .. "' foreground='" .. color .. "'>" .. g .. "</span>"
	return textbox(markup, FONT)
end

local function device_label_markup(name, mac, color)
	local label = tostring(name or mac or "")
	local markup = "<span foreground='" .. (color or C.text) .. "'>" .. esc(label) .. "</span>"
	if mac and mac ~= "" and label:upper() ~= mac:upper() then
		markup = markup
			.. "<span font='monospace bold 9' foreground='"
			.. C.overlay
			.. "'> ("
			.. esc(mac)
			.. ")</span>"
	end
	return markup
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

local function modal_width()
	return math.max(320, math.min(460, (panel and panel.width or 640) - 120))
end

local function max_list_rows()
	local h = panel and panel.height or 600
	return math.max(2, math.min(5, math.floor((h - 240) / 60)))
end

local function max_detail_rows()
	local h = panel and panel.height or 600
	return math.max(4, math.min(10, math.floor((h - 260) / 28)))
end

local function ensure_offset(selected, count, offset, visible_count)
	if selected < offset + 1 then
		offset = selected - 1
	elseif selected > offset + visible_count then
		offset = selected - visible_count
	end
	return math.max(0, math.min(offset, math.max(0, count - visible_count)))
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

local function strip_ansi(s)
	s = s or ""
	s = s:gsub("\27%[[0-9;?]*[%a]", "")
	s = s:gsub("\r", "")
	return s
end

local function clean_line(s)
	s = strip_ansi(s)
	s = s:gsub("^%s+", "")
	s = s:gsub("%s+$", "")
	return s
end

local function clean_output(stdout, stderr, fallback)
	local parts = {}
	for _, raw in ipairs({ stderr or "", stdout or "" }) do
		local text = strip_ansi(raw)
		for line in text:gmatch("[^\n]+") do
			local l = clean_line(line)
			if l ~= "" and not l:match("^%[bluetoothctl%]") and not l:match("^DBG:") then
				parts[#parts + 1] = l
			end
		end
	end
	local best
	for _, l in ipairs(parts) do
		local low = l:lower()
		if
			low:find("fail", 1, true)
			or low:find("error", 1, true)
			or low:find("authentication", 1, true)
			or low:find("not available", 1, true)
			or low:find("invalid", 1, true)
			or low:find("timed out", 1, true)
			or low:find("agent", 1, true)
		then
			best = l
		end
	end
	local s = best or parts[#parts] or fallback or "Bluetooth command failed"
	s = s:gsub("%s+", " ")
	if #s > 180 then
		s = s:sub(1, 177) .. "..."
	end
	return s
end

local function looks_like_key_issue(text)
	local t = (text or ""):lower()
	return t:find("authentication", 1, true) ~= nil
		or t:find("key", 1, true) ~= nil
		or t:find("failed to pair", 1, true) ~= nil
		or t:find("failed to connect", 1, true) ~= nil
		or t:find("bluez.error.failed", 1, true) ~= nil
		or t:find("agent", 1, true) ~= nil
end

local function run(args, cb)
	awful.spawn.easy_async(args, function(stdout, stderr, reason, code)
		local exit_code = code
		if exit_code == nil then
			exit_code = (reason == "exit") and 0 or 1
		end
		cb(stdout or "", stderr or "", exit_code)
	end)
end

local function parse_rssi(value)
	if not value then
		return nil
	end
	value = tostring(value)
	local dec = value:match("%((%-?%d+)%)")
	if dec then
		return tonumber(dec)
	end
	dec = value:match("(%-?%d+)")
	if dec then
		return tonumber(dec)
	end
	local hex = value:match("0x(%x+)")
	if hex then
		local n = tonumber(hex, 16)
		if n and n >= 2147483648 then
			n = n - 4294967296
		end
		return n
	end
	return nil
end

local function parse_device_lines(out)
	local list = {}
	for line in strip_ansi(out or ""):gmatch("[^\n]+") do
		local l = clean_line(line)
		local mac, name = l:match("^Device%s+([0-9A-Fa-f:]+)%s*(.*)$")
		if mac then
			list[#list + 1] = { mac = mac:upper(), name = (name ~= "" and name or nil) }
		end
	end
	return list
end

local function device_map(out)
	local map = {}
	for _, d in ipairs(parse_device_lines(out or "")) do
		map[d.mac] = d.name or d.mac
	end
	return map
end

local function parse_info(out)
	local props = {}
	local uuids = {}
	local raw = strip_ansi(out or "")
	local first_mac = raw:match("^Device%s+([0-9A-Fa-f:]+)")
	for line in raw:gmatch("[^\n]+") do
		local l = clean_line(line)
		if l ~= "" and not l:match("^Device%s") and not l:match("^DBG:") then
			local k, v = l:match("^([^:]+):%s*(.*)$")
			if k and v then
				k = k:gsub("%s+$", "")
				if k == "UUID" then
					uuids[#uuids + 1] = v
				elseif
					not k:find("ManufacturerData")
					and not k:find("ServiceData")
					and not k:find("Advertising")
					and not k:find("Sets")
					and not k:find("PreferredBearer")
					and not k:find("WakeAllowed")
					and not k:find("CablePairing")
					and not k:find("LegacyPairing")
					and not k:find("BREDR.")
				then
					props[k] = v
				end
			end
		end
	end
	if not props.Address and first_mac then
		props.Address = first_mac:upper()
	end
	return props, uuids
end

local function format_battery(value)
	if not value or value == "" then
		return nil
	end
	local pct = value:match("%((%d+)%)") or value:match("^(%d+)%%$") or value:match("^(%d+)$")
	if pct then
		return pct .. "%"
	end
	local hex = value:match("0x(%x+)")
	if hex then
		local n = tonumber(hex, 16)
		if n then
			return tostring(n) .. "%"
		end
	end
	return value
end

local function display_name_for(mac)
	if state.paired[mac] then
		return state.paired[mac]
	end
	if state.connected[mac] then
		return state.connected[mac]
	end
	if state.available[mac] and state.available[mac].name then
		return state.available[mac].name
	end
	return mac
end

local function is_mac_like_name(name, mac)
	if not name or name == "" then
		return true
	end
	local compact = tostring(name):upper():gsub("[^0-9A-F]", "")
	if #compact == 12 then
		if not mac then
			return true
		end
		return compact == tostring(mac):upper():gsub("[^0-9A-F]", "")
	end
	return false
end

local function update_scan_device(mac, name, rssi)
	mac = mac:upper()
	local e = state.available[mac]
	if not e then
		e = {
			mac = mac,
			name = name or state.connected[mac] or state.paired[mac] or mac,
			paired = state.paired[mac] ~= nil,
			connected = state.connected[mac] ~= nil,
		}
		state.available[mac] = e
	end
	if name and name ~= "" then
		e.name = name
	end
	if rssi then
		e.rssi = rssi
	end
	if state.paired[mac] and (not e.name or e.name == "" or e.name == mac) then
		e.name = state.paired[mac]
	end
	e.paired = state.paired[mac] ~= nil
	e.connected = state.connected[mac] ~= nil
	return e
end

local function build_rows()
	local all = {}
	for mac, e in pairs(state.available) do
		local name = e.name or state.paired[mac] or state.connected[mac] or mac
		if not is_mac_like_name(name, mac) then
			local entry = {
				mac = mac,
				name = name,
				rssi = e.rssi,
				paired = state.paired[mac] ~= nil,
				connected = state.connected[mac] ~= nil,
			}
			all[#all + 1] = entry
		end
	end
	table.sort(all, function(a, b)
		local ak = a.connected and 0 or (a.paired and 1 or 2)
		local bk = b.connected and 0 or (b.paired and 1 or 2)
		if ak ~= bk then
			return ak < bk
		end
		local ar = a.rssi or -999
		local br = b.rssi or -999
		if ar ~= br then
			return ar > br
		end
		return (a.name or ""):lower() < (b.name or ""):lower()
	end)
	local paired_count = 0
	for _, r in ipairs(all) do
		if r.paired then
			paired_count = paired_count + 1
		end
	end
	local total = #all
	local needle = state.filter:lower()
	local filtered = {}
	if needle == "" then
		for _, r in ipairs(all) do
			filtered[#filtered + 1] = r
		end
	else
		for _, r in ipairs(all) do
			if (r.name or ""):lower():find(needle, 1, true) or (r.mac or ""):lower():find(needle, 1, true) then
				filtered[#filtered + 1] = r
			end
		end
	end
	return filtered, {
		total = total,
		paired = paired_count,
		available = total,
	}
end

local function set_result(ok, text, detail, opts)
	opts = opts or {}
	state.result = {
		ok = ok,
		text = text,
		detail = detail,
		can_repair = opts.can_repair or false,
		can_blueman = opts.can_blueman or false,
		mac = opts.mac,
		name = opts.name,
	}
	state.view = "result"
	render()
end

local function set_message(text, color)
	state.message = { text = text, color = color or C.subtext }
	render()
end

local function start_connecting(text)
	state.view = "connecting"
	state.connecting_text = text
	state.action_gen = state.action_gen + 1
	render()
	return state.action_gen
end

local function busy_tick()
	if not visible or (not state.scanning and state.view ~= "connecting") then
		if busy_timer then
			busy_timer:stop()
		end
		return
	end
	state.busy_dots = (state.busy_dots + 1) % 4
	local dots = string.rep(".", state.busy_dots)
	if spinner_label then
		spinner_label.markup = "<span foreground='" .. C.blue .. "'>Scanning" .. dots .. "</span>"
	end
	if modal_busy_label then
		modal_busy_label.markup = "<span foreground='" .. C.blue .. "'>" .. esc(state.connecting_text or "Working") .. dots .. "</span>"
	end
end

local function sync_busy()
	local need = visible and (state.scanning or state.view == "connecting")
	if need then
		if not busy_timer then
			busy_timer = gears.timer({
				timeout = 0.35,
				autostart = false,
				callback = busy_tick,
			})
		end
		if not busy_timer.started then
			busy_timer:start()
		end
	elseif busy_timer and busy_timer.started then
		busy_timer:stop()
	end
end

local function stop_busy()
	if busy_timer and busy_timer.started then
		busy_timer:stop()
	end
end

local function render_header()
	spinner_label = nil
	local powered = state.adapter ~= nil and state.adapter.powered
	local icon = glyph(powered and BT_ICON or BT_OFF, powered and C.blue or C.red, 16)
	local title = plain("Bluetooth", C.text, FONT_TITLE)
	local left_items = { icon, title }
	if state.scanning then
		spinner_label = textbox(
			"<span foreground='" .. C.blue .. "'>Scanning" .. string.rep(".", state.busy_dots or 0) .. "</span>",
			FONT_SUB
		)
		left_items[#left_items + 1] = spinner_label
	end
	local left = hbox(left_items, 8)

	local toggle_fg = powered and C.green or C.red
	local toggle_btn = pill_button(powered and "Bluetooth On" or "Bluetooth Off", {
		fg = toggle_fg,
		bg = toggle_fg .. "26",
		hover = toggle_fg .. "40",
		font = FONT_SUB,
		padx = 8,
		pady = 4,
	}, function()
		toggle_power()
	end)
	local refresh_btn = header_button("Refresh", C.blue, function()
		refresh_all(true)
	end)
	local paired_label = (state.view == "paired" or state.view == "details") and "Back" or "Paired"
	local paired_btn = header_button(paired_label, C.text, function()
		if state.view == "paired" or state.view == "details" then
			back()
		else
			open_paired()
		end
	end)
	local close_btn = header_button("Close", C.subtext, function()
		close_panel()
	end)
	local right = hbox({ toggle_btn, refresh_btn, paired_btn, close_btn }, 6)
	local empty = wibox.widget.textbox()
	local row = wibox.widget({
		left,
		empty,
		right,
		layout = wibox.layout.align.horizontal,
	})
	return constrain_height(row, 28)
end

local function render_list_title(rows, meta)
	local title = plain("Bluetooth Devices", C.text, FONT_TITLE)
	local count_text = string.format("%d Available · %d Paired", meta.available, meta.paired)
	local any_connected = next(state.connected) ~= nil
	if not state.adapter then
		count_text = count_text .. " · No adapter"
	elseif not state.adapter.powered then
		count_text = count_text .. " · Bluetooth off"
	elseif any_connected then
		count_text = count_text .. " · Connected"
	end
	local subtitle = plain(count_text, C.subtext, FONT_SUB, { ellipsize = "end" })
	local left = vbox({ title, subtitle }, 2)
	local right_items = {}
	if state.filter ~= "" then
		right_items[#right_items + 1] = badge(string.format("%d/%d shown", #rows, meta.total), C.blue, C.blue .. "26")
	end
	local right = #right_items > 0 and hbox(right_items, 4) or wibox.widget.textbox()
	local empty = wibox.widget.textbox()
	return wibox.widget({
		left,
		empty,
		right,
		layout = wibox.layout.align.horizontal,
	})
end

local function render_search_field()
	local active = state.filter_active
	local has = state.filter ~= ""
	local prefix = margin(plain("Filter", active and C.blue or C.subtext, FONT_SUB), 0, 8, 0, 0)
	local display = has and state.filter or "devices..."
	local field = textbox(
		has and ("<span foreground='" .. C.text .. "'>" .. esc(display) .. "</span>")
			or ("<span foreground='" .. C.overlay .. "'>" .. esc(display) .. "</span>"),
		FONT,
		{ ellipsize = "end" }
	)
	local right
	if active then
		right = plain("Enter keep · Esc clear", C.overlay, FONT_SMALL)
	else
		right = wibox.widget.textbox()
	end
	local inner = wibox.widget({
		prefix,
		field,
		right,
		layout = wibox.layout.align.horizontal,
	})
	local bgc = active and (C.surface1 .. ALPHA) or (C.surface0 .. ALPHA)
	local hover = active and bgc or (C.surface1 .. ALPHA)
	local w = card(margin(inner, 10, 10, 8, 8), bgc, 8, 0)
	w:connect_signal("mouse::enter", function()
		if not state.filter_active then
			w.bg = hover
		end
	end)
	w:connect_signal("mouse::leave", function()
		if not state.filter_active then
			w.bg = bgc
		end
	end)
	w:connect_signal("button::press", function(_, _, _, button)
		if button == 1 and not state.filter_active then
			state.filter_active = true
			state.help_full = false
			render()
		end
	end)
	return w
end

local function rssi_color(rssi)
	if not rssi then
		return C.overlay
	end
	if rssi > -60 then
		return C.green
	elseif rssi > -75 then
		return C.yellow
	end
	return C.red
end

local function render_device_row(entry, idx, selected)
	local g = glyph(entry.connected and BT_CONNECT or BT_ICON, entry.connected and C.green or C.blue, 14)
	local mid = textbox(device_label_markup(entry.name, entry.mac, selected and C.blue or C.text), FONT, {
		ellipsize = "end",
	})
	local chips = {}
	if entry.connected then
		chips[#chips + 1] = badge("Active", C.green, C.green .. "26")
	end
	if entry.paired and not entry.connected then
		chips[#chips + 1] = badge("Paired", C.blue, C.blue .. "26")
	end
	local right = #chips > 0 and hbox(chips, 4) or wibox.widget.textbox()
	local line1 = wibox.widget({
		g,
		mid,
		right,
		layout = wibox.layout.align.horizontal,
	})
	local rssi_text = entry.rssi and ("RSSI " .. tostring(entry.rssi) .. " dBm") or "RSSI —"
	local state_text = entry.paired and "Paired" or "Available"
	local line2 = hbox({
		plain(rssi_text, rssi_color(entry.rssi), FONT_SMALL),
		plain("·", C.overlay, FONT_SMALL),
		plain(state_text, C.subtext, FONT_SMALL),
	}, 6)
	local content = vbox({ line1, line2 }, 3)
	local bgc = selected and (C.surface1 .. ALPHA) or (C.surface0 .. ALPHA)
	local hover = selected and bgc or (C.surface1 .. ALPHA)
	local w = card(content, bgc, 8, { left = 10, right = 10, top = 8, bottom = 8 })
	if not selected then
		w:connect_signal("mouse::enter", function()
			w.bg = hover
		end)
		w:connect_signal("mouse::leave", function()
			w.bg = bgc
		end)
	end
	w:connect_signal("button::press", function(_, _, _, button)
		if button == 1 then
			state.selected = idx
			activate_selected()
		elseif button == 4 then
			scroll_by(-1)
		elseif button == 5 then
			scroll_by(1)
		end
	end)
	return w
end

local function render_message_banner(msg)
	local color = msg.color or C.subtext
	return card(
		margin(plain(msg.text, color, FONT_SUB, { wrap = "word_char" }), 10, 10, 7, 7),
		color .. "26",
		8,
		0
	)
end

local function empty_card(title, detail, action)
	local children = {
		plain(title, C.text, FONT_TITLE),
		plain(detail, C.subtext, FONT_SUB, { wrap = "word_char" }),
	}
	if action then
		local fg = action.fg or C.blue
		children[#children + 1] = hbox({
			pill_button(action.label, {
				fg = fg,
				bg = fg .. "26",
				hover = fg .. "40",
				font = FONT_SUB,
			}, action.onclick),
		}, 0)
	end
	return card(margin(vbox(children, 8), 18, 18, 16, 16), C.surface0 .. ALPHA, 10, 0)
end

local function render_list_body(rows)
	local children = {}
	if not state.adapter then
		children[#children + 1] = empty_card("No Bluetooth adapter", "Connect an adapter or check bluetoothd.", {
			label = "Refresh",
			fg = C.blue,
			onclick = function()
				refresh_all(true)
			end,
		})
	elseif not state.adapter.powered then
		children[#children + 1] = empty_card("Bluetooth is off", "Enable Bluetooth to scan for devices.", {
			label = "Turn Bluetooth On",
			fg = C.blue,
			onclick = function()
				toggle_power()
			end,
		})
	elseif #rows == 0 then
		if state.scanning or state.loading then
			children[#children + 1] = empty_card("Scanning for devices...", "Devices will appear here.", nil)
		elseif state.filter ~= "" then
			children[#children + 1] = empty_card("No devices match filter", "Try a different name or address.", {
				label = "Clear filter",
				fg = C.blue,
				onclick = function()
					state.filter = ""
					state.filter_active = false
					state.selected = 1
					state.list_offset = 0
					render()
				end,
			})
		else
			children[#children + 1] = empty_card("No Bluetooth devices found", "Try refreshing the scan.", {
				label = "Refresh",
				fg = C.blue,
				onclick = function()
					refresh_all(true)
				end,
			})
		end
	else
		local max_rows = max_list_rows()
		if state.selected < 1 then
			state.selected = 1
		end
		if state.selected > #rows then
			state.selected = #rows
		end
		local max_offset = math.max(0, #rows - max_rows)
		if state.list_offset > max_offset then
			state.list_offset = max_offset
		end
		if state.selected < state.list_offset + 1 then
			state.list_offset = state.selected - 1
		elseif state.selected > state.list_offset + max_rows then
			state.list_offset = state.selected - max_rows
		end
		if state.list_offset < 0 then
			state.list_offset = 0
		end
		local last = math.min(#rows, state.list_offset + max_rows)
		for i = state.list_offset + 1, last do
			children[#children + 1] = render_device_row(rows[i], i, i == state.selected)
		end
	end
	if state.message then
		children[#children + 1] = render_message_banner(state.message)
	end
	return vbox(children, 8)
end

local function render_paired_body()
	local list = state.paired_list
	local children = {}
	if #list == 0 then
		children[#children + 1] = empty_card("No paired devices", "Pair a device from the main list.", nil)
		return vbox(children, 8)
	end
	local max_rows = max_list_rows()
	if state.selected_paired < 1 then
		state.selected_paired = 1
	end
	if state.selected_paired > #list then
		state.selected_paired = #list
	end
	local max_offset = math.max(0, #list - max_rows)
	if state.paired_offset > max_offset then
		state.paired_offset = max_offset
	end
	if state.selected_paired < state.paired_offset + 1 then
		state.paired_offset = state.selected_paired - 1
	elseif state.selected_paired > state.paired_offset + max_rows then
		state.paired_offset = state.selected_paired - max_rows
	end
	if state.paired_offset < 0 then
		state.paired_offset = 0
	end
	local last = math.min(#list, state.paired_offset + max_rows)
	for i = state.paired_offset + 1, last do
		local p = list[i]
		local connected = state.connected[p.mac] ~= nil
		local name = state.paired[p.mac] or p.name or p.mac
		local selected = i == state.selected_paired
		local left = glyph(BT_ICON, C.blue, 14)
		local mid = textbox(device_label_markup(name, p.mac, selected and C.blue or C.text), FONT, {
			ellipsize = "end",
		})
		local right = connected and badge("Active", C.green, C.green .. "26") or wibox.widget.textbox()
		local line1 = wibox.widget({
			left,
			mid,
			right,
			layout = wibox.layout.align.horizontal,
		})
		local line2 = hbox({
			plain(connected and "Connected" or "Paired", connected and C.green or C.subtext, FONT_SMALL),
		}, 6)
		local bgc = selected and (C.surface1 .. ALPHA) or (C.surface0 .. ALPHA)
		local hover = selected and bgc or (C.surface1 .. ALPHA)
		local row = card(vbox({ line1, line2 }, 3), bgc, 8, { left = 10, right = 10, top = 8, bottom = 8 })
		if not selected then
			row:connect_signal("mouse::enter", function()
				row.bg = hover
			end)
			row:connect_signal("mouse::leave", function()
				row.bg = bgc
			end)
		end
		local idx = i
		local device = { mac = p.mac, name = name }
		row:connect_signal("button::press", function(_, _, _, button)
			if button == 1 then
				state.selected_paired = idx
				open_device_details(device.mac, device.name, "paired")
			elseif button == 4 then
				scroll_by(-1)
			elseif button == 5 then
				scroll_by(1)
			end
		end)
		children[#children + 1] = row
	end
	return vbox(children, 8)
end

local function render_connecting_modal()
	modal_busy_label = textbox(
		"<span foreground='" .. C.blue .. "'>"
			.. esc(state.connecting_text or "Working")
			.. string.rep(".", state.busy_dots or 0)
			.. "</span>",
		FONT_TITLE,
		{ wrap = "word_char" }
	)
	local sub = plain("This can take a few seconds.", C.subtext, FONT_SUB)
	local cardw = card(margin(vbox({ modal_busy_label, sub }, 6), 18, 18, 16, 16), C.surface0 .. ALPHA, 10, 0)
	return place(constrain_width(cardw, modal_width()), "center", "top")
end

local function render_result_modal()
	local r = state.result or { ok = false, text = "Unknown result" }
	local color = r.ok and C.green or C.red
	local content = {}
	content[#content + 1] = plain(r.text or (r.ok and "Done" or "Failed"), color, FONT_TITLE, { wrap = "word_char" })
	if r.detail and r.detail ~= "" then
		content[#content + 1] = plain(r.detail, C.subtext, FONT_SUB, { wrap = "word_char" })
	end
	content[#content + 1] = plain("Enter or Esc to return", C.overlay, FONT_SMALL)
	local buttons = {
		pill_button("Back", {
			fg = C.subtext,
			bg = C.surface1 .. ALPHA,
			hover = C.surface2 .. ALPHA,
			font = FONT_SUB,
		}, function()
			back()
		end),
	}
	if r.can_blueman then
		buttons[#buttons + 1] = pill_button("Open Blueman", {
			fg = C.blue,
			bg = C.blue .. "26",
			hover = C.blue .. "40",
			font = FONT_SUB,
		}, function()
			awful.spawn("blueman-manager", false)
		end)
	end
	if r.can_repair and r.mac then
		buttons[#buttons + 1] = pill_button("Repair & Connect", {
			fg = C.yellow,
			bg = C.yellow .. "26",
			hover = C.yellow .. "40",
			font = FONT_SUB,
		}, function()
			open_confirm("repair", r.mac, r.name or display_name_for(r.mac))
		end)
	end
	content[#content + 1] = right_align(hbox(buttons, 8))
	local cardw = card(margin(vbox(content, 10), 18, 18, 16, 16), C.surface0 .. ALPHA, 10, 0)
	return place(constrain_width(cardw, modal_width()), "center", "top")
end

local function render_confirm_modal()
	local c = state.confirm or { kind = "disconnect", name = "device" }
	local title, body, confirm_label, confirm_fg
	if c.kind == "disconnect" then
		title = "Disconnect from " .. c.name .. "?"
		body = "The Bluetooth connection will be closed."
		confirm_label = "Disconnect"
		confirm_fg = C.red
	elseif c.kind == "forget" then
		title = "Forget " .. c.name .. "?"
		body = "This removes the saved pairing from this computer."
		confirm_label = "Forget"
		confirm_fg = C.red
	else
		title = "Repair pairing for " .. c.name .. "?"
		body = "This removes saved pairing and re-pairs the device. Put " .. c.name .. " in pairing mode first."
		confirm_label = "Repair & Connect"
		confirm_fg = C.yellow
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
			pill_button(confirm_label, {
				fg = confirm_fg,
				bg = confirm_fg .. "26",
				hover = confirm_fg .. "40",
				font = FONT_SUB,
			}, function()
				do_confirm()
			end),
		}, 8)),
	}
	local cardw = card(margin(vbox(content, 12), 18, 18, 16, 16), C.surface0 .. ALPHA, 10, 0)
	return place(constrain_width(cardw, modal_width()), "center", "top")
end

local function render_details_modal()
	local data = state.device_details or { loading = true, title = "Device" }
	local title_name = "Device Details" .. (data.name and (": " .. data.name) or "")
	local title = textbox(device_label_markup(title_name, data.mac, C.text), FONT_TITLE, { wrap = "word_char" })
	local content = { title }
	if data.loading then
		content[#content + 1] = plain("Loading device details...", C.subtext, FONT_SUB)
	elseif data.error then
		content[#content + 1] = card(
			margin(plain(data.error, C.red, FONT_SUB, { wrap = "word_char" }), 10, 10, 7, 7),
			C.red .. "26",
			8,
			0
		)
	else
		local rows = data.rows or {}
		local max_rows = max_detail_rows()
		local max_offset = math.max(0, #rows - max_rows)
		if state.detail_offset > max_offset then
			state.detail_offset = max_offset
		end
		if state.detail_offset < 0 then
			state.detail_offset = 0
		end
		local lines = {}
		local last = math.min(#rows, state.detail_offset + max_rows)
		for i = state.detail_offset + 1, last do
			local row = rows[i]
			local lbl = constrain_width(plain(row[1], C.subtext, FONT_SUB, { ellipsize = "end" }), 130)
			local val = plain(tostring(row[2] or "—"), C.text, FONT, { ellipsize = "end" })
			lines[#lines + 1] = wibox.widget({
				lbl,
				val,
				layout = wibox.layout.align.horizontal,
			})
		end
		content[#content + 1] = vbox(lines, 6)
		if #rows > max_rows then
			content[#content + 1] = plain("j/k or wheel to scroll", C.overlay, FONT_SMALL)
		end
	end
	local buttons = {
		pill_button("Back", {
			fg = C.subtext,
			bg = C.surface1 .. ALPHA,
			hover = C.surface2 .. ALPHA,
			font = FONT_SUB,
		}, function()
			back()
		end),
	}
	if not data.loading and not data.error and data.mac then
		local name = data.name or data.mac
		buttons[#buttons + 1] = pill_button("Repair", {
			fg = C.yellow,
			bg = C.yellow .. "26",
			hover = C.yellow .. "40",
			font = FONT_SUB,
		}, function()
			open_confirm("repair", data.mac, name)
		end)
		if data.paired then
			buttons[#buttons + 1] = pill_button("Forget", {
				fg = C.red,
				bg = C.red .. "26",
				hover = C.red .. "40",
				font = FONT_SUB,
			}, function()
				open_confirm("forget", data.mac, name)
			end)
			if data.connected then
				buttons[#buttons + 1] = pill_button("Disconnect", {
					fg = C.red,
					bg = C.red .. "26",
					hover = C.red .. "40",
					font = FONT_SUB,
				}, function()
					open_confirm("disconnect", data.mac, name)
				end)
			else
				buttons[#buttons + 1] = pill_button("Connect", {
					fg = C.blue,
					bg = C.blue .. "26",
					hover = C.blue .. "40",
					font = FONT_SUB,
				}, function()
					connect_device(data.mac, name)
				end)
			end
		elseif not data.connected then
			buttons[#buttons + 1] = pill_button("Pair & Connect", {
				fg = C.blue,
				bg = C.blue .. "26",
				hover = C.blue .. "40",
				font = FONT_SUB,
			}, function()
				pair_device(data.mac, name)
			end)
		else
			buttons[#buttons + 1] = pill_button("Disconnect", {
				fg = C.red,
				bg = C.red .. "26",
				hover = C.red .. "40",
				font = FONT_SUB,
			}, function()
				open_confirm("disconnect", data.mac, name)
			end)
		end
	end
	if data.loading or data.error then
		if data.mac then
			buttons[#buttons + 1] = pill_button("Repair", {
				fg = C.yellow,
				bg = C.yellow .. "26",
				hover = C.yellow .. "40",
				font = FONT_SUB,
			}, function()
				open_confirm("repair", data.mac, data.name or data.mac)
			end)
		end
	end
	content[#content + 1] = right_align(hbox(buttons, 8))
	local cardw = card(margin(vbox(content, 12), 18, 18, 16, 16), C.surface0 .. ALPHA, 10, 0)
	cardw:connect_signal("button::press", function(_, _, _, button)
		if button == 4 then
			scroll_by(-1)
		elseif button == 5 then
			scroll_by(1)
		end
	end)
	return place(constrain_width(cardw, modal_width()), "center", "top")
end

local function render_active_view()
	if state.view == "connecting" then
		return render_connecting_modal()
	elseif state.view == "result" then
		return render_result_modal()
	elseif state.view == "confirm" then
		return render_confirm_modal()
	elseif state.view == "details" then
		return render_details_modal()
	end
	return place(wibox.widget.textbox(), "center", "top")
end

local function render_footer()
	local items = {}
	if state.view == "list" and state.filter_active then
		items[#items + 1] = hint_chip("Enter", "Keep", function()
			state.filter_active = false
			render()
		end)
		items[#items + 1] = hint_chip("Esc", "Clear", function()
			state.filter = ""
			state.filter_active = false
			state.selected = 1
			state.list_offset = 0
			render()
		end)
		items[#items + 1] = plain("Type to filter devices...", C.overlay, FONT_SMALL)
	elseif state.view == "list" then
		items[#items + 1] = hint_chip("r", "Refresh", function()
			refresh_all(true)
		end)
		items[#items + 1] = hint_chip("t", "Toggle", function()
			toggle_power()
		end)
		items[#items + 1] = hint_chip("/", "Filter", function()
			state.filter_active = true
			state.help_full = false
			render()
		end)
		items[#items + 1] = hint_chip("i", "Info", function()
			open_info()
		end)
		items[#items + 1] = hint_chip("p", "Paired", function()
			open_paired()
		end)
		items[#items + 1] = hint_chip("?", "Help", function()
			state.help_full = not state.help_full
			render()
		end)
		items[#items + 1] = hint_chip("Esc", "Close", function()
			close_panel()
		end)
	elseif state.view == "paired" then
		items[#items + 1] = hint_chip("Enter", "Details", function()
			local p = state.paired_list[state.selected_paired]
			if p then
				open_device_details(p.mac, state.paired[p.mac] or p.name or p.mac, "paired")
			end
		end)
		items[#items + 1] = hint_chip("r", "Refresh", function()
			refresh_all(false)
		end)
		items[#items + 1] = hint_chip("Esc", "Back", function()
			state.view = "list"
			render()
		end)
	elseif state.view == "details" then
		items[#items + 1] = hint_chip("j/k", "Scroll", function()
			scroll_by(1)
		end)
		items[#items + 1] = hint_chip("x", "Repair", function()
			local d = state.device_details
			if d and d.mac then
				open_confirm("repair", d.mac, d.name or d.mac)
			end
		end)
		items[#items + 1] = hint_chip("Esc", "Back", function()
			back()
		end)
	elseif state.view == "result" then
		items[#items + 1] = hint_chip("Enter", "Continue", function()
			back()
		end)
		items[#items + 1] = hint_chip("Esc", "Back", function()
			back()
		end)
	elseif state.view == "confirm" then
		local label = "Confirm"
		if state.confirm then
			if state.confirm.kind == "disconnect" then
				label = "Disconnect"
			elseif state.confirm.kind == "forget" then
				label = "Forget"
			elseif state.confirm.kind == "repair" then
				label = "Repair"
			end
		end
		items[#items + 1] = hint_chip("Enter", label, function()
			do_confirm()
		end)
		items[#items + 1] = hint_chip("Esc", "Cancel", function()
			cancel_confirm()
		end)
	elseif state.view == "connecting" then
		items[#items + 1] = hint_chip("Esc", "Close", function()
			close_panel()
		end)
	end

	local line1 = hbox(items, 6)
	if state.help_full then
		local extra = plain(
			"j/k or arrows: move  ·  Enter: select/connect  ·  d: disconnect  ·  x: repair  ·  q: close",
			C.overlay,
			FONT_SMALL
		)
		return vbox({ line1, extra }, 4)
	end
	return line1
end

local function render_root()
	local header = render_header()
	local top, mid, bottom
	if state.view == "list" then
		local rows, meta = build_rows()
		top = vbox({
			header,
			render_list_title(rows, meta),
			render_search_field(),
		}, 8)
		mid = render_list_body(rows)
	elseif state.view == "paired" then
		top = vbox({
			header,
			plain(string.format("Paired Devices (%d)", #state.paired_list), C.text, FONT_TITLE),
		}, 8)
		local line = plain("Enter a paired device to view its details", C.subtext, FONT_SUB)
		top:add(line)
		mid = render_paired_body()
	else
		top = header
		mid = render_active_view()
	end
	bottom = render_footer()
	local content = wibox.widget({
		top,
		mid,
		bottom,
		layout = wibox.layout.align.vertical,
	})
	return margin(content, 20, 20, 16, 16)
end

render = function()
	if not panel then
		return
	end
	spinner_label = nil
	modal_busy_label = nil
	panel:set_widget(render_root())
	sync_busy()
end

local function load_summary(gen, cb)
	run({ "bluetoothctl", "show" }, function(show_out, _, _)
		if gen ~= state.data_gen then
			return
		end
		local text = strip_ansi(show_out or "")
		local ctrl = text:match("Controller%s+([0-9A-Fa-f:]+)")
		if not ctrl or text == "" then
			state.adapter = nil
			state.available = {}
			state.connected = {}
			state.paired = {}
			state.paired_list = {}
			state.baseline = {}
			cb()
			return
		end
		local powered = text:match("Powered:%s*yes") ~= nil
		local alias = text:match("Alias:%s*([^\n]+)") or text:match("Name:%s*([^\n]+)") or ctrl
		state.adapter = {
			mac = ctrl:upper(),
			powered = powered,
			name = clean_line(alias),
		}
		if not powered then
			state.connected = {}
		end
		local remaining = 3
		local function done()
			remaining = remaining - 1
			if remaining > 0 then
				return
			end
			if gen ~= state.data_gen then
				return
			end
			if not state.adapter or not state.adapter.powered then
				state.connected = {}
				state.available = {}
			else
				for mac, name in pairs(state.connected) do
					local e = state.available[mac]
					if not e then
						e = { mac = mac }
						state.available[mac] = e
					end
					e.name = e.name or state.paired[mac] or name
					e.connected = true
				end
				for mac, e in pairs(state.available) do
					e.paired = state.paired[mac] ~= nil
					e.connected = state.connected[mac] ~= nil
					if not e.name or e.name == "" then
						e.name = state.paired[mac] or state.connected[mac] or mac
					end
				end
			end
			local list = {}
			for mac, name in pairs(state.paired) do
				list[#list + 1] = { mac = mac, name = name }
			end
			table.sort(list, function(a, b)
				return (a.name or a.mac):lower() < (b.name or b.mac):lower()
			end)
			state.paired_list = list
			cb()
		end
		run({ "bluetoothctl", "devices", "Paired" }, function(out, _, _)
			if gen ~= state.data_gen then
				return
			end
			state.paired = device_map(out)
			done()
		end)
		run({ "bluetoothctl", "devices", "Connected" }, function(out, _, _)
			if gen ~= state.data_gen then
				return
			end
			state.connected = device_map(out)
			done()
		end)
		run({ "bluetoothctl", "devices" }, function(out, _, _)
			if gen ~= state.data_gen then
				return
			end
			local map = {}
			for _, d in ipairs(parse_device_lines(out)) do
				map[d.mac] = d.name or d.mac
			end
			state.baseline = map
			done()
		end)
	end)
end

local function start_scan(gen)
	if state.scan_busy then
		render()
		return
	end
	state.scanning = true
	state.loading = false
	state.scan_busy = true

	local keep = {}
	for mac, name in pairs(state.connected) do
		local e = state.available[mac] or { mac = mac }
		e.mac = mac
		e.name = e.name or state.paired[mac] or name
		e.connected = true
		e.paired = state.paired[mac] ~= nil
		keep[mac] = e
	end
	state.available = keep
	state.selected = 1
	state.list_offset = 0
	state.message = nil
	render()

	local function handle_line(raw)
		if gen ~= state.data_gen then
			return
		end
		local line = clean_line(raw)
		local new_mac, new_name = line:match("%[NEW%] Device%s+([0-9A-Fa-f:]+)%s*(.*)")
		if new_mac then
			local name = clean_line(new_name or "")
			if name ~= "" then
				update_scan_device(new_mac, name, nil)
				-- a NEW device without RSSI may be newly discovered
				render()
			end
			return
		end
		local chg_mac, prop, val = line:match("%[CHG%] Device%s+([0-9A-Fa-f:]+)%s+([%w]+):%s*(.*)")
		if chg_mac then
			chg_mac = chg_mac:upper()
			val = clean_line(val or "")
			if prop == "RSSI" then
				if val ~= "" and not val:match("^nil") then
					local rssi = parse_rssi(val)
					update_scan_device(chg_mac, nil, rssi)
					render()
				end
			elseif prop == "Name" or prop == "Alias" then
				if val ~= "" then
					local e = update_scan_device(chg_mac, val, nil)
					if e then
						render()
					end
				end
			elseif prop == "Connected" then
				if val:lower():match("^yes") then
					state.connected[chg_mac] = (state.available[chg_mac] and state.available[chg_mac].name)
						or state.paired[chg_mac]
						or chg_mac
					update_scan_device(chg_mac, state.connected[chg_mac], nil)
					notify_change()
					render()
				elseif val:lower():match("^no") then
					state.connected[chg_mac] = nil
					local e = state.available[chg_mac]
					if e then
						e.connected = false
						render()
					end
					notify_change()
				end
			end
			return
		end
		local del_mac = line:match("%[DEL%] Device%s+([0-9A-Fa-f:]+)")
		if del_mac then
			del_mac = del_mac:upper()
			if not state.connected[del_mac] then
				state.available[del_mac] = nil
				render()
			end
		end
	end

	local function scan_exit()
		if gen ~= state.data_gen then
			return
		end
		state.scanning = false
		state.scan_busy = false
		run({ "bluetoothctl", "devices" }, function(out)
			if gen ~= state.data_gen then
				return
			end
			for _, d in ipairs(parse_device_lines(out)) do
				if not state.baseline[d.mac] and not state.available[d.mac] then
					update_scan_device(d.mac, d.name, nil)
				end
			end
			load_summary(gen, function()
				if gen ~= state.data_gen then
					return
				end
				state.loading = false
				state.scanning = false
				render()
			end)
		end)
	end

	-- shortcut: interactive bluetoothctl stream; validated against BlueZ 5.88; fallback below merges new devices
	local shell_cmd = "{ printf 'scan on\\n'; sleep 10; printf 'scan off\\nquit\\n'; } | stdbuf -oL -eL bluetoothctl"
	local result = awful.spawn.with_line_callback({ "sh", "-c", shell_cmd }, {
		stdout = handle_line,
		stderr = function(raw)
			if gen ~= state.data_gen then
				return
			end
			local l = clean_line(raw)
			if l ~= "" and not l:match("Agent registered") and not l:match("^%[bluetoothctl%]") then
				state.scan_error = l
			end
		end,
		exit = function()
			scan_exit()
		end,
	})
	if type(result) ~= "number" then
		if gen == state.data_gen then
			state.scanning = false
			state.scan_busy = false
			state.message = { text = clean_output("", tostring(result), "Could not start Bluetooth scan"), color = C.red }
			render()
		end
	end
end

refresh_all = function(do_scan)
	if do_scan and state.scan_busy then
		return
	end
	local gen = state.data_gen + 1
	state.data_gen = gen
	state.message = nil
	state.loading = true
	state.scanning = false
	state.scan_busy = false
	render()
	load_summary(gen, function()
		if gen ~= state.data_gen then
			return
		end
		state.loading = false
		if do_scan and state.adapter and state.adapter.powered then
			start_scan(gen)
		else
			state.scanning = false
			render()
		end
	end)
end

toggle_power = function()
	local target = not (state.adapter and state.adapter.powered)
	run({ "bluetoothctl", "power", target and "on" or "off" }, function(out, err)
		run({ "bluetoothctl", "show" }, function(show_out)
			local text = strip_ansi(show_out or "")
			local powered = text:match("Powered:%s*yes") ~= nil
			local ctrl = text:match("Controller%s+([0-9A-Fa-f:]+)")
			if ctrl then
				state.adapter = state.adapter or { mac = ctrl:upper() }
				state.adapter.powered = powered
			else
				state.adapter = nil
			end
			if powered ~= target then
				state.message = { text = clean_output(out, err, "Could not toggle Bluetooth"), color = C.red }
				render()
				return
			end
			if not powered then
				state.available = {}
				state.connected = {}
				state.scanning = false
				state.scan_busy = false
			end
			notify_change()
			refresh_all(powered)
		end)
	end)
end

connect_device = function(mac, name)
	name = name or display_name_for(mac)
	local agen = start_connecting("Connecting to " .. name)
	run({ "bluetoothctl", "connect", mac }, function(out, err)
		run({ "bluetoothctl", "info", mac }, function(info_out)
			if agen ~= state.action_gen then
				return
			end
			local props = parse_info(info_out)
			if props.Connected == "yes" then
				state.connected[mac] = name
				if props.Paired == "yes" then
					state.paired[mac] = name
				end
				local e = state.available[mac] or { mac = mac }
				e.mac = mac
				e.name = e.name or name
				e.connected = true
				e.paired = props.Paired == "yes" or state.paired[mac] ~= nil
				state.available[mac] = e
				notify_change()
				set_result(true, "Connected to " .. name .. "!")
				refresh_all(false)
			else
				local detail = clean_output(out, err, "Could not connect to " .. name)
				set_result(false, "Connection failed", detail, {
					can_repair = looks_like_key_issue(detail),
					can_blueman = true,
					mac = mac,
					name = name,
				})
			end
		end)
	end)
end

pair_device = function(mac, name)
	name = name or display_name_for(mac)
	local agen = start_connecting("Pairing with " .. name)
	run({ "bluetoothctl", "pair", mac }, function(pair_out, pair_err)
		run({ "bluetoothctl", "info", mac }, function(info_out)
			if agen ~= state.action_gen then
				return
			end
			local props = parse_info(info_out)
			if props.Paired ~= "yes" then
				local detail = clean_output(pair_out, pair_err, "Could not pair with " .. name)
				set_result(false, "Pairing failed", detail, {
					can_repair = looks_like_key_issue(detail),
					can_blueman = true,
					mac = mac,
					name = name,
				})
				return
			end
			run({ "bluetoothctl", "trust", mac }, function()
				if agen ~= state.action_gen then
					return
				end
				run({ "bluetoothctl", "connect", mac }, function(conn_out, conn_err)
					run({ "bluetoothctl", "info", mac }, function(info2)
						if agen ~= state.action_gen then
							return
						end
						local p2 = parse_info(info2)
						if p2.Connected == "yes" then
							state.paired[mac] = name
							state.connected[mac] = name
							local e = state.available[mac] or { mac = mac }
							e.mac = mac
							e.name = name
							e.paired = true
							e.connected = true
							state.available[mac] = e
							notify_change()
							set_result(true, "Connected to " .. name .. "!")
							refresh_all(false)
						else
							local detail = clean_output(conn_out, conn_err, "Paired but could not connect to " .. name)
							set_result(false, "Connection failed", detail, {
								can_repair = true,
								can_blueman = true,
								mac = mac,
								name = name,
							})
						end
					end)
				end)
			end)
		end)
	end)
end

local function do_disconnect(mac, name)
	name = name or display_name_for(mac)
	local agen = start_connecting("Disconnecting from " .. name)
	run({ "bluetoothctl", "disconnect", mac }, function(out, err)
		run({ "bluetoothctl", "info", mac }, function(info_out)
			if agen ~= state.action_gen then
				return
			end
			local props = parse_info(info_out)
			if props.Connected ~= "yes" then
				state.connected[mac] = nil
				local e = state.available[mac]
				if e then
					e.connected = false
				end
				notify_change()
				set_result(true, "Disconnected from " .. name .. ".")
				refresh_all(false)
			else
				local detail = clean_output(out, err, "Could not disconnect from " .. name)
				set_result(false, "Disconnect failed", detail, {
					can_repair = false,
					can_blueman = false,
					mac = mac,
					name = name,
				})
			end
		end)
	end)
end

local function do_forget(mac, name)
	name = name or display_name_for(mac)
	local agen = start_connecting("Forgetting " .. name)
	run({ "bluetoothctl", "remove", mac }, function(out, err)
		run({ "bluetoothctl", "devices" }, function(list_out)
			if agen ~= state.action_gen then
				return
			end
			local exists = false
			for _, d in ipairs(parse_device_lines(list_out)) do
				if d.mac == mac then
					exists = true
					break
				end
			end
			if not exists then
				state.paired[mac] = nil
				state.connected[mac] = nil
				state.available[mac] = nil
				state.paired_list = {}
				for m, n in pairs(state.paired) do
					state.paired_list[#state.paired_list + 1] = { mac = m, name = n }
				end
				table.sort(state.paired_list, function(a, b)
					return (a.name or a.mac):lower() < (b.name or b.mac):lower()
				end)
				notify_change()
				set_result(true, "Forgot " .. name .. ".")
				refresh_all(false)
			else
				local detail = clean_output(out, err, "Could not forget " .. name)
				set_result(false, "Forget failed", detail, {
					can_repair = false,
					can_blueman = false,
					mac = mac,
					name = name,
				})
			end
		end)
	end)
end

do_repair = function(mac, name)
	name = name or display_name_for(mac)
	local f = io.open(SCRIPT_PATH, "r")
	if not f then
		set_result(false, "Repair failed", "Repair script not found: " .. SCRIPT_PATH, {
			can_repair = false,
			can_blueman = true,
			mac = mac,
			name = name,
		})
		return
	end
	f:close()
	local agen = start_connecting("Repairing " .. name)
	awful.spawn.easy_async({ SCRIPT_PATH, mac, name }, function(stdout, stderr, reason, code)
		local ok = reason == "exit" and code == 0
		if ok then
			notify_change()
			if agen ~= state.action_gen then
				return
			end
			local msg = "Connected to " .. name .. "!"
			for line in strip_ansi(stdout or ""):gmatch("[^\n]+") do
				local l = clean_line(line)
				if l:match("^OK:") then
					msg = l:gsub("^OK:%s*", "")
				end
			end
			set_result(true, msg)
			refresh_all(false)
		else
			if agen ~= state.action_gen then
				return
			end
			local detail = clean_output(stdout, stderr, "Repair failed for " .. name)
			set_result(false, "Repair failed", detail, {
				can_repair = true,
				can_blueman = true,
				mac = mac,
				name = name,
			})
		end
	end)
end

open_confirm = function(kind, mac, name)
	state.confirm = {
		kind = kind,
		mac = mac,
		name = name or display_name_for(mac),
		return_view = state.view,
		return_result = state.result,
	}
	state.view = "confirm"
	render()
end

cancel_confirm = function()
	local c = state.confirm
	state.confirm = nil
	if c and c.return_view then
		state.view = c.return_view
		if c.return_view == "result" then
			state.result = c.return_result
		end
	else
		state.view = "list"
	end
	render()
end

do_confirm = function()
	local c = state.confirm
	if not c then
		back()
		return
	end
	local kind, mac, name = c.kind, c.mac, c.name
	state.confirm = nil
	if kind == "disconnect" then
		do_disconnect(mac, name)
	elseif kind == "forget" then
		do_forget(mac, name)
	elseif kind == "repair" then
		do_repair(mac, name)
	end
end

open_device_details = function(mac, name, from_view)
	mac = mac:upper()
	name = name or display_name_for(mac)
	state.details_from = from_view or "list"
	state.view = "details"
	state.device_details = { loading = true, mac = mac, name = name }
	state.detail_offset = 0
	render()
	run({ "bluetoothctl", "info", mac }, function(out, err, code)
		if not visible or state.view ~= "details" then
			return
		end
		local d = state.device_details
		if not d or d.mac ~= mac then
			return
		end
		if code ~= 0 or strip_ansi(out or "") == "" then
			d.loading = false
			d.error = clean_output(out, err, "Could not read device details")
			render()
			return
		end
		local props, uuids = parse_info(out)
		local paired = props.Paired == "yes"
		local connected = props.Connected == "yes"
		local alias = props.Name or props.Alias or name
		local rssi_num = parse_rssi(props.RSSI)
		local rows = {
			{ "Name", props.Name or props.Alias or alias or "—" },
			{ "Address", props.Address or mac },
			{ "Type", props.Icon or props.Class or "—" },
			{ "Paired", props.Paired or "—" },
			{ "Trusted", props.Trusted or "—" },
			{ "Bonded", props.Bonded or "—" },
			{ "Connected", props.Connected or "—" },
			{ "RSSI", rssi_num and (tostring(rssi_num) .. " dBm") or "—" },
		}
		local bat = format_battery(props["Battery Percentage"])
		if bat then
			rows[#rows + 1] = { "Battery", bat }
		end
		if props.TxPower then
			rows[#rows + 1] = { "TxPower", props.TxPower }
		end
		if #uuids > 0 then
			rows[#rows + 1] = { "UUIDs", tostring(#uuids) }
		end
		d.loading = false
		d.error = nil
		d.rows = rows
		d.paired = paired
		d.connected = connected
		d.name = alias
		if paired then
			state.paired[mac] = state.paired[mac] or alias
			if not state.paired_list or #state.paired_list == 0 or not state.paired_list[1] then
				-- paired list will be refreshed on next summary load
			end
		end
		if connected then
			state.connected[mac] = name
		end
		render()
	end)
end

open_paired = function()
	state.view = "paired"
	state.selected_paired = 1
	state.paired_offset = 0
	state.filter_active = false
	state.help_full = false
	render()
end

open_info = function()
	local mac, name
	for m, n in pairs(state.connected) do
		mac, name = m, n
		break
	end
	if not mac then
		set_message("Not connected to a Bluetooth device", C.subtext)
		return
	end
	open_device_details(mac, name, "list")
end

activate_selected = function()
	local rows = build_rows()
	local row = rows[state.selected]
	if not row then
		return
	end
	if row.connected then
		open_confirm("disconnect", row.mac, row.name)
	elseif row.paired then
		connect_device(row.mac, row.name)
	else
		pair_device(row.mac, row.name)
	end
end

back = function()
	if state.view == "list" then
		if state.filter_active then
			state.filter_active = false
			render()
		else
			close_panel()
		end
	elseif state.view == "paired" then
		state.view = "list"
		render()
	elseif state.view == "details" then
		state.view = state.details_from or "list"
		state.device_details = nil
		state.detail_offset = 0
		render()
	elseif state.view == "result" then
		state.view = "list"
		state.result = nil
		render()
	elseif state.view == "confirm" then
		cancel_confirm()
	elseif state.view == "connecting" then
		close_panel()
	end
end

move_selection = function(delta)
	if state.view == "list" then
		local rows = build_rows()
		if #rows == 0 then
			return
		end
		state.selected = math.max(1, math.min(#rows, state.selected + delta))
		state.list_offset = ensure_offset(state.selected, #rows, state.list_offset, max_list_rows())
		render()
	elseif state.view == "paired" then
		local list = state.paired_list
		if #list == 0 then
			return
		end
		state.selected_paired = math.max(1, math.min(#list, state.selected_paired + delta))
		state.paired_offset = ensure_offset(state.selected_paired, #list, state.paired_offset, max_list_rows())
		render()
	elseif state.view == "details" then
		scroll_by(delta)
	end
end

scroll_by = function(delta)
	if not visible then
		return
	end
	if state.view == "list" then
		local rows = build_rows()
		local max_rows = max_list_rows()
		local max_offset = math.max(0, #rows - max_rows)
		state.list_offset = math.max(0, math.min(max_offset, state.list_offset + delta))
		render()
	elseif state.view == "paired" then
		local list = state.paired_list
		local max_rows = max_list_rows()
		local max_offset = math.max(0, #list - max_rows)
		state.paired_offset = math.max(0, math.min(max_offset, state.paired_offset + delta))
		render()
	elseif state.view == "details" then
		local data = state.device_details
		local count = (data and data.rows and #data.rows) or 0
		local max_rows = max_detail_rows()
		local max_offset = math.max(0, count - max_rows)
		state.detail_offset = math.max(0, math.min(max_offset, state.detail_offset + delta))
		render()
	end
end

local function handle_enter()
	if state.view == "list" then
		if state.filter_active then
			state.filter_active = false
			render()
		else
			activate_selected()
		end
	elseif state.view == "paired" then
		local p = state.paired_list[state.selected_paired]
		if p then
			open_device_details(p.mac, state.paired[p.mac] or p.name or p.mac, "paired")
		end
	elseif state.view == "result" then
		back()
	elseif state.view == "confirm" then
		do_confirm()
	end
end

handle_key = function(modifiers, key)
	local view = state.view
	local ctrl = modifiers.Control
	local alt = modifiers.Mod1 or modifiers.Mod4

	if view == "list" and state.filter_active then
		if key == "Return" or key == "KP_Enter" then
			state.filter_active = false
			render()
		elseif key == "Escape" then
			state.filter = ""
			state.filter_active = false
			state.selected = 1
			state.list_offset = 0
			render()
		elseif key == "BackSpace" then
			state.filter = drop_last_char(state.filter)
			state.selected = 1
			state.list_offset = 0
			render()
		elseif not ctrl and not alt then
			local ch = key_char(modifiers, key)
			if ch and #state.filter < 64 then
				state.filter = state.filter .. ch
				state.selected = 1
				state.list_offset = 0
				render()
			end
		end
		return
	end

	if key == "Escape" or key == "h" then
		back()
		return
	end
	if key == "q" then
		if view == "list" then
			close_panel()
		end
		return
	end
	if key == "question" or key == "?" then
		state.help_full = not state.help_full
		render()
		return
	end
	if key == "Return" or key == "KP_Enter" or key == "l" then
		handle_enter()
		return
	end
	if key == "Up" or key == "k" then
		if view == "list" or view == "paired" then
			move_selection(-1)
		elseif view == "details" then
			scroll_by(-1)
		end
		return
	end
	if key == "Down" or key == "j" then
		if view == "list" or view == "paired" then
			move_selection(1)
		elseif view == "details" then
			scroll_by(1)
		end
		return
	end

	if view == "list" then
		if key == "r" then
			refresh_all(true)
		elseif key == "t" then
			toggle_power()
		elseif key == "slash" or key == "/" then
			state.filter_active = true
			state.help_full = false
			render()
		elseif key == "d" then
			local mac, name
			for m, n in pairs(state.connected) do
				mac, name = m, n
				break
			end
			if mac then
				open_confirm("disconnect", mac, name)
			else
				set_message("Not connected to a Bluetooth device", C.subtext)
			end
		elseif key == "i" then
			open_info()
		elseif key == "p" then
			open_paired()
		elseif key == "x" then
			local rows = build_rows()
			local row = rows[state.selected]
			if row then
				open_confirm("repair", row.mac, row.name)
			end
		end
	elseif view == "paired" then
		if key == "r" then
			refresh_all(false)
		end
	elseif view == "details" then
		if key == "x" then
			local d = state.device_details
			if d and d.mac then
				open_confirm("repair", d.mac, d.name or d.mac)
			end
		end
	elseif view == "result" then
		if key == "x" and state.result and state.result.can_repair and state.result.mac then
			open_confirm("repair", state.result.mac, state.result.name or state.result.mac)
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
		y = -1000,
		width = 640,
		height = 600,
	})
end

local function position_panel()
	local scr = awful.screen.focused()
	if not scr then
		return nil
	end
	local wa = scr.workarea
	local width = math.floor(wa.width * 0.5)
	if width < 540 then
		width = math.min(wa.width - 24, 540)
	end
	if width > 820 then
		width = 820
	end
	if width < 320 then
		width = math.max(280, wa.width - 16)
	end
	local height = math.min(600, wa.height - 48)
	if height < 320 then
		height = math.max(240, wa.height - 24)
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

local function show_panel()
	ensure_panel()
	local scr, wa = position_panel()
	if not scr then
		return
	end
	state.view = "list"
	state.message = nil
	state.filter = ""
	state.filter_active = false
	state.selected = 1
	state.list_offset = 0
	state.selected_paired = 1
	state.paired_offset = 0
	state.detail_offset = 0
	state.help_full = false
	state.confirm = nil
	state.result = nil
	state.device_details = nil
	state.connecting_text = nil
	state.busy_dots = 0
	state.adapter = nil
	state.available = {}
	state.connected = {}
	state.paired = {}
	state.paired_list = {}
	state.baseline = {}
	state.scanning = false
	state.scan_busy = false
	state.loading = false
	state.action_gen = state.action_gen + 1
	visible = true
	panel.y = wa.y - panel.height
	popup.show(panel, close_panel)
	start_keygrabber()
	render()
	refresh_all(true)
	animation.slide_y(panel, 30)
end

close_panel = function()
	state.data_gen = state.data_gen + 1
	state.action_gen = state.action_gen + 1
	state.scanning = false
	state.scan_busy = false
	stop_keygrabber()
	stop_busy()
	popup.hide()
	if panel and visible then
		visible = false
		local wa = panel.screen and panel.screen.workarea or { y = 0 }
		animation.slide_y(panel, (wa.y or 0) - panel.height, function()
			if not visible then
				panel.visible = false
			end
		end)
	end
end

function M.toggle()
	if visible then
		close_panel()
	else
		show_panel()
	end
end

function M.hide()
	close_panel()
end

function M.set_on_change(fn)
	on_change_cb = fn
end

return M
