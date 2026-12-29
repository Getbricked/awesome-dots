local awful = require("awful")
local naughty = require("naughty")
local xresources = require("beautiful.xresources")
local rnotification = require("ruled.notification")
local dpi = xresources.apply_dpi
local settings = require("config.settings")

local M = {}

-- naughty.set_suspended doesn't emit property::suspended; make it so
local set_suspended = naughty.set_suspended
naughty.set_suspended = function(value)
	local changed = naughty.suspended ~= value
	set_suspended(value)
	if changed then
		naughty.emit_signal("property::suspended", value)
	end
end

local notification_ids = {}

M.history = {}

local function history_changed()
	if M.on_history_changed then
		M.on_history_changed()
	end
	awesome.emit_signal("notifications::count", #M.history)
end

local ignored_titles = {
	Brightness = true,
	Volume = true,
	["Mic muted"] = true,
	["Mic unmuted"] = true,
	["Now Playing"] = true,
	Layout = true,
	["Wallpaper Changed"] = true,
	Security = true,
	["Stream-park"] = true,
}

local function is_kde_security(n)
	local app = (n.app_name or ""):lower()
	local is_kde = app:find("kde connect", 1, true) or app:find("kdeconnect", 1, true)
	if not is_kde then
		return false
	end
	local hay = ((n.title or "") .. " " .. (n.message or "")):lower()
	return hay:find("security", 1, true) ~= nil
end

local function is_ignored(n)
	local title = (n.title or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if ignored_titles[title] then
		return true
	end
	return is_kde_security(n)
end

local function record(n)
	if is_ignored(n) then
		return
	end
	local existing
	for i, e in ipairs(M.history) do
		if e.id == n.id then
			existing = i
			break
		end
	end
	if existing then
		table.remove(M.history, existing)
	end

	local ok, clients = pcall(n.get_clients, n)
	table.insert(M.history, 1, {
		id = n.id,
		title = n.title or "",
		text = n.message or "",
		app_name = n.app_name or "",
		urgency = n.urgency or "normal",
		time = os.time(),
		clients = ok and clients or {},
	})
	history_changed()
end

function M.get_history()
	return M.history
end

function M.remove(index)
	if M.history[index] then
		table.remove(M.history, index)
		history_changed()
	end
end

function M.remove_id(id)
	for i, e in ipairs(M.history) do
		if e.id == id then
			table.remove(M.history, i)
			history_changed()
			return
		end
	end
end

function M.clear()
	M.history = {}
	history_changed()
end

function M.notify(category, title, text, extra)
	local opts = {
		title = title,
		text = text,
		replaces_id = notification_ids[category],
	}
	if extra then
		for k, v in pairs(extra) do
			opts[k] = v
		end
	end
	local n = naughty.notify(opts)
	notification_ids[category] = n.id
end

rnotification.connect_signal("request::rules", function()
	rnotification.append_rule({
		rule = {},
		properties = {
			screen = awful.screen.preferred,
			position = settings.notification.position,
			implicit_timeout = settings.notification.timeout,
			border_width = dpi(2),
		},
	})

	rnotification.append_rule({
		rule = { urgency = "critical" },
		properties = { bg = "#ff0000", fg = "#ffffff" },
	})
end)

naughty.connect_signal("request::display", function(n)
	if is_kde_security(n) then
		return
	end
	record(n)
	n:connect_signal("destroyed", function(_, reason)
		if reason == naughty.notification_closed_reason.dismissed_by_user then
			M.remove_id(n.id)
		end
	end)
	naughty.layout.box({ notification = n })
	-- Keep the notification alive while the mouse hovers it.
	local w = n.widget
	if w then
		w:connect_signal("mouse::enter", function()
			n:suspend()
		end)
		w:connect_signal("mouse::leave", function()
			n:resume()
		end)
	end
end)

-- Layout switching notification
tag.connect_signal("property::layout", function(t)
	if not t.selected then
		return
	end
	local name = awful.layout.getname(t.layout) or "unknown"
	if name == "tile" then
		name = "master"
	end
	M.notify("layout", "Layout", (name:gsub("^%l", string.upper)), { position = settings.notification.position })
end)

return M
