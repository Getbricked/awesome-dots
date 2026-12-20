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
	sky = palette.sky.hex,
	green = palette.green.hex,
	red = palette.red.hex,
	yellow = palette.yellow.hex,
}

local wifi_icons = { "\u{F091F}", "\u{F0922}", "\u{F0925}", "\u{F0928}" }
local disconnected_icon = "\u{F092E}"

local panel, visible = nil, false
local keygrabber, busy_timer
local spinner_label, modal_busy_label
local on_change_cb

local state = {
	view = "list",
	radio = true,
	scanning = false,
	loading = false,
	busy_dots = 0,
	networks = {},
	profiles = {},
	active = nil,
	iface = nil,
	selected = 1,
	list_offset = 0,
	selected_profile = 1,
	profile_offset = 0,
	detail_offset = 0,
	filter = "",
	filter_active = false,
	unnamed = false,
	password = "",
	password_ssid = nil,
	password_profile = nil,
	password_reason = nil,
	password_error = nil,
	password_visible = false,
	result = nil,
	confirm_profile = nil,
	confirm_label = nil,
	info = nil,
	profile_details = nil,
	connecting_text = nil,
	message = nil,
	help_full = false,
	data_gen = 0,
	action_gen = 0,
}

local refresh_all, toggle_radio, open_profiles, open_info, request_disconnect
local activate_selected, back, close_panel, render, submit_password, do_disconnect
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
	local w = card(margin(plain(text, fg, font or FONT_SMALL), 6, 6, 2, 2), bg or (fg .. "26"), 6, 0)
	return w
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

local function char_len(s)
	if utf8 and utf8.len then
		return utf8.len(s) or #s
	end
	return #s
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

