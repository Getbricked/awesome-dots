local xresources = require("beautiful.xresources")
local dpi = xresources.apply_dpi
local gfs = require("gears.filesystem")
local gears = require("gears")
local cairo = require("lgi").cairo
local theme = {}

local focus = "#87CEEB"
local normal = "#000000"

theme.focus = focus
theme.font = "monospace bold 11"

-- Rounded tinted background for a wibar item (same look as the systray).
-- Returns the outer widget and the background container (to recolor later).
function theme.pill(widget, bg)
	local wibox = require("wibox")
	local inner = wibox.widget({
		{ widget, left = 6, right = 6, widget = wibox.container.margin },
		bg = bg,
		shape = function(cr, w, h)
			gears.shape.rounded_rect(cr, w, h, 6)
		end,
		widget = wibox.container.background,
	})
	-- 6px gap on the left; empty/hidden items then add no gap at all
	local outer = wibox.widget({ inner, left = 6, widget = wibox.container.margin })
	return outer, inner
end

-- Nerd-font icon widget centered on the glyph's ink (visible pixels), so every
-- icon sits on the same vertical center regardless of font metrics.
-- Usage: local w = theme.glyph(); w:set(glyph, color)
function theme.glyph(size)
	local wibox = require("wibox")
	local lgi = require("lgi")
	local Pango, PangoCairo = lgi.Pango, lgi.PangoCairo
	local fd = Pango.FontDescription.from_string("JetBrainsMono Nerd Font Mono " .. (size or 14))
	local scratch = cairo.Context(cairo.ImageSurface.create(cairo.Format.ARGB32, 1, 1))

	local w = wibox.widget.base.make_widget()
	w.glyph, w.color = "", "#ffffff"

	local function ink(cr, glyph)
		local layout = PangoCairo.create_layout(cr)
		layout:set_font_description(fd)
		layout:set_text(glyph, -1)
		return layout, layout:get_pixel_extents()
	end

	function w:set(glyph, color)
		self.glyph, self.color = glyph, color or self.color
		self:emit_signal("widget::layout_changed")
		self:emit_signal("widget::redraw_needed")
	end

	function w:fit(_, _, height)
		local _, rect = ink(scratch, self.glyph)
		return rect.width, height
	end

	function w:draw(_, cr, width, height)
		local layout, rect = ink(cr, self.glyph)
		cr:set_source(gears.color(self.color))
		cr:move_to((width - rect.width) / 2 - rect.x, (height - rect.height) / 2 - rect.y)
		PangoCairo.show_layout(cr, layout)
	end

	return w
end

-- Pango markup for a wibar icon: fixed nerd font size so glyphs line up
function theme.icon(glyph, color)
	return "<span font='JetBrainsMono Nerd Font Mono 14'"
		.. (color and (" foreground='" .. color .. "'") or "")
		.. ">" .. glyph .. "</span>"
end

theme.bg_normal = normal
theme.bg_focus = focus
theme.bg_urgent = "#ff0000"
theme.bg_minimize = "#444444"
theme.bg_systray = "#222222"

theme.fg_normal = "#aaaaaa"
theme.fg_focus = "#000000"
theme.fg_urgent = "#ffffff"
theme.fg_minimize = "#ffffff"

theme.layout_tile = gfs.get_configuration_dir() .. "themes/layouts/tile.svg"
theme.layout_floating = gfs.get_configuration_dir() .. "themes/layouts/floating.svg"
theme.layout_scrolling = gfs.get_configuration_dir() .. "themes/layouts/scrolling.svg"

theme.useless_gap = dpi(0)
theme.border_width = dpi(1)
theme.border_color_normal = "#000000"
theme.border_color_active = focus
theme.border_color_marked = "#91231c"

theme.notification_font = theme.font
theme.notification_bg = "#00000066"
theme.notification_fg = focus
theme.notification_border_color = focus
theme.notification_shape = gears.shape.rounded_rect

local function draw_circle(size, color)
	local surface = cairo.ImageSurface.create(cairo.Format.ARGB32, size, size)
	local cr = cairo.Context(surface)

	cr:set_source(gears.color(color))
	cr:arc(size / 2, size / 2, size / 2, 0, 2 * math.pi)
	cr:fill()

	return surface
end

local taglist_circle_size = dpi(6)

theme.taglist_squares_sel = draw_circle(taglist_circle_size, focus)
theme.taglist_squares_unsel = draw_circle(taglist_circle_size, focus)
theme.taglist_shape = function(cr, width, height)
	gears.shape.rounded_rect(cr, width, height, dpi(4))
end

return theme
