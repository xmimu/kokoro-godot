extends Control
## The playhead follows the renderer's actual start frame, including after a deferral.

const SYNTH := Color("87e3ff")
const DRUMS := Color("ffb788")
const WHITE := Color("eff7ff")
const SUB := Color("a7b8cf")
const LABELS := ["A   巡航", "B   追光"]
const BINS := 160
const LEFT := 264
const WIDTH := 640
const BEATS := 16
var waves: Array[PackedFloat32Array] = []
var faders: Array[HSlider] = []
var section := 0
var beat := -1.0
var pending_beat := -1.0
var chime := false

func build(files: Dictionary) -> void:
	position = Vector2(0, 114)
	size = Vector2(960, 292)
	mouse_filter = MOUSE_FILTER_IGNORE
	for id in ["Score.Cruise", "Score.Chase", "Score.Drums"]:
		waves.append(_waveform(files[id]))
	for i in 2:
		var slider := HSlider.new()
		slider.position = Vector2(50, 113 + i * 97)
		slider.size = Vector2(174, 34)
		slider.max_value = 100
		slider.value = 100
		slider.step = 1
		slider.focus_mode = FOCUS_NONE
		slider.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		slider.tooltip_text = "旋律音量" if i == 0 else "鼓组音量"
		var fill := StyleBoxFlat.new()
		fill.bg_color = SYNTH if i == 0 else DRUMS
		fill.set_corner_radius_all(3)
		slider.add_theme_stylebox_override("grabber_area", fill)
		slider.add_theme_stylebox_override("grabber_area_highlight", fill)
		faders.append(slider)
		add_child(slider)

# Sample the two channels of the bundled PCM16 files once when entering the scene.
func _waveform(path: String) -> PackedFloat32Array:
	var wave := PackedFloat32Array()
	wave.resize(BINS)
	var clip := AudioStreamWAV.load_from_file(path)
	if clip == null or clip.format != AudioStreamWAV.FORMAT_16_BITS or not clip.stereo:
		return wave
	var pcm := clip.data
	var stride := pcm.size() / BINS
	for i in BINS:
		var energy := 0.0
		for offset in range(i * stride, (i + 1) * stride - 3, 32):
			var left := pcm.decode_s16(offset) / 32768.0
			var right := pcm.decode_s16(offset + 2) / 32768.0
			energy += left * left + right * right
		wave[i] = sqrt(energy / (stride / 16.0))
	return wave

func _text(x: float, y: float, text: String, pixels: int, color: Color) -> void:
	draw_string(get_theme_default_font(), Vector2(x, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)

func _draw() -> void:
	draw_rect(Rect2(0, 0, 960, 292), Color("101724"))
	_text(32, 43, "夜航", 28, WHITE)
	_text(104, 41, "NIGHT FLIGHT", 16, SYNTH)
	_text(264, 42, "120 BPM     /     4/4", 16, SUB)
	_text(457, 42, LABELS[section], 18, SYNTH)
	for i in 4:
		var current := beat >= 0 and int(beat) % 4 == i
		var color := DRUMS if chime else SYNTH
		draw_rect(Rect2(610 + i * 81, 18, 75, 32), color if current else Color("233248"))
		_text(642 + i * 81, 40, str(i + 1), 16, Color("101724") if current else SUB)
	for i in 2:
		var top := 70 + i * 97
		var volume := faders[i].value
		var tint := SYNTH if i == 0 else DRUMS
		var wave := waves[section if i == 0 else 2]
		draw_rect(Rect2(32, top, 896, 88), Color("172335"))
		_text(50, top + 32, "合成器" if i == 0 else "鼓组", 17, tint)
		_text(172, top + 32, "%3d%%" % int(volume), 15, SUB)
		for j in BEATS:
			var line := Color("42526b") if j % 4 == 0 else Color("233349")
			draw_rect(Rect2(LEFT + j * WIDTH / BEATS, top + 7, 1, 74), line)
		for j in BINS:
			var h := maxf(2, minf(74, wave[j] * volume * 3.7))
			var played := beat >= 0 and j < beat * BINS / BEATS
			draw_rect(Rect2(LEFT + 4 * j + 1, top + 44 - h * 0.5, 2.5, h),
				tint if played else tint.darkened(0.32))
	for i in 4:
		_text(LEFT + i * WIDTH / 4, 277, "0%d" % (i + 1), 13, SUB)
	if beat >= 0:
		var x := LEFT + beat * WIDTH / BEATS
		draw_rect(Rect2(x, 67, 2, 191), WHITE)
		draw_circle(Vector2(x + 1, 67), 4, WHITE)
	if pending_beat >= 0:
		var x := LEFT + pending_beat * WIDTH / BEATS
		draw_dashed_line(Vector2(x, 66), Vector2(x, 258), DRUMS, 2, 6)