local function split_terse(line)
	local fields, cur = {}, {}
	local i, n = 1, #line
	while i <= n do
		local ch = line:sub(i, i)
		if ch == "\\" then
			local nxt = line:sub(i + 1, i + 1)
			if nxt == ":" or nxt == "\\" then
				cur[#cur + 1] = nxt
				i = i + 2
			else
				cur[#cur + 1] = ch
				i = i + 1
			end
		elseif ch == ":" then
			fields[#fields + 1] = table.concat(cur)
			cur = {}
			i = i + 1
		else
			cur[#cur + 1] = ch
			i = i + 1
		end
	end
	fields[#fields + 1] = table.concat(cur)
	return fields
end

local function strip_newline(s)
	s = s or ""
	if s:sub(-1) == "\n" then
		s = s:sub(1, -2)
	end
	if s:sub(-1) == "\r" then
		s = s:sub(1, -2)
	end
	return s
end

local function clean_error(stderr, fallback)
	local s = (stderr or ""):gsub("\r", "")
	s = s:gsub("%s+$", "")
	s = s:gsub("%s+", " ")
	s = s:gsub("^Error: ", "")
	if s == "" then
		return fallback or "NetworkManager command failed"
	end
	if #s > 180 then
		s = s:sub(1, 177) .. "..."
	end
	return s
end

local function looks_like_secrets(text)
	local t = (text or ""):lower()
	return t:find("secret", 1, true) ~= nil
		or t:find("password", 1, true) ~= nil
		or t:find("psk", 1, true) ~= nil
		or t:find("802-1x", 1, true) ~= nil
		or t:find("authentication", 1, true) ~= nil
end

local function sh_quote(s)
	local q = tostring(s):gsub("'", "'\\''")
	return "'" .. q .. "'"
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

local function write_secret_file(content, cb)
	local path = "/dev/shm/awesome-wifi-" .. tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999)) .. ".secret"
	run({ "install", "-m", "600", "/dev/null", path }, function(_, err, code)
		if code ~= 0 then
			cb(nil, clean_error(err, "Could not prepare secret input"))
			return
		end
		local f = io.open(path, "w")
		if not f then
			cb(nil, "Could not write secret input")
			return
		end
		f:write(content)
		f:close()
		-- shortcut: file mode set once by install; io.open("w") preserves it
		cb(path)
	end)
end

local function parse_wifi_list(out)
	local list = {}
	for line in (out or ""):gmatch("[^\n]+") do
		local ln = line:gsub("\r$", "")
		local f = split_terse(ln)
		local ssid = f[2] or ""
		local security = f[4] or ""
		if security == "--" then
			security = ""
		end
		local hidden = (ssid == "" or ssid == "--")
		list[#list + 1] = {
			in_use = f[1] == "*",
			ssid = ssid,
			signal = tonumber(f[3]) or 0,
			security = security,
			bssid = f[5] or "",
			hidden = hidden,
		}
	end
	return list
end

local function parse_profiles_list(out)
	local profiles = {}
	for line in (out or ""):gmatch("[^\n]+") do
		local ln = line:gsub("\r$", "")
		local f = split_terse(ln)
		if f[3] == "802-11-wireless" then
			profiles[#profiles + 1] = {
				name = f[1] or "",
				uuid = f[2] or "",
				active = f[4] == "yes",
			}
		end
	end
	return profiles
end

local function recompute_active()
	state.active = nil
	for _, p in ipairs(state.profiles) do
		if p.active then
			state.active = p
			break
		end
	end
end

local function sorted_profiles()
	local profs = {}
	for _, p in ipairs(state.profiles) do
		profs[#profs + 1] = p
	end
	table.sort(profs, function(a, b)
		local an = (a.ssid or a.name or ""):lower()
		local bn = (b.ssid or b.name or ""):lower()
		if an ~= bn then
			return an < bn
		end
		return (a.uuid or "") < (b.uuid or "")
	end)
	return profs
end

local function build_rows()
	local known_by_ssid = {}
	for _, p in ipairs(state.profiles) do
		local ssid = p.ssid
		if ssid and ssid ~= "" and ssid ~= "--" then
			local existing = known_by_ssid[ssid]
			if not existing or p.active then
				known_by_ssid[ssid] = p
			end
		end
	end

	local map, order = {}, {}
	local function add(entry, key)
		local ex = map[key]
		if not ex then
			map[key] = entry
			order[#order + 1] = key
			return
		end
		if entry.active then
			ex.active = true
		end
		if entry.known then
			ex.known = true
			ex.profile = ex.profile or entry.profile
		end
		if entry.profile and entry.active then
			ex.profile = entry.profile
		end
		if entry.out_of_range then
			ex.out_of_range = true
		end
		if entry.signal and (not ex.signal or entry.signal > ex.signal) then
			ex.signal = entry.signal
			ex.bssid = entry.bssid
		end
	end

	for _, n in ipairs(state.networks) do
		if not n.hidden or state.unnamed then
			local profile = (not n.hidden) and known_by_ssid[n.ssid] or nil
			local key = n.hidden and ("hidden:" .. (n.bssid or "")) or n.ssid
			local entry = {
				ssid = n.ssid,
				hidden = n.hidden,
				bssid = n.bssid,
				signal = n.signal,
				security = n.security,
				active = n.in_use or (profile ~= nil and profile.active) or false,
				known = profile ~= nil,
				profile = profile,
				label = n.hidden and "<Hidden Network>" or n.ssid,
			}
			add(entry, key)
		end
	end

	local rows = {}
	for _, key in ipairs(order) do
		rows[#rows + 1] = map[key]
	end

	table.sort(rows, function(a, b)
		local ak = a.active and 0 or (a.known and 1 or 2)
		local bk = b.active and 0 or (b.known and 1 or 2)
		if ak ~= bk then
			return ak < bk
		end
		local as = a.signal or -1
		local bs = b.signal or -1
		if as ~= bs then
			return as > bs
		end
		local al = (a.label or ""):lower()
		local bl = (b.label or ""):lower()
		if al ~= bl then
			return al < bl
		end
		return (a.bssid or "") < (b.bssid or "")
	end)

	local known_count = 0
	for _, r in ipairs(rows) do
		if r.known then
			known_count = known_count + 1
		end
	end
	local total = #rows

	local needle = state.filter:lower()
	local filtered = {}
	if needle == "" then
		for _, r in ipairs(rows) do
			filtered[#filtered + 1] = r
		end
	else
		for _, r in ipairs(rows) do
			if (r.label or ""):lower():find(needle, 1, true) then
				filtered[#filtered + 1] = r
			end
		end
	end

	return filtered, {
		total = total,
		known = known_count,
		available = total,
	}
end

local function parse_device_details(out)
	local vals = {}
	for line in (out or ""):gmatch("[^\n]+") do
		local ln = line:gsub("\r$", "")
		local f = split_terse(ln)
		local key, val = f[1], f[2] or ""
		if key and val ~= "" and val ~= "--" then
			local base = key:gsub("%[%d+%]$", "")
			vals[base] = vals[base] or {}
			vals[base][#vals[base] + 1] = val
		end
	end
	local function joinv(key, sep)
		if vals[key] then
			return table.concat(vals[key], sep or ", ")
		end
		return "—"
	end
	local raw_state = joinv("GENERAL.STATE")
	local pretty_state = raw_state:match("%((.-)%)") or raw_state
	local dns = "—"
	if vals["IP4.DNS"] then
		local cleaned = {}
		for _, v in ipairs(vals["IP4.DNS"]) do
			cleaned[#cleaned + 1] = v:gsub("#.*$", "")
		end
		dns = table.concat(cleaned, ", ")
	end
	local rows = {
		{ "Device", joinv("GENERAL.DEVICE") },
		{ "State", pretty_state },
		{ "Connection", joinv("GENERAL.CONNECTION") },
		{ "MAC", joinv("GENERAL.HWADDR") },
		{ "IPv4", joinv("IP4.ADDRESS") },
		{ "Gateway v4", joinv("IP4.GATEWAY") },
		{ "DNS", dns },
	}
	if vals["IP6.ADDRESS"] then
		rows[#rows + 1] = { "IPv6", joinv("IP6.ADDRESS") }
	end
	if vals["IP6.GATEWAY"] then
		rows[#rows + 1] = { "Gateway v6", joinv("IP6.GATEWAY") }
	end
	return { loading = false, rows = rows }
end

local function set_result(ok, text, detail)
	state.result = { ok = ok, text = text, detail = detail }
	state.view = "result"
	render()
end

local function set_message(text, color)
	state.message = { text = text, color = color or C.subtext }
	render()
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
		spinner_label.markup = "<span foreground='" .. C.sky .. "'>Scanning" .. dots .. "</span>"
	end
	if modal_busy_label then
		modal_busy_label.markup = "<span foreground='" .. C.sky .. "'>" .. esc(state.connecting_text or "Working") .. dots .. "</span>"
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
	local icon = glyph(wifi_icons[4], C.sky, 16)
	local title = plain("Network Manager", C.text, FONT_TITLE)
	local left_items = { icon, title }
	if state.scanning then
		spinner_label = textbox(
			"<span foreground='" .. C.sky .. "'>Scanning" .. string.rep(".", state.busy_dots or 0) .. "</span>",
			FONT_SUB
		)
		left_items[#left_items + 1] = spinner_label
	end
	local left = hbox(left_items, 8)

	local toggle_fg = state.radio and C.green or C.red
	local toggle_btn = pill_button(state.radio and "Wi-Fi On" or "Wi-Fi Off", {
		fg = toggle_fg,
		bg = toggle_fg .. "26",
		hover = toggle_fg .. "40",
		font = FONT_SUB,
		padx = 8,
		pady = 4,
	}, function()
		toggle_radio()
	end)
	local refresh_btn = header_button("Refresh", C.sky, function()
		refresh_all(true)
	end)
	local profiles_label = (state.view == "profiles" or state.view == "profile_details") and "Back" or "Profiles"
	local profiles_btn = header_button(profiles_label, C.text, function()
		if state.view == "profiles" or state.view == "profile_details" then
			back()
		else
			open_profiles()
		end
	end)
	local close_btn = header_button("Close", C.subtext, function()
		close_panel()
	end)
	local right = hbox({ toggle_btn, refresh_btn, profiles_btn, close_btn }, 6)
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
	local title = plain("Wi-Fi Networks", C.text, FONT_TITLE)
	local count_text = string.format("%d Available · %d Saved", meta.available, meta.known)
	if state.active then
		count_text = count_text .. " · Connected"
	elseif not state.radio then
		count_text = count_text .. " · Wi-Fi off"
	end
	local subtitle = plain(count_text, C.subtext, FONT_SUB, { ellipsize = "end" })
	local left = vbox({ title, subtitle }, 2)
	local right_items = {}
	if state.filter ~= "" then
		right_items[#right_items + 1] = badge(string.format("%d/%d shown", #rows, meta.total), C.sky, C.sky .. "26")
	end
	if state.unnamed then
		right_items[#right_items + 1] = badge("Hidden shown", C.yellow, C.yellow .. "26")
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
	local prefix = margin(plain("Filter", active and C.sky or C.subtext, FONT_SUB), 0, 8, 0, 0)
	local display = has and state.filter or "networks..."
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

local function render_network_row(entry, idx, selected)
	local signal = entry.signal
	local sig_color, sig_idx
	if not signal then
		sig_color = C.overlay
		sig_idx = 1
	else
		if signal > 70 then
			sig_color = C.green
		elseif signal > 40 then
			sig_color = C.yellow
		else
			sig_color = C.red
		end
		if signal >= 75 then
			sig_idx = 4
		elseif signal >= 50 then
			sig_idx = 3
		elseif signal >= 25 then
			sig_idx = 2
		else
			sig_idx = 1
		end
	end

	local left = glyph(wifi_icons[sig_idx], sig_color, 14)
	local mid = plain(entry.label, selected and C.sky or C.text, FONT, { ellipsize = "end" })
	local chips = {}
	if entry.active then
		chips[#chips + 1] = badge("Active", C.green, C.green .. "26")
	end
	if entry.known and not entry.active then
		chips[#chips + 1] = badge("Saved", C.sky, C.sky .. "26")
	end
	local right = #chips > 0 and hbox(chips, 4) or wibox.widget.textbox()
	local line1 = wibox.widget({
		left,
		mid,
		right,
		layout = wibox.layout.align.horizontal,
	})

	local sig_text = signal and ("Signal " .. tostring(signal) .. "%") or "Out of range"
	local sec_text
	if entry.out_of_range then
		sec_text = "Saved network"
	else
		sec_text = (entry.security and entry.security ~= "") and entry.security or "Open"
	end
	local line2 = hbox({
		plain(sig_text, sig_color, FONT_SMALL),
		plain("·", C.overlay, FONT_SMALL),
		plain(sec_text, C.subtext, FONT_SMALL),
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
		local fg = action.fg or C.sky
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
	if not state.radio then
		children[#children + 1] = empty_card("Wi-Fi is off", "Enable Wi-Fi to scan for networks.", {
			label = "Turn Wi-Fi On",
			fg = C.green,
			onclick = function()
				toggle_radio()
			end,
		})
	elseif #rows == 0 then
		if state.scanning or state.loading then
			children[#children + 1] = empty_card("Scanning for networks...", "Networks will appear here.", nil)
		elseif state.filter ~= "" then
			children[#children + 1] = empty_card("No networks match filter", "Try a different name or clear the filter.", {
				label = "Clear filter",
				fg = C.sky,
				onclick = function()
					state.filter = ""
					state.filter_active = false
					state.selected = 1
					state.list_offset = 0
					render()
				end,
			})
		else
			children[#children + 1] = empty_card("No Wi-Fi networks found", "Try refreshing the scan.", {
				label = "Refresh",
				fg = C.sky,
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
			children[#children + 1] = render_network_row(rows[i], i, i == state.selected)
		end
	end
	if state.message then
		children[#children + 1] = render_message_banner(state.message)
	end
	return vbox(children, 8)
end

local function render_profiles_body()
	local profs = sorted_profiles()
	local children = {}
	if #profs == 0 then
		children[#children + 1] = empty_card("No saved Wi-Fi profiles", "Connect to a network to create one.", nil)
		return vbox(children, 8)
	end
	local max_rows = max_list_rows()
	if state.selected_profile < 1 then
		state.selected_profile = 1
	end
	if state.selected_profile > #profs then
		state.selected_profile = #profs
	end
	local max_offset = math.max(0, #profs - max_rows)
	if state.profile_offset > max_offset then
		state.profile_offset = max_offset
	end
	if state.selected_profile < state.profile_offset + 1 then
		state.profile_offset = state.selected_profile - 1
	elseif state.selected_profile > state.profile_offset + max_rows then
		state.profile_offset = state.selected_profile - max_rows
	end
	if state.profile_offset < 0 then
		state.profile_offset = 0
	end
	local last = math.min(#profs, state.profile_offset + max_rows)
	for i = state.profile_offset + 1, last do
		local p = profs[i]
		local selected = i == state.selected_profile
		local left = glyph(wifi_icons[1], selected and C.sky or C.subtext, 14)
		local mid = plain(p.ssid or p.name or "—", selected and C.sky or C.text, FONT, { ellipsize = "end" })
		local right = p.active and badge("Active", C.green, C.green .. "26") or wibox.widget.textbox()
		local line1 = wibox.widget({
			left,
			mid,
			right,
			layout = wibox.layout.align.horizontal,
		})
		local line2 = hbox({
			plain("SSID: " .. (p.ssid or p.name or "—"), C.subtext, FONT_SMALL),
			plain("·", C.overlay, FONT_SMALL),
			plain((p.uuid or ""):sub(1, 8), C.overlay, FONT_SMALL),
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
		local profile = p
		row:connect_signal("button::press", function(_, _, _, button)
			if button == 1 then
				state.selected_profile = idx
				open_profile_details(profile)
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

local function render_password_modal()
	local ssid = state.password_ssid or ""
	local title_text, title_color
	if state.password_reason == "stored_failed" then
		title_text = "Stored creds for " .. ssid .. " failed. Enter password:"
		title_color = C.red
	else
		title_text = "Password for " .. ssid
		title_color = C.text
	end
	local content = {}
	content[#content + 1] = plain(title_text, title_color, FONT_TITLE, { wrap = "word_char" })
	if state.password_error then
		content[#content + 1] = card(
			margin(plain(state.password_error, C.red, FONT_SUB, { wrap = "word_char" }), 10, 10, 7, 7),
			C.red .. "26",
			8,
			0
		)
	end
	local display_markup
	if state.password == "" then
		display_markup = "<span foreground='" .. C.overlay .. "'>Network password</span>"
	elseif state.password_visible then
		display_markup = "<span foreground='" .. C.text .. "'>" .. esc(state.password) .. "</span>"
	else
		display_markup = "<span foreground='" .. C.text .. "'>" .. string.rep("•", char_len(state.password)) .. "</span>"
	end
	local field = textbox(display_markup, FONT, { ellipsize = "end" })
	local toggle_btn = pill_button(state.password_visible and "Hide" or "Show", {
		fg = C.subtext,
		bg = C.surface2 .. ALPHA,
		hover = C.sky .. "33",
		font = FONT_SMALL,
		padx = 8,
		pady = 3,
	}, function()
		state.password_visible = not state.password_visible
		render()
	end)
	local field_row = wibox.widget({
		wibox.widget.textbox(),
		field,
		toggle_btn,
		layout = wibox.layout.align.horizontal,
	})
	content[#content + 1] = card(margin(field_row, 10, 8, 8, 8), C.surface1 .. ALPHA, 8, 0)
	local buttons = hbox({
		pill_button("Cancel", {
			fg = C.subtext,
			bg = C.surface1 .. ALPHA,
			hover = C.surface2 .. ALPHA,
			font = FONT_SUB,
		}, function()
			back()
		end),
		pill_button("Connect", {
			fg = C.sky,
			bg = C.sky .. "26",
			hover = C.sky .. "40",
			font = FONT_SUB,
		}, function()
			submit_password()
		end),
	}, 8)
	content[#content + 1] = right_align(buttons)
	local cardw = card(margin(vbox(content, 12), 18, 18, 16, 16), C.surface0 .. ALPHA, 10, 0)
	return place(constrain_width(cardw, modal_width()), "center", "top")
end

local function render_connecting_modal()
	modal_busy_label = textbox(
		"<span foreground='" .. C.sky .. "'>"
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
	content[#content + 1] = plain(r.text or (r.ok and "Connected" or "Failed"), color, FONT_TITLE, { wrap = "word_char" })
	if r.detail and r.detail ~= "" then
		content[#content + 1] = plain(r.detail, C.subtext, FONT_SUB, { wrap = "word_char" })
	end
	content[#content + 1] = plain("Enter or Esc to return", C.overlay, FONT_SMALL)
	content[#content + 1] = right_align(hbox({
		pill_button("Continue", {
			fg = C.sky,
			bg = C.sky .. "26",
			hover = C.sky .. "40",
			font = FONT_SUB,
		}, function()
			back()
		end),
	}, 8))
	local cardw = card(margin(vbox(content, 10), 18, 18, 16, 16), C.surface0 .. ALPHA, 10, 0)
	return place(constrain_width(cardw, modal_width()), "center", "top")
end

local function render_confirm_modal()
	local label = state.confirm_label or "Wi-Fi"
	local content = {
		plain("Disconnect from " .. label .. "?", C.text, FONT_TITLE, { wrap = "word_char" }),
		plain("The Wi-Fi connection will be closed.", C.subtext, FONT_SUB, { wrap = "word_char" }),
		right_align(hbox({
			pill_button("Cancel", {
				fg = C.subtext,
				bg = C.surface1 .. ALPHA,
				hover = C.surface2 .. ALPHA,
				font = FONT_SUB,
			}, function()
				back()
			end),
			pill_button("Disconnect", {
				fg = C.red,
				bg = C.red .. "26",
				hover = C.red .. "40",
				font = FONT_SUB,
			}, function()
				do_disconnect()
			end),
		}, 8)),
	}
	local cardw = card(margin(vbox(content, 12), 18, 18, 16, 16), C.surface0 .. ALPHA, 10, 0)
	return place(constrain_width(cardw, modal_width()), "center", "top")
end

local function render_details_modal(title_text, data, loading_text)
	local content = { plain(title_text, C.text, FONT_TITLE, { wrap = "word_char" }) }
	if not data or data.loading then
		content[#content + 1] = plain(loading_text or "Loading...", C.subtext, FONT_SUB)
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
	content[#content + 1] = right_align(hbox({
		pill_button("Back", {
			fg = C.subtext,
			bg = C.surface1 .. ALPHA,
			hover = C.surface2 .. ALPHA,
			font = FONT_SUB,
		}, function()
			back()
		end),
	}, 8))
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
	if state.view == "password" then
		return render_password_modal()
	elseif state.view == "connecting" then
		return render_connecting_modal()
	elseif state.view == "result" then
		return render_result_modal()
	elseif state.view == "confirm_disconnect" then
		return render_confirm_modal()
	elseif state.view == "info" then
		return render_details_modal("Connection Details", state.info, "Loading connection details...")
	elseif state.view == "profile_details" then
		local title = (state.profile_details and state.profile_details.title) or "Profile Details"
		return render_details_modal("Profile Details: " .. title, state.profile_details, "Loading profile...")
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
		items[#items + 1] = plain("Type to filter networks...", C.overlay, FONT_SMALL)
	elseif state.view == "list" then
		items[#items + 1] = hint_chip("r", "Refresh", function()
			refresh_all(true)
		end)
		items[#items + 1] = hint_chip("t", "Toggle", function()
			toggle_radio()
		end)
		items[#items + 1] = hint_chip("/", "Filter", function()
			state.filter_active = true
			state.help_full = false
			render()
		end)
		items[#items + 1] = hint_chip("i", "Info", function()
			open_info()
		end)
		items[#items + 1] = hint_chip("p", "Profiles", function()
			open_profiles()
		end)
		items[#items + 1] = hint_chip("?", "Help", function()
			state.help_full = not state.help_full
			render()
		end)
		items[#items + 1] = hint_chip("Esc", "Close", function()
			close_panel()
		end)
	elseif state.view == "profiles" then
		items[#items + 1] = hint_chip("Enter", "Details", function()
			local profs = sorted_profiles()
			local p = profs[state.selected_profile]
			if p then
				open_profile_details(p)
			end
		end)
		items[#items + 1] = hint_chip("r", "Refresh", function()
			refresh_all(false)
		end)
		items[#items + 1] = hint_chip("Esc", "Back", function()
			state.view = "list"
			render()
		end)
	elseif state.view == "password" then
		items[#items + 1] = hint_chip("Enter", "Connect", function()
			submit_password()
		end)
		items[#items + 1] = hint_chip("Esc", "Cancel", function()
			back()
		end)
	elseif state.view == "result" then
		items[#items + 1] = hint_chip("Enter", "Continue", function()
			back()
		end)
		items[#items + 1] = hint_chip("Esc", "Back", function()
			back()
		end)
	elseif state.view == "confirm_disconnect" then
		items[#items + 1] = hint_chip("Enter", "Disconnect", function()
			do_disconnect()
		end)
		items[#items + 1] = hint_chip("Esc", "Cancel", function()
			back()
		end)
	elseif state.view == "info" or state.view == "profile_details" then
		items[#items + 1] = hint_chip("j/k", "Scroll", function()
			scroll_by(1)
		end)
		items[#items + 1] = hint_chip("Esc", "Back", function()
			back()
		end)
	elseif state.view == "connecting" then
		items[#items + 1] = hint_chip("Esc", "Close", function()
			close_panel()
		end)
	end

	local line1 = hbox(items, 6)
	if state.help_full then
		local extra = plain(
			"j/k or arrows: move  ·  Enter: select/connect  ·  d: disconnect  ·  u: hidden networks  ·  q: close",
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
	elseif state.view == "profiles" then
		top = vbox({
			header,
			plain(string.format("Known Wi-Fi Profiles (%d)", #state.profiles), C.text, FONT_TITLE),
		}, 8)
		local line = plain("Enter a saved profile to view its details", C.subtext, FONT_SUB)
		top:add(line)
		mid = render_profiles_body()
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

local function load_profile_ssids(profiles, gen, cb)
	local left = #profiles
	if left == 0 then
		cb()
		return
	end
	for _, p in ipairs(profiles) do
		run({ "nmcli", "-g", "802-11-wireless.ssid", "con", "show", p.uuid }, function(out, _, code)
			if gen ~= state.data_gen then
				return
			end
			if code == 0 then
				local ssid = strip_newline(out)
				if ssid == "" or ssid == "--" then
					ssid = nil
				end
				p.ssid = ssid
			end
			left = left - 1
			if left == 0 then
				cb()
			end
		end)
	end
end

local function load_device_iface(gen, cb)
	run({ "nmcli", "-t", "-f", "DEVICE,TYPE", "device" }, function(out, _, code)
		if gen ~= state.data_gen then
			return
		end
		if code == 0 then
			state.iface = nil
			for line in (out or ""):gmatch("[^\n]+") do
				local f = split_terse(line:gsub("\r$", ""))
				if f[2] == "wifi" then
					state.iface = f[1]
					break
				end
			end
		end
		cb()
	end)
end

refresh_all = function(do_scan)
	local gen = state.data_gen + 1
	state.data_gen = gen
	state.message = nil
	state.loading = true
	state.scanning = (do_scan and state.radio) and true or false
	if not state.radio then
		state.networks = {}
	end
	render()

	run({ "nmcli", "radio", "wifi" }, function(out, _, code)
		if gen ~= state.data_gen then
			return
		end
		if code == 0 then
			local lower = (out or ""):lower()
			state.radio = lower:find("enabled", 1, true) ~= nil and lower:find("disabled", 1, true) == nil
		end
		if not state.radio then
			state.scanning = false
			state.networks = {}
		end

		run({ "nmcli", "-t", "-f", "NAME,UUID,TYPE,ACTIVE", "con", "show" }, function(out2, err2, code2)
			if gen ~= state.data_gen then
				return
			end
			if code2 == 0 then
				state.profiles = parse_profiles_list(out2)
			else
				state.profiles = {}
				state.message = { text = clean_error(err2, "Could not read saved connections"), color = C.red }
			end
			load_profile_ssids(state.profiles, gen, function()
				if gen ~= state.data_gen then
					return
				end
				recompute_active()
				load_device_iface(gen, function()
					if gen ~= state.data_gen then
						return
					end
					local function finish()
						if gen ~= state.data_gen then
							return
						end
						state.loading = false
						state.scanning = false
						render()
					end
					if do_scan and state.radio then
						state.scanning = true
						run({
							"nmcli",
							"-t",
							"-f",
							"IN-USE,SSID,SIGNAL,SECURITY,BSSID",
							"dev",
							"wifi",
							"list",
							"--rescan",
							"yes",
						}, function(out3, err3, code3)
							if gen ~= state.data_gen then
								return
							end
							if code3 == 0 then
								state.networks = parse_wifi_list(out3)
								finish()
							else
								run({
									"nmcli",
									"-t",
									"-f",
									"IN-USE,SSID,SIGNAL,SECURITY,BSSID",
									"dev",
									"wifi",
									"list",
									"--rescan",
									"no",
								}, function(out4, err4, code4)
									if gen ~= state.data_gen then
										return
									end
									if code4 == 0 then
										state.networks = parse_wifi_list(out4)
									else
										state.message = {
											text = clean_error(err4 ~= "" and err4 or err3, "Wi-Fi scan failed"),
											color = C.red,
										}
									end
									finish()
								end)
							end
						end)
					else
						finish()
					end
				end)
			end)
		end)
	end)
end

local function open_password(ssid, opts)
	opts = opts or {}
	state.view = "password"
	state.password = ""
	state.password_ssid = ssid
	state.password_profile = opts.profile
	state.password_reason = opts.reason
	state.password_error = opts.error
	state.password_visible = false
	state.filter_active = false
	render()
end

local function connect_new(ssid, password, from_prompt)
	local label = ssid
	state.view = "connecting"
	state.connecting_text = "Connecting to " .. label
	state.action_gen = state.action_gen + 1
	local agen = state.action_gen
	render()

	local function done(_, err, code)
		if code == 0 then
			notify_change()
			if agen ~= state.action_gen then
				return
			end
			state.password = ""
			state.password_error = nil
			state.password_ssid = nil
			state.password_profile = nil
			state.password_reason = nil
			state.view = "result"
			state.result = { ok = true, text = "Connected to " .. label .. "!" }
			refresh_all(false)
		else
			if agen ~= state.action_gen then
				return
			end
			local msg = clean_error(err, "Could not connect to " .. label)
			if from_prompt then
				state.view = "password"
				state.password = ""
				state.password_error = msg
				state.password_ssid = ssid
				render()
			else
				set_result(false, "Connection failed", msg)
			end
		end
	end

	if password and password ~= "" then
		write_secret_file(password .. "\n", function(path, perr)
			if not path then
				done("", perr, 1)
				return
			end
			-- shortcut: nmcli --ask reads non-TTY stdin; validated on 1.58, switch to an agent if it regresses
			local cmd = "nmcli --ask -w 25 device wifi connect "
				.. sh_quote(ssid)
				.. " < "
				.. sh_quote(path)
			awful.spawn.easy_async_with_shell(cmd, function(stdout, stderr, reason, exitcode)
				os.remove(path)
				local code2 = exitcode
				if code2 == nil then
					code2 = (reason == "exit") and 0 or 1
				end
				done(stdout or "", stderr or "", code2)
			end)
		end)
	else
		run({ "nmcli", "-w", "25", "device", "wifi", "connect", ssid }, done)
	end
end

local function connect_via_profile(profile, password, from_prompt)
	local label = profile.ssid or profile.name or "network"
	state.view = "connecting"
	state.connecting_text = "Connecting to " .. label
	state.action_gen = state.action_gen + 1
	local agen = state.action_gen
	render()

	local function done(_, err, code)
		if code == 0 then
			notify_change()
			if agen ~= state.action_gen then
				return
			end
			state.password = ""
			state.password_error = nil
			state.password_ssid = nil
			state.password_profile = nil
			state.password_reason = nil
			state.view = "result"
			state.result = { ok = true, text = "Connected to " .. label .. "!" }
			refresh_all(false)
		else
			if agen ~= state.action_gen then
				return
			end
			local msg = clean_error(err, "Could not connect to " .. label)
			if (not password or password == "") and looks_like_secrets(err) then
				state.view = "password"
				state.password = ""
				state.password_ssid = profile.ssid or profile.name
				state.password_profile = profile
				state.password_reason = "stored_failed"
				state.password_error = nil
				render()
			elseif from_prompt then
				state.view = "password"
				state.password = ""
				state.password_error = msg
				state.password_ssid = profile.ssid or profile.name
				state.password_profile = profile
				render()
			else
				set_result(false, "Connection failed", msg)
			end
		end
	end

	if password and password ~= "" then
		write_secret_file("802-11-wireless-security.psk:" .. password .. "\n", function(path, perr)
			if not path then
				done("", perr, 1)
				return
			end
			run({ "nmcli", "-w", "25", "connection", "up", "uuid", profile.uuid, "passwd-file", path }, function(stdout, stderr, code2)
				os.remove(path)
				done(stdout, stderr, code2)
			end)
		end)
	else
		run({ "nmcli", "-w", "25", "connection", "up", "uuid", profile.uuid }, done)
	end
end

submit_password = function()
	if state.password == "" then
		state.password_error = "Password cannot be empty"
		render()
		return
	end
	local ssid = state.password_ssid
	local pw = state.password
	local saved_profile = state.password_profile
	state.password_error = nil
	if saved_profile then
		connect_via_profile(saved_profile, pw, true)
	else
		connect_new(ssid, pw, true)
	end
end

request_disconnect = function(profile, label)
	if not profile then
		profile = state.active
	end
	if not profile then
		set_message("Not connected to a Wi-Fi network", C.subtext)
		return
	end
	state.confirm_profile = profile
	state.confirm_label = label or profile.ssid or profile.name or "Wi-Fi"
	state.view = "confirm_disconnect"
	render()
end

do_disconnect = function()
	local profile = state.confirm_profile
	if not profile then
		back()
		return
	end
	local label = state.confirm_label or profile.ssid or profile.name or "Wi-Fi"
	state.view = "connecting"
	state.connecting_text = "Disconnecting from " .. label
	state.action_gen = state.action_gen + 1
	local agen = state.action_gen
	render()

	run({ "nmcli", "connection", "down", "uuid", profile.uuid }, function(_, err, code)
		if code == 0 then
			notify_change()
			if agen ~= state.action_gen then
				return
			end
			state.confirm_profile = nil
			state.confirm_label = nil
			state.view = "result"
			state.result = { ok = true, text = "Disconnected from " .. label .. "." }
			refresh_all(false)
		else
			if agen ~= state.action_gen then
				return
			end
			state.confirm_profile = nil
			state.confirm_label = nil
			set_result(false, "Disconnect failed", clean_error(err, "Could not disconnect"))
		end
	end)
end

activate_selected = function()
	local rows = build_rows()
	local row = rows[state.selected]
	if not row then
		return
	end
	if row.hidden then
		set_message("Hidden network — use the connection editor", C.yellow)
		return
	end
	if row.active then
		local prof = row.profile or state.active
		if not prof then
			set_message("Active connection details unavailable", C.subtext)
			return
		end
		request_disconnect(prof, row.label)
		return
	end
	if row.profile then
		connect_via_profile(row.profile, nil, false)
	elseif row.security and row.security ~= "" then
		open_password(row.ssid, {})
	else
		connect_new(row.ssid, nil, false)
	end
end

toggle_radio = function()
	local target = not state.radio
	local label = target and "on" or "off"
	run({ "nmcli", "radio", "wifi", label }, function(_, err, code)
		if code ~= 0 then
			set_message(clean_error(err, "Could not toggle Wi-Fi"), C.red)
			return
		end
		state.radio = target
		if not target then
			state.networks = {}
		end
		notify_change()
		refresh_all(target)
	end)
end

open_profiles = function()
	state.view = "profiles"
	state.selected_profile = 1
	state.profile_offset = 0
	state.filter_active = false
	state.help_full = false
	render()
	if #state.profiles == 0 then
		refresh_all(false)
	end
end

open_info = function()
	if not state.active then
		set_message("Not connected to a Wi-Fi network", C.subtext)
		return
	end
	if not state.iface then
		set_message("Wi-Fi device not found", C.red)
		return
	end
	state.view = "info"
	state.info = { loading = true }
	state.detail_offset = 0
	render()
	run({
		"nmcli",
		"-t",
		"-f",
		"GENERAL.DEVICE,GENERAL.STATE,GENERAL.CONNECTION,GENERAL.HWADDR,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS,IP6.GATEWAY",
		"device",
		"show",
		state.iface,
	}, function(out, err, code)
		if not visible or state.view ~= "info" then
			return
		end
		if code ~= 0 then
			state.info = { loading = false, rows = {}, error = clean_error(err, "Could not read connection details") }
		else
			state.info = parse_device_details(out)
		end
		render()
	end)
end

open_profile_details = function(profile)
	state.view = "profile_details"
	state.profile_details = { loading = true, title = profile.name or "Profile" }
	state.detail_offset = 0
	render()
	run({
		"nmcli",
		"-t",
		"-f",
		"connection.id,connection.uuid,connection.type,802-11-wireless.ssid,802-11-wireless-security.key-mgmt,802-11-wireless.hidden,connection.autoconnect,connection.autoconnect-priority",
		"con",
		"show",
		profile.uuid,
	}, function(out, err, code)
		if not visible or state.view ~= "profile_details" then
			return
		end
		if code ~= 0 then
			state.profile_details = { loading = false, rows = {}, error = clean_error(err, "Could not read profile") }
			render()
			return
		end
		local map = {}
		for line in (out or ""):gmatch("[^\n]+") do
			local f = split_terse(line:gsub("\r$", ""))
			if f[1] then
				map[f[1]] = f[2] or ""
			end
		end
		local sec = map["802-11-wireless-security.key-mgmt"] or ""
		if sec == "" or sec == "--" then
			sec = "Open"
		else
			sec = sec:upper()
		end
		local prio = map["connection.autoconnect-priority"] or ""
		if prio == "" or prio == "--" or prio == "0" then
			prio = "0 (default)"
		end
		local hidden = map["802-11-wireless.hidden"]
		if hidden == "" or hidden == "--" then
			hidden = "no"
		end
		local auto = map["connection.autoconnect"]
		if auto == "" or auto == "--" then
			auto = "—"
		end
		local rows = {
			{ "Name", map["connection.id"] or profile.name or "—" },
			{ "UUID", map["connection.uuid"] or profile.uuid or "—" },
			{ "SSID", map["802-11-wireless.ssid"] or profile.ssid or "—" },
			{ "Security", sec },
			{ "Autoconnect", auto },
			{ "Hidden", hidden },
			{ "Priority", prio },
		}
		state.profile_details = { loading = false, rows = rows, title = profile.name or "Profile" }
		render()
	end)
end

back = function()
	if state.view == "list" then
		if state.filter_active then
			state.filter_active = false
			render()
		else
			close_panel()
		end
	elseif state.view == "password" then
		state.view = "list"
		state.password = ""
		state.password_ssid = nil
		state.password_profile = nil
		state.password_reason = nil
		state.password_error = nil
		state.password_visible = false
		render()
	elseif state.view == "result" then
		state.view = "list"
		state.result = nil
		render()
	elseif state.view == "confirm_disconnect" then
		state.view = "list"
		state.confirm_profile = nil
		state.confirm_label = nil
		render()
	elseif state.view == "info" or state.view == "profile_details" then
		state.view = (state.view == "info") and "list" or "profiles"
		state.info = nil
		state.profile_details = nil
		state.detail_offset = 0
		render()
	elseif state.view == "profiles" then
		state.view = "list"
		render()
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
	elseif state.view == "profiles" then
		local profs = sorted_profiles()
		if #profs == 0 then
			return
		end
		state.selected_profile = math.max(1, math.min(#profs, state.selected_profile + delta))
		state.profile_offset = ensure_offset(state.selected_profile, #profs, state.profile_offset, max_list_rows())
		render()
	elseif state.view == "info" or state.view == "profile_details" then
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
	elseif state.view == "profiles" then
		local profs = sorted_profiles()
		local max_rows = max_list_rows()
		local max_offset = math.max(0, #profs - max_rows)
		state.profile_offset = math.max(0, math.min(max_offset, state.profile_offset + delta))
		render()
	elseif state.view == "info" or state.view == "profile_details" then
		local data = state.view == "info" and state.info or state.profile_details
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
	elseif state.view == "password" then
		submit_password()
	elseif state.view == "result" then
		back()
	elseif state.view == "confirm_disconnect" then
		do_disconnect()
	elseif state.view == "profiles" then
		local profs = sorted_profiles()
		local p = profs[state.selected_profile]
		if p then
			open_profile_details(p)
		end
	end
end

handle_key = function(modifiers, key)
	local view = state.view
	local ctrl = modifiers.Control
	local alt = modifiers.Mod1 or modifiers.Mod4

	if view == "password" then
		if key == "Return" or key == "KP_Enter" then
			submit_password()
		elseif key == "Escape" then
			back()
		elseif key == "BackSpace" then
			state.password = drop_last_char(state.password)
			render()
		elseif not ctrl and not alt then
			local ch = key_char(modifiers, key)
			if ch and char_len(state.password) < 63 then
				state.password = state.password .. ch
				render()
			end
		end
		return
	end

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
			if ch then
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
		if view == "list" or view == "profiles" then
			move_selection(-1)
		elseif view == "info" or view == "profile_details" then
			scroll_by(-1)
		end
		return
	end
	if key == "Down" or key == "j" then
		if view == "list" or view == "profiles" then
			move_selection(1)
		elseif view == "info" or view == "profile_details" then
			scroll_by(1)
		end
		return
	end

	if view == "list" then
		if key == "r" then
			refresh_all(true)
		elseif key == "t" then
			toggle_radio()
		elseif key == "slash" or key == "/" then
			state.filter_active = true
			state.help_full = false
			render()
		elseif key == "u" then
			state.unnamed = not state.unnamed
			state.selected = 1
			state.list_offset = 0
			render()
		elseif key == "d" then
			request_disconnect(state.active, state.active and (state.active.ssid or state.active.name) or nil)
		elseif key == "i" then
			open_info()
		elseif key == "p" then
			open_profiles()
		end
	elseif view == "profiles" then
		if key == "r" then
			refresh_all(false)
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
	state.unnamed = false
	state.selected = 1
	state.list_offset = 0
	state.selected_profile = 1
	state.profile_offset = 0
	state.detail_offset = 0
	state.help_full = false
	state.password = ""
	state.password_ssid = nil
	state.password_profile = nil
	state.password_reason = nil
	state.password_error = nil
	state.password_visible = false
	state.result = nil
	state.confirm_profile = nil
	state.confirm_label = nil
	state.info = nil
	state.profile_details = nil
	state.connecting_text = nil
	state.busy_dots = 0
	state.networks = {}
	state.profiles = {}
	state.active = nil
	state.iface = nil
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
