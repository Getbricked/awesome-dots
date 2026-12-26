return {
	-- per-component switches: false = that animation is instant
	scroll = true, -- focus scroll
	swap = true, -- column swaps / new-window slide
	tag = false, -- tag switch slide
	calendar = false, -- calendar dropdown slide
	daily_notes = false, -- daily notes dropdown slide
	popup = false, -- dashboard / notification center

	speed = 0.35, -- layout tween factor: lower = slower/smoother, higher = snappier
	interval = 0.016, -- tick length in seconds (also the popup frame rate)

	popup_frames = 15, -- duration = popup_frames * interval
	popup_easing = "out_cubic", -- "linear" | "out_cubic" | "in_out_cubic" | "out_quint"
}
