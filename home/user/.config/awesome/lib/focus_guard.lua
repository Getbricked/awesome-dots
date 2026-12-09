local gears = require("gears")

-- Some apps (e.g. ONLYOFFICE) grab input focus themselves when a window slides
-- under the pointer, which cancels keyboard scrolling. Awesome's own focus
-- changes always run from Lua; a grab made by the app arrives straight from X.
-- Undo grabs that steal focus from another app.

local last

local function from_lua()
	for level = 3, 40 do
		local info = debug.getinfo(level, "S")
		if not info then
			return false
		end
		if info.what ~= "C" then
			return true
		end
	end
	return false
end

local function same_app(a, b)
	return a.pid == b.pid or a:is_transient_for(b) or b:is_transient_for(a)
end

client.connect_signal("focus", function(c)
	local prev = last
	if from_lua() or not (prev and prev.valid) or prev == c or same_app(c, prev) or not prev:isvisible() then
		last = c
		return
	end
	gears.timer.delayed_call(function()
		if prev.valid and prev:isvisible() then
			prev:activate({ context = "focus_guard", raise = false })
		end
	end)
end)

client.connect_signal("unmanage", function(c)
	if last == c then
		last = nil
	end
end)
