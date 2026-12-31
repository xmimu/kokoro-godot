extends "res://scripts/music_scene.gd"

const NAMES := ["低架", "峰值", "高架"]
const FREQUENCIES := [[80, 160, 320], [600, 1200, 2400], [4000, 6500, 9000]]
const Q_VALUES := [0.5, 0.7071, 1.0, 2.0]
var bands := [
	{"kind": "low_shelf", "frequency": 160, "q": 0.7071, "gain_db": 6},
	{"kind": "peak", "frequency": 1200, "q": 2.0, "gain_db": -9},
	{"kind": "high_shelf", "frequency": 6500, "q": 0.7071, "gain_db": 4},
]
var slot := -1
var selected := 1
var bypassed := false

func _build_display() -> void:
	hud.draw.connect(_draw_curve)

func _begin() -> void:
	super()
	setup.add_shoot(AudioManager)
	slot = AudioManager.add_eq_effect("Master", bands)
	if slot < 0:
		push_error("Could not install master EQ")
	AudioManager.add_limiter_effect("Master", 0.95)
	hud.configure("按 R 播放或用空格触发音效。选中一段后调节增益、频率和 Q，按 B 旁路对比。", {
		KEY_1: "低架", KEY_2: "峰值", KEY_3: "高架", KEY_Q: "增益 +3", KEY_A: "增益 -3",
		KEY_F: "频率", KEY_W: "调节 Q", KEY_B: "旁路", KEY_R: "播放音乐", KEY_SPACE: "音效", KEY_X: "归零",
	})

func _set_band(i: int, field: String, value: float) -> void:
	if slot >= 0 and AudioManager.set_bus_effect_param_at("Master", slot, "b%d.%s" % [i + 1, field], value):
		bands[i][field] = value

func _handle(key: Key) -> void:
	super(key)
	var b: Dictionary = bands[selected]
	match key:
		KEY_1, KEY_2, KEY_3: selected = key - KEY_1
		KEY_Q, KEY_A:
			_set_band(selected, "gain_db", clampf(b.gain_db + (3 if key == KEY_Q else -3), -12, 12))
		KEY_F:
			var choices: Array = FREQUENCIES[selected]
			_set_band(selected, "frequency", choices[(choices.find(int(b.frequency)) + 1) % choices.size()])
		KEY_W:
			_set_band(selected, "q", Q_VALUES[(Q_VALUES.find(b.q) + 1) % Q_VALUES.size()])
		KEY_B:
			if slot >= 0 and AudioManager.set_bus_effect_bypass("Master", slot, not bypassed, 5.0):
				bypassed = not bypassed
		KEY_SPACE: AudioManager.play_event("SFX.Shoot")
		KEY_X:
			for i in bands.size():
				_set_band(i, "gain_db", 0)
	hud.queue_redraw()

func _summary(_stats: Dictionary) -> String:
	var b: Dictionary = bands[selected]
	return "选中   %s      %d Hz      Q %.2f      %+.0f dB          均衡器   %s\n低架   %+.0f dB          峰值   %+.0f dB          高架   %+.0f dB          音乐   %s" % [
		NAMES[selected], b.frequency, b.q, b.gain_db, "旁路" if bypassed else "开启",
		bands[0].gain_db, bands[1].gain_db, bands[2].gain_db, "播放中" if voice else "已停止"]

# Steady-state filter response, before the safety limiter. This is not a spectrum analyzer.
func _gain_db(hz: float) -> float:
	var db := 0.0
	var rate := AudioServer.get_mix_rate()
	for b: Dictionary in bands:
		var w := tan(PI * hz / rate) / tan(PI * minf(b.frequency, 0.45 * rate) / rate)
		var a := pow(10.0, b.gain_db / 40.0)
		var s: float = w / b.q
		if b.kind == "peak":
			var x := (1.0 - w*w) ** 2
			db += 10.0 * log((x + (a*s)**2) / (x + (s/a)**2)) / log(10.0)
		else:
			var low := 10.0 * log(a*a * ((a-w*w)**2 + a*s*s) / ((1.0-a*w*w)**2 + a*s*s)) / log(10.0)
			db += low if b.kind == "low_shelf" else b.gain_db - low
	return db

func _draw_curve() -> void:
	hud.draw_rect(Rect2(0, 114, 960, 200), Color("101724"))
	var font := hud.get_theme_default_font()
	var ceiling := minf(20000.0, AudioServer.get_mix_rate() * 0.45)
	var span := log(ceiling / 20.0)
	var points := PackedVector2Array()
	var limit := 12
	for i in 301:
		var hz := 20.0 * exp(span * i / 300.0)
		var gain := _gain_db(hz)
		limit = maxi(limit, ceili(absf(gain) / 6.0) * 6)
		points.append(Vector2(86 + 834 * i / 300.0, gain))
	var scale_y := 60.0 / limit
	for db: int in [-limit, 0, limit]:
		var y := 203 - db * scale_y
		hud.draw_line(Vector2(86, y), Vector2(920, y), hud.LINE, 1)
		hud.draw_string(font, Vector2(24, y + 5), "%+d dB" % db, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, hud.SUB)
	for hz: int in [20, 100, 500, 1000, 5000, 10000, 20000]:
		if hz > ceiling:
			continue
		var x := 86 + 834 * log(hz / 20.0) / span
		hud.draw_line(Vector2(x, 128), Vector2(x, 276), hud.LINE)
		hud.draw_string(font, Vector2(x - 14, 298), "%d Hz" % hz if hz < 1000 else "%d kHz" % (hz / 1000), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, hud.SUB)
	for i in points.size():
		points[i].y = 203 - points[i].y * scale_y
	hud.draw_polyline(points, hud.SUB if bypassed else hud.accent, 2.5, true)
	for i in bands.size():
		var hz := minf(bands[i].frequency, ceiling)
		var point := Vector2(86 + 834 * log(hz / 20.0) / span, 203 - _gain_db(hz) * scale_y)
		hud.draw_circle(point, 6 if selected == i else 4, hud.WHITE if selected == i else hud.SUB)
	if bypassed:
		hud.draw_line(Vector2(86, 203), Vector2(920, 203), hud.accent, 2.5)
