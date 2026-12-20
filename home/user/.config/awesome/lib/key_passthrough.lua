-- Let global Super shortcuts (screenshot, tags, launchers...) work while a
-- panel holds an awful.keygrabber. The panel's grabber is paused, the matching
-- root key fires, and the grabber resumes once no other grab is active.
local awful = require("awful")
local gears = require("gears")

local M = {}

local IGNORED = { Lock = true, Mod2 = true }

local function clean_mods(mods)
	local out = {}
	for _, m in ipairs(mods or {}) do
		if not IGNORED[m] then
			out[#out + 1] = m
		end
	end
	return out
end

local function same_mods(a, b)
	if #a ~= #b then
		return false
	end
	for _, m in ipairs(a) do
		if not gears.table.hasitem(b, m) then
			return false
		end
	end
	return true
end

local function find_root_key(mods, key)
	local lkey = key:lower()
	for _, k in ipairs(root.keys()) do
		if k.key and k.key:lower() == lkey and same_mods(clean_mods(k.modifiers), mods) then
			return k
		end
	end
end

-- Turn the keygrabber's modifier list into a set ({ Shift = true, ... }).
function M.modset(mods)
	local set = {}
	for _, m in ipairs(mods or {}) do
		set[m] = true
	end
	return set
end

-- Returns true if the key was forwarded. `pause` must stop the panel grabber;
-- `resume` restarts it; `is_open` tells whether the panel is still shown.
function M.forward(mods, key, pause, resume, is_open)
	local cleaned = clean_mods(mods)
	if not gears.table.hasitem(cleaned, "Mod4") then
		return false
	end
	local k = find_root_key(cleaned, key)
	if not k then
		return false
	end
	pause()
	-- Defer so the X grab is released before the shortcut runs.
	gears.timer.delayed_call(function()
		k:emit_signal("press")
		k:emit_signal("release")
		local t
		t = gears.timer({
			timeout = 0.25,
			autostart = true,
			callback = function()
				if not is_open() then
					t:stop()
					return
				end
				local busy = awful.keygrabber.current_instance ~= nil
					or keygrabber.isrunning()
					or mousegrabber.isrunning()
				if not busy then
					t:stop()
					resume()
				end
			end,
		})
	end)
	return true
end

return M
