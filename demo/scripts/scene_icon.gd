extends Node2D

var kind := -1
var tint := Color("6ce5c5")

func _draw() -> void:
	var center := Vector2(18, 18)
	match kind:
		0:
			draw_arc(center, 16, 0, TAU, 48, tint, 2.2, true)
			draw_colored_polygon(PackedVector2Array([Vector2(14, 10), Vector2(26, 18), Vector2(14, 26)]), tint)
		1:
			for i in [7, 15]:
				draw_arc(center, i, -2.6, -0.55, 22, tint, 2.5, true)
				draw_arc(center, i, 0.55, 2.6, 22, tint, 2.5, true)
			draw_circle(center, 3, tint)
		2:
			for x in [8, 28]:
				draw_circle(Vector2(x, 10), 6, tint, false, 2.5, true)
				draw_arc(Vector2(x, 30), 8, PI, TAU, 18, tint, 2.5, true)
		3:
			for i in 3:
				var y := 6 + i * 12
				draw_line(Vector2(1, y), Vector2(35, y), tint, 2.2)
				draw_circle(Vector2([22, 9, 27][i], y), 4, tint)
		4:
			draw_rect(Rect2(14, 1, 7, 34), tint, false, 2)
			for i in 3:
				var y := 9 + i * 9
				draw_line(Vector2(0, y), Vector2(10, y), tint, 2.5)
				draw_line(Vector2(25, y), Vector2(35 - i * 3, y), tint, 2.5)
		6:
			draw_circle(Vector2(4, 18), 4, tint)
			for r in [12, 21, 30]:
				draw_arc(Vector2(4, 18), r, -0.58, 0.58, 28, tint, 2.4, true)
		8:
			draw_polyline(PackedVector2Array([Vector2(11, 27), Vector2(11, 7), Vector2(32, 3), Vector2(32, 23)]), tint, 3, true)
			draw_line(Vector2(11, 12), Vector2(32, 8), tint, 2.5, true)
			for point in [Vector2(6, 28), Vector2(27, 24)]:
				draw_circle(point, 6, tint, true, -1, true)
		_:
			var bars := [6, 18, 34, 14, 26, 12, 6] if kind < 0 else [10, 24, 15, 30, 18, 9, 22]
			for i in bars.size():
				var h: int = bars[i]
				draw_rect(Rect2(i * 5, 18 - h * 0.5, 3, h), tint)
