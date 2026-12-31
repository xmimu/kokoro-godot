extends RefCounted

const HUD_FONT_SIZE := 26

var label: Label
var credits: PanelContainer
var notice: RichTextLabel

func build(parent: Node) -> void:
	var layer := CanvasLayer.new()
	parent.add_child(layer)
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	panel_style.set_corner_radius_all(10)
	panel_style.content_margin_left = 20
	panel_style.content_margin_right = 20
	panel_style.content_margin_top = 14
	panel_style.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", panel_style)
	layer.add_child(panel)
	label = Label.new()
	label.add_theme_font_size_override("font_size", HUD_FONT_SIZE)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	label.add_theme_constant_override("outline_size", 6)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	credits = PanelContainer.new()
	credits.hide()
	layer.add_child(credits)
	credits.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	credits.set_anchor(SIDE_LEFT, 0.08, true)
	credits.set_anchor(SIDE_TOP, 0.08, true)
	credits.set_anchor(SIDE_RIGHT, 0.92, true)
	credits.set_anchor(SIDE_BOTTOM, 0.92, true)
	var background := panel_style.duplicate() as StyleBoxFlat
	background.bg_color = Color(0.06, 0.07, 0.09, 0.99)
	credits.add_theme_stylebox_override("panel", background)
	var column := VBoxContainer.new()
	credits.add_child(column)
	notice = RichTextLabel.new()
	notice.selection_enabled = true
	notice.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(notice)
	var close := Button.new()
	close.text = "Close HRTF credits (C / Esc)"
	close.pressed.connect(credits.hide)
	column.add_child(close)

func show_credits(text: String) -> void:
	notice.text = text if not text.is_empty() else "No HRTF data bundled in this build."
	credits.show()

func update(
	stats: Dictionary,
	object_state: Dictionary,
	instance_status: String,
	music_muted: bool,
	music_virtual: bool
) -> void:
	var actor_a_line := "Actor A: destroyed"
	var actor_a_flags := "  loop off  override off"
	if bool(object_state.get("actor_a_alive", false)):
		actor_a_line = "Actor A: %s  speed %.2f  bias %d" % [
			str(object_state.get("actor_a_surface", "Metal")),
			float(object_state.get("actor_a_speed", 0.0)),
			int(object_state.get("actor_a_bias", 0)),
		]
		actor_a_flags = "  loop %s  override %s" % [
			"on" if bool(object_state.get("actor_a_loop", false)) else "off",
			"on" if bool(object_state.get("actor_a_override", false)) else "off",
		]
	label.text = (
		"Kokoro Audio Demo\nViking v2 T · CC BY 4.0 · C credits\n"
		+ "Space shoot F spatial M mute L stop\n"
		+ "R music V virtual X destroy/recreate actor\n"
		+ "G garden T trace U water H binaural B HRTF\n"
		+ "1 A step 2 B step 3 surface 4 speed\n"
		+ "5 loop 6 override 7 clear 8 importance\n"
		+ actor_a_line + "\n"
		+ actor_a_flags + "\n"
		+ "Actor B: %s  speed %.2f  bias %d\n"
		+ "Last instance: %s\n"
		+ "Voices %d (peak %d)  Real %d Virtual %d  Plays %d  Stolen %d\n"
		+ "Virtualize %d Realize %d  Radius checks %d deferred %d\n"
		+ "Audio %.2fs  Peak %.2f  Music %s"
	) % [
		str(object_state.get("actor_b_surface", "Wood")),
		float(object_state.get("actor_b_speed", 0.0)),
		int(object_state.get("actor_b_bias", 0)),
		instance_status,
		stats.get("active_voices", 0),
		stats.get("peak_voices", 0),
		stats.get("real_voices", 0),
		stats.get("virtual_voices", 0),
		stats.get("total_plays", 0),
		stats.get("stolen_voices", 0),
		stats.get("virtualizations", 0),
		stats.get("realizations", 0),
		stats.get("radius_checks", 0),
		stats.get("radius_deferred", 0),
		stats.get("audio_time_seconds", 0.0),
		stats.get("master_peak", 0.0),
		"virtualized" if music_virtual else ("muted" if music_muted else "on"),
	]
