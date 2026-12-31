extends Control
## Short history of host-side samples of the bus peak meters.

const POINTS := 152
var music := PackedFloat32Array()
var sfx := PackedFloat32Array()
var elapsed := 0.0

func _ready() -> void:
	music.resize(POINTS)
	sfx.resize(POINTS)
	mouse_filter = MOUSE_FILTER_IGNORE

func _process(delta: float) -> void:
	elapsed += delta
	if elapsed < 1.0 / 40.0:
		return
	elapsed = 0.0
	music.remove_at(0)
	sfx.remove_at(0)
	music.append(AudioManager.bus_meter("Music").get("peak", 0.0))
	sfx.append(AudioManager.bus_meter("SFX").get("peak", 0.0))
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(0, 114, 960, 200), Color("101724"))
	_channel(170, "MUSIC", music, Color("6ce5c5"))
	_channel(258, "SFX", sfx, Color("82c9ff"))

func _channel(y: int, title: String, values: PackedFloat32Array, color: Color) -> void:
	var peak := values[POINTS - 1]
	var level := "%.1f dB" % linear_to_db(peak) if peak > 0.0001 else "— dB"
	draw_string(get_theme_default_font(), Vector2(32, y - 4), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, color)
	draw_string(get_theme_default_font(), Vector2(32, y + 18), level, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color("a7b8cf"))
	for i in POINTS:
		var h := clampf(sqrt(values[i]) * 68.0, 2.0, 74.0)
		draw_rect(Rect2(170 + 5 * i, y - h * 0.5, 3, h), color if h > 2 else Color("455770"))
