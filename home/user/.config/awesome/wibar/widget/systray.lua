---@diagnostic disable: undefined-global
-- StatusNotifierItem (SNI) tray: awesome owns org.kde.StatusNotifierWatcher,
-- so tray apps register with us and we draw their icons ourselves (which
-- allows a semi-transparent background, unlike the XEmbed systray).
local awful = require("awful")
local gears = require("gears")
local wibox = require("wibox")
local lgi = require("lgi")
local Gio, GLib, GObject = lgi.Gio, lgi.GLib, lgi.GObject
local GdkPixbuf, Gdk, cairo = lgi.GdkPixbuf, lgi.Gdk, lgi.cairo
local menubar_utils = require("menubar.utils")
local palette = require("themes.mocha")

local ICON_SIZE = 30
local WATCHER = "org.kde.StatusNotifierWatcher"
local ITEM_IFACE = "org.kde.StatusNotifierItem"

local conn = Gio.bus_get_sync(Gio.BusType.SESSION)

local icons_layout = wibox.widget({ spacing = 2, layout = wibox.layout.fixed.horizontal })
local tray = wibox.widget({
	{
		{
			icons_layout,
			left = 6,
			right = 6,
			widget = wibox.container.margin,
		},
		bg = palette.lavender.hex .. "33",
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 6)
		end,
		widget = wibox.container.background,
	},
	left = 6,
	visible = false,
	widget = wibox.container.margin,
})

local items = {} -- key -> item
local order = {} -- keys in registration order

-- Async D-Bus call; cb(reply_variant_or_nil, err)
local function call(service, path, iface, method, params, cb)
	conn:call(service, path, iface, method, params, nil, Gio.DBusCallFlags.NONE, 3000, nil, function(c, res)
		local reply, err = c:call_finish(res)
		if cb then
			cb(reply, err)
		end
	end)
end

-- IconPixmap is a(iiay), ARGB32 in network byte order
local function pixmap_surface(pix)
	if not pix or #pix == 0 then
		return nil
	end
	local best
	for i = 0, #pix - 1 do
		local e = pix:get_child_value(i)
		local w, h = e:get_child_value(0).value, e:get_child_value(1).value
		local better = not best
			or (best.w < ICON_SIZE and w > best.w)
			or (w >= ICON_SIZE and w < best.w)
		if w > 0 and h > 0 and better then
			best = { w = w, h = h, e = e }
		end
	end
	if not best then
		return nil
	end
	local data = best.e:get_child_value(2).value
	if #data < best.w * best.h * 4 then
		return nil
	end
	local rgba = data:gsub("(.)(.)(.)(.)", "%2%3%4%1")
	local pb = GdkPixbuf.Pixbuf.new_from_bytes(
		GLib.Bytes.new(rgba),
		GdkPixbuf.Colorspace.RGB,
		true,
		8,
		best.w,
		best.h,
		best.w * 4
	)
	local surf = cairo.ImageSurface.create(cairo.Format.ARGB32, best.w, best.h)
	local cr = cairo.Context(surf)
	Gdk.cairo_set_source_pixbuf(cr, pb, 0, 0)
	cr:paint()
	return surf
end

-- Dark-panel icon themes first (light glyphs that show on the bar), then the
-- default lookup. Covers e.g. fcitx's "input-keyboard-symbolic" in English mode.
local theme_paths = {
	"/usr/share/icons/Papirus-Dark/22x22/panel/%s.svg",
	"/usr/share/icons/breeze-dark/status/22/%s.svg",
	"/usr/share/icons/breeze-dark/devices/22/%s.svg",
	"/usr/share/icons/breeze-dark/actions/22/%s.svg",
}
local fallback_paths = {
	"/usr/share/icons/Papirus-Dark/22x22/apps/%s.svg",
	"/usr/share/icons/Papirus-Dark/22x22/devices/%s.svg",
}
local lookup_cache = {}

local function themed_icon(name)
	if lookup_cache[name] == nil then
		local found = false
		for _, list in ipairs({ theme_paths, { false }, fallback_paths }) do
			for _, pat in ipairs(list) do
				local f = pat and string.format(pat, name) or menubar_utils.lookup_icon(name)
				if f and gears.filesystem.file_readable(f) then
					found = f
					break
				end
			end
			if found then
				break
			end
		end
		lookup_cache[name] = found
	end
	return lookup_cache[name] or nil
end

