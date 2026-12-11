local awful = require("awful")
local animation = require("lib.animation")
local scrolling = require("lib.layout.scrolling")

awful.layout.layouts = {
	scrolling,
	awful.layout.suit.tile,
	awful.layout.suit.floating,
}

-- Animate column swaps in the master/tile layout too.
local tile = awful.layout.suit.tile
local tile_arrange = tile.arrange
function tile.arrange(p)
	tile_arrange(p)
	animation.apply(p)
end

local cache_dir = os.getenv("HOME") .. "/.cache/awesome"
local state_file = cache_dir .. "/layouts"

local function by_name(name)
	for _, l in ipairs(awful.layout.layouts) do
		if l.name == name then
			return l
		end
	end
end

local function load_state()
	local state = {}
	local f = io.open(state_file, "r")
	if not f then
		return state
	end
	for line in f:lines() do
		local si, ti, name = line:match("^(%d+):(%d+):(.+)$")
		if si then
			state[si .. ":" .. ti] = name
		end
	end
	f:close()
	return state
end

local function save_state()
	os.execute("mkdir -p " .. cache_dir)
	local f = io.open(state_file, "w")
	if not f then
		return
	end
	for s in screen do
		for _, t in ipairs(s.tags) do
			if t.layout and t.layout.name then
				f:write(s.index .. ":" .. t.index .. ":" .. t.layout.name .. "\n")
			end
		end
	end
	f:close()
end

local saved = load_state()

for s in screen do
	for _, t in ipairs(s.tags) do
		t.layout = by_name(saved[s.index .. ":" .. t.index]) or scrolling
		t.master_width_factor = 0.5
	end
end

tag.connect_signal("property::layout", save_state)

if io.open(state_file, "r") == nil then
	save_state()
end

local function reset_master_width(t)
	if t then
		t.master_width_factor = 0.5
	end
end

client.connect_signal("tagged", function(c, t)
	reset_master_width(t)
end)
client.connect_signal("untagged", function(c, t)
	reset_master_width(t)
end)
client.connect_signal("request::manage", awful.client.setslave)

-- Monitor added/removed/moved: neighbours changed, so re-park scrolling columns.
local function arrange_all()
	for s in screen do
		awful.layout.arrange(s)
	end
end
screen.connect_signal("list", arrange_all)
screen.connect_signal("property::geometry", arrange_all)
