------------------
---- MONITORS ----
------------------

-- See https://wiki.hypr.land/configuring/core/monitors/
hl.monitor({
	output = "",
	mode = "preferred",
	position = "auto",
	scale = "auto",
})

-- Prevent auto-switching to HDR/wide color gamut on fullscreen apps while in 8-bit mode
-- Disable XWayland compositor scaling so X11/XWayland apps render sharply under fractional scale
hl.config({
	xwayland = {
		force_zero_scaling = true,
	},
	render = {
		cm_auto_hdr = 0,
	},
})