local function icon_from_name(name, theme_path)
	if not name or name == "" then
		return nil
	end
	if name:sub(1, 1) == "/" and gears.filesystem.file_readable(name) then
		return name
	end
	if theme_path and theme_path ~= "" then
		for _, ext in ipairs({ ".png", ".svg" }) do
			local f = theme_path .. "/" .. name .. ext
			if gears.filesystem.file_readable(f) then
				return f
			end
		end
	end
	return themed_icon(name)
end

local function relayout()
	icons_layout:reset()
	local any = false
	for _, key in ipairs(order) do
		local item = items[key]
		if item and item.widget and item.status ~= "Passive" and not item.hidden then
			icons_layout:add(item.widget)
			any = true
		end
	end
	tray.visible = any
end

-- dbusmenu layout (ia{sv}av) -> awful.menu items
local function build_menu(item, node)
	local entries = {}
	local children = node[3]
	for i = 1, #children do
		local child = children[i].value
		local id, props = child[1], child[2]
		if props.visible ~= false and props.type ~= "separator" then
			local label = (props.label or ""):gsub("__", "\0"):gsub("_", ""):gsub("%z", "_")
			if props["toggle-type"] and props["toggle-state"] == 1 then
				label = "✓ " .. label
			end
			if props["children-display"] == "submenu" then
				entries[#entries + 1] = { label, build_menu(item, child) }
			elseif props.enabled ~= false then
				entries[#entries + 1] = {
					label,
					function()
						call(
							item.service,
							item.menu,
							"com.canonical.dbusmenu",
							"Event",
							GLib.Variant("(isvu)", { id, "clicked", GLib.Variant("i", 0), 0 })
						)
					end,
				}
			end
		end
	end
	return entries
end

local active_menu
local function show_menu(item)
	if not item.menu or item.menu == "" then
		return
	end
	call(item.service, item.menu, "com.canonical.dbusmenu", "AboutToShow", GLib.Variant("(i)", { 0 }), function()
		call(
			item.service,
			item.menu,
			"com.canonical.dbusmenu",
			"GetLayout",
			GLib.Variant("(iias)", { 0, -1, {} }),
			function(reply)
				if not reply then
					return
				end
				if active_menu then
					active_menu:hide()
				end
				active_menu = awful.menu({ items = build_menu(item, reply.value[2]), theme = { width = 220 } })
				active_menu:show()
			end
		)
	end)
end

local function make_widget(item)
	local image = wibox.widget({
		forced_width = ICON_SIZE,
		forced_height = ICON_SIZE,
		resize = true,
		widget = wibox.widget.imagebox,
	})
	-- text label, used instead of the icon for fcitx's English mode
	local label = wibox.widget({
		font = "monospace bold 10",
		valign = "center",
		visible = false,
		widget = wibox.widget.textbox,
	})
	local w = wibox.widget({
		{ image, label, layout = wibox.layout.fixed.horizontal },
		valign = "center",
		widget = wibox.container.place,
	})
	item.image = image
	item.label = label
	item.tooltip = awful.tooltip({
		objects = { w },
		text = "",
		bg = palette.base.hex .. "cc", -- semi-transparent
		fg = palette.text.hex,
	})

	w:buttons(gears.table.join(
		awful.button({}, 1, function()
			if item.item_is_menu then
				show_menu(item)
				return
			end
			local m = mouse.coords()
			call(item.service, item.path, ITEM_IFACE, "Activate", GLib.Variant("(ii)", { m.x, m.y }), function(_, err)
				if err then
					show_menu(item)
				end
			end)
		end),
		awful.button({}, 2, function()
			local m = mouse.coords()
			call(item.service, item.path, ITEM_IFACE, "SecondaryActivate", GLib.Variant("(ii)", { m.x, m.y }))
		end),
		awful.button({}, 3, function()
			show_menu(item)
		end),
		awful.button({}, 4, function()
			call(item.service, item.path, ITEM_IFACE, "Scroll", GLib.Variant("(is)", { 1, "vertical" }))
		end),
		awful.button({}, 5, function()
			call(item.service, item.path, ITEM_IFACE, "Scroll", GLib.Variant("(is)", { -1, "vertical" }))
		end)
	))
	return w
end

local function refresh(item)
	call(
		item.service,
		item.path,
		"org.freedesktop.DBus.Properties",
		"GetAll",
		GLib.Variant("(s)", { ITEM_IFACE }),
		function(reply)
			if not reply or not items[item.key] then
				return
			end
			local p = reply.value[1]
			item.status = p.Status
			item.menu = p.Menu
			item.item_is_menu = p.ItemIsMenu
			-- KDE Connect has its own battery tray next to this one
			item.hidden = (p.Id or ""):match("^KDE Connect") ~= nil
				or item.service == "org.kde.kdeconnect-indicator"
			local attention = p.Status == "NeedsAttention"
			local icon = (attention and icon_from_name(p.AttentionIconName, p.IconThemePath))
				or (attention and pixmap_surface(p.AttentionIconPixmap))
				or icon_from_name(p.IconName, p.IconThemePath)
				or pixmap_surface(p.IconPixmap)
			if not item.widget then
				item.widget = make_widget(item)
			end
			-- fcitx5 in English mode sends a generic keyboard icon: show "EN"
			local english = p.Id == "Fcitx" and (p.IconName or ""):match("^input%-keyboard")
			item.label.visible = english and true or false
			item.image.visible = not english
			if english then
				item.label.markup = "<span foreground='" .. palette.text.hex .. "'>EN</span>"
			else
				item.image.image = icon
			end
			local tip = type(p.ToolTip) == "table" and p.ToolTip[3] or ""
			item.tooltip.text = (tip ~= "" and tip) or p.Title or p.Id or ""
			relayout()
		end
	)
end

local function remove(key)
	local item = items[key]
	if not item then
		return
	end
	items[key] = nil
	for i, k in ipairs(order) do
		if k == key then
			table.remove(order, i)
			break
		end
	end
	conn:signal_unsubscribe(item.sub)
	Gio.bus_unwatch_name(item.watch)
	conn:emit_signal(nil, "/StatusNotifierWatcher", WATCHER, "StatusNotifierItemUnregistered", GLib.Variant("(s)", { key }))
	relayout()
end

local function register(sender, arg)
	local service, path = arg, "/StatusNotifierItem"
	if arg:sub(1, 1) == "/" then
		service, path = sender, arg
	end
	local key = service .. path
	if items[key] then
		refresh(items[key])
		return
	end
	local item = { key = key, service = service, path = path }
	items[key] = item
	order[#order + 1] = key
	item.sub = conn:signal_subscribe(service, ITEM_IFACE, nil, path, nil, Gio.DBusSignalFlags.NONE, function()
		refresh(item)
	end)
	item.watch = Gio.bus_watch_name_on_connection(
		conn,
		service,
		Gio.BusNameWatcherFlags.NONE,
		nil,
		GObject.Closure(function()
			remove(key)
		end)
	)
	conn:emit_signal(nil, "/StatusNotifierWatcher", WATCHER, "StatusNotifierItemRegistered", GLib.Variant("(s)", { key }))
	refresh(item)
end

local watcher_xml = [[
<node><interface name="org.kde.StatusNotifierWatcher">
  <method name="RegisterStatusNotifierItem"><arg type="s" direction="in"/></method>
  <method name="RegisterStatusNotifierHost"><arg type="s" direction="in"/></method>
  <property name="RegisteredStatusNotifierItems" type="as" access="read"/>
  <property name="IsStatusNotifierHostRegistered" type="b" access="read"/>
  <property name="ProtocolVersion" type="i" access="read"/>
  <signal name="StatusNotifierItemRegistered"><arg type="s"/></signal>
  <signal name="StatusNotifierItemUnregistered"><arg type="s"/></signal>
  <signal name="StatusNotifierHostRegistered"/>
</interface></node>]]

conn:register_object(
	"/StatusNotifierWatcher",
	Gio.DBusNodeInfo.new_for_xml(watcher_xml).interfaces[1],
	GObject.Closure(function(_, sender, _, _, method, params, invocation)
		if method == "RegisterStatusNotifierItem" then
			register(sender, params:get_child_value(0).value)
		end
		invocation:return_value(nil)
	end),
	GObject.Closure(function(_, _, _, _, prop)
		if prop == "RegisteredStatusNotifierItems" then
			return GLib.Variant("as", order)
		elseif prop == "IsStatusNotifierHostRegistered" then
			return GLib.Variant("b", true)
		end
		return GLib.Variant("i", 0)
	end),
	nil
)
Gio.bus_own_name_on_connection(conn, WATCHER, Gio.BusNameOwnerFlags.NONE, nil, nil)

return tray
